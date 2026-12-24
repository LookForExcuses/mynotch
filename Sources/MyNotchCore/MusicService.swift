import Foundation
import AppKit
import SwiftUI

public struct RGBColor: Equatable {
    public let r: Double
    public let g: Double
    public let b: Double

    public init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    public var color: Color { Color(red: r, green: g, blue: b) }
}

public enum ArtworkColorExtractor {
    /// Извлекает насыщенный доминирующий цвет обложки для волны эквалайзера (как в Dynamic Island на iPhone 16 Pro Max).
    public static func extract(from image: NSImage) -> RGBColor {
        let size = 16
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return RGBColor(r: 0.86, g: 0.86, b: 0.88)
        }

        let rect = CGRect(x: 0, y: 0, width: size, height: size)
        if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            ctx.draw(cg, in: rect)
        } else {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            image.draw(in: rect)
            NSGraphicsContext.restoreGraphicsState()
        }

        let bins = 12
        var binWeight = [Double](repeating: 0, count: bins)
        var binR = [Double](repeating: 0, count: bins)
        var binG = [Double](repeating: 0, count: bins)
        var binB = [Double](repeating: 0, count: bins)

        for i in stride(from: 0, to: pixels.count, by: 4) {
            let a = Double(pixels[i + 3]) / 255.0
            guard a > 0.5 else { continue }
            let r = Double(pixels[i]) / 255.0
            let g = Double(pixels[i + 1]) / 255.0
            let b = Double(pixels[i + 2]) / 255.0

            let c = NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
            var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, al: CGFloat = 0
            c.getHue(&h, saturation: &s, brightness: &v, alpha: &al)

            guard v > 0.14, s > 0.16 else { continue }
            let w = Double(s * s * v)
            let idx = min(bins - 1, max(0, Int(Double(h) * Double(bins))))
            binWeight[idx] += w
            binR[idx] += r * w
            binG[idx] += g * w
            binB[idx] += b * w
        }

        guard let best = binWeight.enumerated().max(by: { $0.element < $1.element }),
              best.element > 0.01 else {
            // Монохромная обложка: мягкий серебристо-белый оттенок, как в iOS
            return RGBColor(r: 0.86, g: 0.86, b: 0.88)
        }

        let i = best.offset
        let avgR = binR[i] / best.element
        let avgG = binG[i] / best.element
        let avgB = binB[i] / best.element

        let base = NSColor(srgbRed: avgR, green: avgG, blue: avgB, alpha: 1.0)
        var h: CGFloat = 0, s: CGFloat = 0, v: CGFloat = 0, al: CGFloat = 0
        base.getHue(&h, saturation: &s, brightness: &v, alpha: &al)

        // Подтягиваем яркость и насыщенность для контраста на чистом чёрном фоне
        let tunedS = min(0.86, max(0.55, s))
        let tunedV = min(0.95, max(0.76, v))
        let tuned = NSColor(hue: h, saturation: tunedS, brightness: tunedV, alpha: 1.0)
            .usingColorSpace(.sRGB) ?? base
        return RGBColor(r: Double(tuned.redComponent), g: Double(tuned.greenComponent), b: Double(tuned.blueComponent))
    }
}

public struct NowPlayingTrack: Equatable {
    public var playerID: String
    public var playerName: String
    public var track: String
    public var artist: String
    public var playing: Bool
    public var artURL: URL?
    public var artImage: NSImage?
    public var tint: RGBColor?
    public var durationSeconds: Double
    public var positionSeconds: Double

    public init(
        playerID: String,
        playerName: String,
        track: String,
        artist: String,
        playing: Bool,
        artURL: URL? = nil,
        artImage: NSImage? = nil,
        tint: RGBColor? = nil,
        durationSeconds: Double = 0,
        positionSeconds: Double = 0
    ) {
        self.playerID = playerID
        self.playerName = playerName
        self.track = track
        self.artist = artist
        self.playing = playing
        self.artURL = artURL
        self.artImage = artImage
        self.tint = tint
        self.durationSeconds = max(0, durationSeconds)
        self.positionSeconds = max(0, positionSeconds)
    }

    public var progressFraction: Double {
        guard durationSeconds > 0.5 else { return 0 }
        return min(1.0, max(0.0, positionSeconds / durationSeconds))
    }

