import Foundation
import AppKit

public struct NowPlayingTrack: Equatable {
    public var playerID: String
    public var playerName: String
    public var track: String
    public var artist: String
    public var playing: Bool
    public var artURL: URL?
    public var artImage: NSImage?

    public static func == (lhs: NowPlayingTrack, rhs: NowPlayingTrack) -> Bool {
        lhs.playerID == rhs.playerID &&
        lhs.track == rhs.track &&
        lhs.artist == rhs.artist &&
        lhs.playing == rhs.playing &&
        lhs.artURL == rhs.artURL &&
        (lhs.artImage != nil) == (rhs.artImage != nil)
    }
}

public enum MusicService {
    public struct PlayerDef {
        public let bundleID: String
        public let name: String
    }

    public static let supportedPlayers: [PlayerDef] = [
        PlayerDef(bundleID: "com.spotify.client", name: "Spotify"),
        PlayerDef(bundleID: "com.apple.Music", name: "Apple Music"),
        PlayerDef(bundleID: "com.coppertino.Vox", name: "VOX"),
    ]

    public static func runningPlayers() -> [PlayerDef] {
        supportedPlayers.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0.bundleID).isEmpty }
    }

    public static func osa(_ src: String) -> NSAppleEventDescriptor? {
        var err: NSDictionary?
        return NSAppleScript(source: src)?.executeAndReturnError(&err)
    }

    public static func script(for bundleID: String) -> String {
        switch bundleID {
        case "com.spotify.client":
            return """
            tell application id "com.spotify.client"
                if player state is stopped then return ""
                return (player state as string) & "|||" & (name of current track) & "|||" & (artist of current track) & "|||" & (artwork url of current track)
            end tell
            """
        case "com.apple.Music":
            return """
            tell application id "com.apple.Music"
                if player state is stopped then return ""
                return (player state as string) & "|||" & (name of current track) & "|||" & (artist of current track) & "|||"
            end tell
            """
        case "com.coppertino.Vox":
            return """
            tell application id "com.coppertino.Vox"
                if player state is 0 then return ""
                set st to "paused"
                if player state is 1 then set st to "playing"
                return st & "|||" & track & "|||" & artist & "|||"
            end tell
            """
        default:
            return ""
        }
    }

    public static func fetchAppleMusicArtwork() -> NSImage? {
        let src = """
        tell application id "com.apple.Music"
            if player state is stopped then return ""
            if (count of artworks of current track) > 0 then
                return raw data of artwork 1 of current track
            end if
        end tell
        """
        guard let desc = osa(src) else { return nil }
        let data = desc.data
        guard !data.isEmpty else { return nil }
        return NSImage(data: data)
    }

    public static func parseScriptOutput(_ raw: String, player: PlayerDef) -> NowPlayingTrack? {
        let p = raw.components(separatedBy: "|||")
        guard p.count >= 4, !p[1].isEmpty else { return nil }
        let stateLower = p[0].lowercased()
        let isPlaying = stateLower.contains("playing")
        let url = p[3].isEmpty ? nil : URL(string: p[3])
        return NowPlayingTrack(
            playerID: player.bundleID,
            playerName: player.name,
            track: p[1],
            artist: p[2],
            playing: isPlaying,
            artURL: url,
            artImage: nil
        )
    }

    public static func queryActive(preferredPlayerID: String?, previousTrackKey: String?, previousArt: NSImage?) -> NowPlayingTrack? {
        let running = runningPlayers()
        guard !running.isEmpty else { return nil }

        var results: [NowPlayingTrack] = []
        for pl in running {
            guard let out = osa(script(for: pl.bundleID))?.stringValue,
                  let parsed = parseScriptOutput(out, player: pl) else { continue }
            results.append(parsed)
        }
        guard !results.isEmpty else { return nil }

        var chosen: NowPlayingTrack
        if let playingNow = results.first(where: { $0.playing }) {
            chosen = playingNow
        } else if let pref = preferredPlayerID, let match = results.first(where: { $0.playerID == pref }) {
            chosen = match
        } else {
            chosen = results[0]
        }

        if chosen.playerID == "com.apple.Music" {
            let key = "\(chosen.playerID):\(chosen.track):\(chosen.artist)"
            if key == previousTrackKey, let prev = previousArt {
                chosen.artImage = prev
            } else {
                chosen.artImage = fetchAppleMusicArtwork()
            }
        }
        return chosen
    }

    public static func control(_ cmd: String, bundleID: String) {
        let mapped: String
        if bundleID == "com.coppertino.Vox" {
            switch cmd {
            case "previous track": mapped = "previous"
            case "next track": mapped = "next"
            default: mapped = "playpause"
            }
        } else {
            mapped = cmd
        }
        _ = osa("tell application id \"\(bundleID)\" to \(mapped)")
    }
}