    public static func == (lhs: NowPlayingTrack, rhs: NowPlayingTrack) -> Bool {
        lhs.playerID == rhs.playerID &&
        lhs.track == rhs.track &&
        lhs.artist == rhs.artist &&
        lhs.playing == rhs.playing &&
        lhs.artURL == rhs.artURL &&
        lhs.tint == rhs.tint &&
        (lhs.artImage != nil) == (rhs.artImage != nil) &&
        abs(lhs.durationSeconds - rhs.durationSeconds) < 0.5 &&
        abs(lhs.positionSeconds - rhs.positionSeconds) < 0.45
    }
}

public enum MusicService {
    public struct PlayerDef {
        public let bundleID: String
        public let name: String

        public init(bundleID: String, name: String) {
            self.bundleID = bundleID
            self.name = name
        }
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
                return (player state as string) & "|||" & (name of current track) & "|||" & (artist of current track) & "|||" & (artwork url of current track) & "|||" & ((duration of current track) as string) & "|||" & (player position as string)
            end tell
            """
        case "com.apple.Music":
            return """
            tell application id "com.apple.Music"
                if player state is stopped then return ""
                return (player state as string) & "|||" & (name of current track) & "|||" & (artist of current track) & "|||" & "" & "|||" & ((duration of current track) as string) & "|||" & (player position as string)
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

    public static func fetchRemoteArtwork(_ url: URL) -> NSImage? {
        let sem = DispatchSemaphore(value: 0)
        var fetched: NSImage?
        var req = URLRequest(url: url)
        req.timeoutInterval = 4
        URLSession.shared.dataTask(with: req) { data, _, _ in
            if let data = data, let img = NSImage(data: data) {
                fetched = img
            }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 4.5)
        return fetched
    }

    private static func parseAppleScriptNumber(_ raw: String) -> Double {
        let normalized = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        return Double(normalized) ?? 0
    }

    public static func formatClock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }

    public static func parseScriptOutput(_ raw: String, player: PlayerDef) -> NowPlayingTrack? {
        let p = raw.components(separatedBy: "|||")
        guard p.count >= 4, !p[1].isEmpty else { return nil }
        let stateLower = p[0].lowercased()
        let isPlaying = stateLower.contains("playing")
        let url = p[3].isEmpty ? nil : URL(string: p[3])

        var durationSec: Double = 0
        var positionSec: Double = 0
        if p.count >= 6 {
            let rawDur = parseAppleScriptNumber(p[4])
            let rawPos = parseAppleScriptNumber(p[5])
            // Spotify отдаёт duration в миллисекундах (например 214000), а Apple Music в секундах (214.3)
            if player.bundleID == "com.spotify.client" && rawDur > 1200 {
                durationSec = rawDur / 1000.0
            } else {
                durationSec = rawDur
            }
            positionSec = min(max(0, rawPos), max(durationSec, rawPos))
        }

        return NowPlayingTrack(
            playerID: player.bundleID,
            playerName: player.name,
            track: p[1],
            artist: p[2],
            playing: isPlaying,
            artURL: url,
            artImage: nil,
            tint: nil,
            durationSeconds: durationSec,
            positionSeconds: positionSec
        )
    }

    public static func queryActive(
        preferredPlayerID: String?,
        previousTrackKey: String?,
        previousArt: NSImage?,
        previousTint: RGBColor?
    ) -> NowPlayingTrack? {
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

        let key = "\(chosen.playerID):\(chosen.track):\(chosen.artist):\(chosen.artURL?.absoluteString ?? "")"
        if key == previousTrackKey, let prev = previousArt {
            chosen.artImage = prev
            chosen.tint = previousTint ?? ArtworkColorExtractor.extract(from: prev)
        } else {
            let img: NSImage?
            if chosen.playerID == "com.apple.Music" {
                img = fetchAppleMusicArtwork()
            } else if let url = chosen.artURL {
                img = fetchRemoteArtwork(url)
            } else {
                img = nil
            }
            chosen.artImage = img
            if let img = img {
                chosen.tint = ArtworkColorExtractor.extract(from: img)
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

    public static func seek(to seconds: Double, bundleID: String) {
        let clamped = max(0, seconds)
        guard bundleID == "com.spotify.client" || bundleID == "com.apple.Music" else { return }
        let secString = String(format: "%.1f", clamped)
        _ = osa("tell application id \"\(bundleID)\" to set player position to \(secString)")
    }
}
