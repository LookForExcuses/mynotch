import Foundation
import SwiftUI
import AppKit
import CryptoKit

// MARK: - Synchronized LRC Lyrics Engine (LRCLIB + Local Cache)

public struct LyricLine: Identifiable, Equatable, Codable {
    public var id: String { "\(Int((time * 100).rounded()))-\(text)" }
    public let time: Double
    public let text: String

    public init(time: Double, text: String) {
        self.time = max(0, time)
        self.text = text
    }
}

public struct LyricsWindow: Equatable {
    public let previous: String?
    public let current: String
    public let next: String?
    public let activeIndex: Int
    public let isSynced: Bool
    public let punchWord: String?
    public let lineStart: Double
    public let nextLineStart: Double?

    public init(
        previous: String?,
        current: String,
        next: String?,
        activeIndex: Int,
        isSynced: Bool,
        punchWord: String? = nil,
        lineStart: Double = 0,
        nextLineStart: Double? = nil
    ) {
        self.previous = previous
        self.current = current
        self.next = next
        self.activeIndex = activeIndex
        self.isSynced = isSynced
        self.punchWord = punchWord
        self.lineStart = lineStart
        self.nextLineStart = nextLineStart
    }
}

public enum LyricsLoadState: Equatable {
    case idle
    case loading
    case ready(synced: Bool)
    case empty(String)
    case error(String)
}

private struct CachedLyricsPayload: Codable {
    let track: String
    let artist: String
    let synced: Bool
    let instrumental: Bool
    let lines: [LyricLine]
}

public final class LyricsService: ObservableObject {
    public static let shared = LyricsService()

    @Published public private(set) var lines: [LyricLine] = []
    @Published public private(set) var isSynced: Bool = false
    @Published public private(set) var state: LyricsLoadState = .idle
    @Published public private(set) var currentTrackKey: String = ""

    public let cacheDirectoryURL: URL
    private var activeFetchToken = UUID()

    public static let defaultCacheDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".mynotch/lyrics-cache")

    public init(cacheDirectoryURL: URL = LyricsService.defaultCacheDirectoryURL) {
        self.cacheDirectoryURL = cacheDirectoryURL
    }

    /// Чистый парсер формата `.lrc` (`[01:23.45] Строка`, включая мульти-таймкоды на одной строке).
    public static func parseLRC(_ raw: String) -> [LyricLine] {
        var out: [LyricLine] = []
        let pattern = #"\[(\d{1,3}):(\d{2})(?:[\.:](\d{1,3}))?\]"#
        let regex = try? NSRegularExpression(pattern: pattern)

        for rawLine in raw.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, let regex = regex else { continue }
            let nsLine = line as NSString
            let matches = regex.matches(in: line, range: NSRange(location: 0, length: nsLine.length))
            guard !matches.isEmpty else { continue }

            let lastMatchEnd = matches.last!.range.location + matches.last!.range.length
            let lyricBody = nsLine.substring(from: lastMatchEnd).trimmingCharacters(in: .whitespacesAndNewlines)
            let displayBody = lyricBody.isEmpty ? "♪" : lyricBody

            for match in matches {
                let minStr = nsLine.substring(with: match.range(at: 1))
                let secStr = nsLine.substring(with: match.range(at: 2))
                var fracSec: Double = 0
                if match.range(at: 3).location != NSNotFound {
                    let fracStr = nsLine.substring(with: match.range(at: 3))
                    let divisor: Double = fracStr.count == 3 ? 1000.0 : (fracStr.count == 2 ? 100.0 : 10.0)
                    fracSec = (Double(fracStr) ?? 0) / divisor
                }
                let total = (Double(minStr) ?? 0) * 60.0 + (Double(secStr) ?? 0) + fracSec
                out.append(LyricLine(time: total, text: displayBody))
            }
        }

        return out.sorted { $0.time < $1.time }
    }

    public static func parsePlainLyrics(_ raw: String, durationSeconds: Double) -> [LyricLine] {
        let cleanLines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !cleanLines.isEmpty else { return [] }
        let span = max(30.0, durationSeconds > 1 ? durationSeconds : Double(cleanLines.count) * 3.5)
        let step = span / Double(max(1, cleanLines.count))
        return cleanLines.enumerated().map { idx, text in
            LyricLine(time: Double(idx) * step, text: text)
        }
    }

    /// Выделяет ударное слово строки (для акцентного стикера режима «Постер» в Stage Mode).
    public static func extractPunchWord(from line: String) -> String? {
        let cleaned = line
            .replacingOccurrences(of: #"[^\p{L}\p{N}\s'-]"#, with: " ", options: .regularExpression)
            .split(separator: " ")
            .map(String.init)
            .filter { $0.count >= 4 }
        return cleaned.max(by: { $0.count < $1.count })?.uppercased()
    }

    /// Вычисляет текущее 3-строчное окно лирики (`предыдущая / активная / следующая`) по позиции воспроизведения.
    public static func window(
        for lines: [LyricLine],
        synced: Bool,
        at positionSeconds: Double,
        durationSeconds: Double = 0
    ) -> LyricsWindow? {
        guard !lines.isEmpty else { return nil }
        var activeIdx = 0
        let pos = max(0, positionSeconds + 0.18) // лёгкое упреждение 180мс для визуальной синхронности с вокалом
        for (i, item) in lines.enumerated() {
            if item.time <= pos {
                activeIdx = i
            } else {
                break
            }
        }
        let prev = activeIdx > 0 ? lines[activeIdx - 1].text : nil
        let cur = lines[activeIdx].text
        let next = (activeIdx + 1 < lines.count) ? lines[activeIdx + 1].text : nil
        let lineStart = lines[activeIdx].time
        let nextLineStart = (activeIdx + 1 < lines.count) ? lines[activeIdx + 1].time : nil
        return LyricsWindow(
            previous: prev,
            current: cur,
            next: next,
            activeIndex: activeIdx,
            isSynced: synced,
            punchWord: extractPunchWord(from: cur),
            lineStart: lineStart,
            nextLineStart: nextLineStart
        )
    }

    public func currentWindow(for track: NowPlayingTrack?) -> LyricsWindow? {
        guard let track = track else { return nil }
        return Self.window(
            for: lines,
            synced: isSynced,
            at: track.positionSeconds,
            durationSeconds: track.durationSeconds
        )
    }

    public func syncTrack(_ track: NowPlayingTrack?, enabled: Bool) {
        guard enabled, let track = track else {
            if !currentTrackKey.isEmpty {
                currentTrackKey = ""
                lines = []
                state = .idle
            }
            return
        }
        let cleanTitle = Self.cleanQueryTitle(track.track)
        let cleanArtist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = "\(cleanArtist.lowercased())::\(cleanTitle.lowercased())"
        guard !cleanTitle.isEmpty, key != currentTrackKey else { return }

        currentTrackKey = key
        lines = []
        isSynced = false

        if let cached = readCache(forKey: key) {
            applyCached(cached)
            return
        }

        state = .loading
        let token = UUID()
        activeFetchToken = token
        let dur = track.durationSeconds

        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self = self else { return }
            let result = Self.fetchFromLRCLIB(track: cleanTitle, artist: cleanArtist, duration: dur)
            DispatchQueue.main.async {
                guard self.activeFetchToken == token else { return }
                switch result {
                case .success(let payload):
                    self.writeCache(payload, forKey: key)
                    self.applyCached(payload)
                case .failure(.message(let msg)):
                    self.lines = []
                    self.isSynced = false
                    self.state = .error(msg)
                }
            }
        }
    }

    public func retryCurrentTrack(_ track: NowPlayingTrack?) {
        currentTrackKey = ""
        syncTrack(track, enabled: true)
    }

    private func applyCached(_ payload: CachedLyricsPayload) {
        if payload.instrumental {
            lines = []
            isSynced = false
            state = .empty("Инструментальный трек")
        } else if payload.lines.isEmpty {
            lines = []
            isSynced = false
            state = .empty("Текст для этого трека пока не найден")
        } else {
            lines = payload.lines
            isSynced = payload.synced
            state = .ready(synced: payload.synced)
        }
    }

    public static func cleanQueryTitle(_ title: String) -> String {
        title
            .replacingOccurrences(of: #"\s*\((feat\.|ft\.|remaster|live)[^\)]*\)"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s*-\s*(Remastered|Live|Single|Radio Edit).*$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func cacheFileURL(forKey key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8))
        let hex = digest.prefix(12).map { String(format: "%02x", $0) }.joined()
        return cacheDirectoryURL.appendingPathComponent("\(hex).json")
    }

    private func readCache(forKey key: String) -> CachedLyricsPayload? {
        let url = cacheFileURL(forKey: key)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(CachedLyricsPayload.self, from: data)
    }

    private func writeCache(_ payload: CachedLyricsPayload, forKey key: String) {
        try? FileManager.default.createDirectory(at: cacheDirectoryURL, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: cacheFileURL(forKey: key), options: .atomic)
        }
    }

    private enum FetchError: Error {
        case message(String)
    }

    private static func fetchFromLRCLIB(track: String, artist: String, duration: Double) -> Result<CachedLyricsPayload, FetchError> {
        var comps = URLComponents(string: "https://lrclib.net/api/search")!
        var items = [URLQueryItem(name: "track_name", value: track)]
        if !artist.isEmpty {
            items.append(URLQueryItem(name: "artist_name", value: artist))
        }
        comps.queryItems = items
        guard let url = comps.url else { return .failure(.message("Некорректный адрес запроса лирики")) }

        let sem = DispatchSemaphore(value: 0)
        var fetchedData: Data?
        var netErr: Error?
        var statusCode: Int = 0

        var req = URLRequest(url: url)
        req.timeoutInterval = 5.5
        req.setValue("MyNotch/\(AppVersion.current) (https://github.com/LookForExcuses/mynotch)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { data, resp, err in
            fetchedData = data
            netErr = err
            statusCode = (resp as? HTTPURLResponse)?.statusCode ?? 0
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 6.0)

        if netErr != nil {
            return .failure(.message("Нет связи с базой текстов песен"))
        }
        guard statusCode == 200, let data = fetchedData,
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return .success(CachedLyricsPayload(track: track, artist: artist, synced: false, instrumental: false, lines: []))
        }

        if arr.isEmpty {
            return .success(CachedLyricsPayload(track: track, artist: artist, synced: false, instrumental: false, lines: []))
        }

        // Предпочитаем запись с синхронным syncedLyrics и близкой длительностью
        let best = arr.sorted { a, b in
            let aHasSync = ((a["syncedLyrics"] as? String) ?? "").isEmpty == false
            let bHasSync = ((b["syncedLyrics"] as? String) ?? "").isEmpty == false
            if aHasSync != bHasSync { return aHasSync }
            if duration > 1 {
                let da = abs(((a["duration"] as? Double) ?? duration) - duration)
                let db = abs(((b["duration"] as? Double) ?? duration) - duration)
                return da < db
            }
            return false
        }.first!

        if (best["instrumental"] as? Bool) == true {
            return .success(CachedLyricsPayload(track: track, artist: artist, synced: false, instrumental: true, lines: []))
        }
        if let syncedRaw = best["syncedLyrics"] as? String, !syncedRaw.isEmpty {
            let parsed = parseLRC(syncedRaw)
            if !parsed.isEmpty {
                return .success(CachedLyricsPayload(track: track, artist: artist, synced: true, instrumental: false, lines: parsed))
            }
        }
        if let plainRaw = best["plainLyrics"] as? String, !plainRaw.isEmpty {
            let parsed = parsePlainLyrics(plainRaw, durationSeconds: duration)
            return .success(CachedLyricsPayload(track: track, artist: artist, synced: false, instrumental: false, lines: parsed))
        }
        return .success(CachedLyricsPayload(track: track, artist: artist, synced: false, instrumental: false, lines: []))
    }
}

// MARK: - Interactive Track Scrub Bar & 3-Line Island Lyrics View

public struct TrackScrubBarView: View {
    public let track: NowPlayingTrack
    public let accent: Color
    public let scale: CGFloat
    public let onSeek: (Double) -> Void

    public init(track: NowPlayingTrack, accent: Color, scale: CGFloat = 1.0, onSeek: @escaping (Double) -> Void) {
        self.track = track
        self.accent = accent
        self.scale = scale
        self.onSeek = onSeek
    }

    public var body: some View {
        let s = scale
        HStack(spacing: 6 * s) {
            Text(verbatim: MusicService.formatClock(track.positionSeconds))
                .font(.system(size: 8.8 * s, weight: .medium, design: .monospaced))
                .foregroundColor(IslandPalette.inkMuted)
                .frame(width: 28 * s, alignment: .leading)

            GeometryReader { geo in
                let w = max(1, geo.size.width)
                let fillW = max(4 * s, w * CGFloat(track.progressFraction))
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.14))
                        .frame(height: 4.2 * s)
                    Capsule()
                        .fill(accent)
                        .frame(width: min(w, fillW), height: 4.2 * s)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onEnded { val in
                            guard track.durationSeconds > 1 else { return }
                            let ratio = min(1.0, max(0.0, Double(val.location.x / w)))
                            onSeek(ratio * track.durationSeconds)
                        }
                )
            }
            .frame(height: 11 * s)
            .background(PointerCursorArea(.pointingHand))

            Text(verbatim: track.durationSeconds > 0 ? MusicService.formatClock(track.durationSeconds) : "--:--")
                .font(.system(size: 8.8 * s, weight: .medium, design: .monospaced))
                .foregroundColor(IslandPalette.inkMuted)
                .frame(width: 28 * s, alignment: .trailing)
        }
    }
}

public struct InlineLyricsPreviewView: View {
    @ObservedObject var m: Model
    @ObservedObject var lyrics = LyricsService.shared
    public let track: NowPlayingTrack
    public let onOpenStage: () -> Void

    public init(m: Model, track: NowPlayingTrack, onOpenStage: @escaping () -> Void) {
        self.m = m
        self.track = track
        self.onOpenStage = onOpenStage
    }

    public var body: some View {
        let s = CGFloat(m.uiScale)
        HStack(alignment: .center, spacing: 8 * s) {
            VStack(alignment: .leading, spacing: 1.5 * s) {
                switch lyrics.state {
                case .idle, .loading:
                    HStack(spacing: 5 * s) {
                        Image(systemName: "music.mic")
                            .font(.system(size: 9 * s))
                            .foregroundColor(IslandPalette.inkMuted)
                        Text("Ищу синхронный текст трека…")
                            .font(.system(size: 9.2 * s, weight: .medium))
                            .foregroundColor(IslandPalette.inkMuted)
                            .lineLimit(1)
                    }
                case .empty(let msg):
                    HStack(spacing: 5 * s) {
                        Image(systemName: "music.note")
                            .font(.system(size: 9 * s))
                            .foregroundColor(IslandPalette.inkMuted)
                        Text(msg)
                            .font(.system(size: 9.2 * s))
                            .foregroundColor(IslandPalette.inkMuted)
                            .lineLimit(1)
                    }
                case .error(let err):
                    HStack(spacing: 5 * s) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 9 * s))
                            .foregroundColor(IslandPalette.warningAmber)
                        Text(err)
                            .font(.system(size: 9.0 * s))
                            .foregroundColor(IslandPalette.inkSecondary)
                            .lineLimit(1)
                        Button("Повтор") {
                            lyrics.retryCurrentTrack(track)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 8.8 * s, weight: .bold))
                        .foregroundColor(m.accentColor)
                        .background(PointerCursorArea(.pointingHand))
                    }
                case .ready:
                    if let win = lyrics.currentWindow(for: track) {
                        if let prev = win.previous {
                            Text(prev)
                                .font(.system(size: 8.8 * s, weight: .regular))
                                .foregroundColor(IslandPalette.inkMuted)
                                .lineLimit(1)
                        }
                        Text(win.current)
                            .font(.system(size: 10.2 * s, weight: .semibold))
                            .foregroundColor(IslandPalette.inkPrimary)
                            .lineLimit(1)
                            .animation(.easeOut(duration: 0.20), value: win.activeIndex)
                        if let nxt = win.next {
                            Text(nxt)
                                .font(.system(size: 8.8 * s, weight: .regular))
                                .foregroundColor(IslandPalette.inkMuted)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                onOpenStage()
            } label: {
                HStack(spacing: 3.5 * s) {
                    Image(systemName: "sparkles.tv")
                        .font(.system(size: 9.2 * s, weight: .bold))
                    Text("Stage")
                        .font(.system(size: 9.2 * s, weight: .bold))
                }
                .foregroundColor(.black)
                .padding(.horizontal, 8.5 * s)
                .padding(.vertical, 4 * s)
                .background(Capsule().fill(m.waveformColor))
            }
            .buttonStyle(.plain)
            .background(PointerCursorArea(.pointingHand))
            .help("Развернуть полноэкранную музыкальную сцену со свечением дисплея и лирикой (Esc для выхода)")
        }
        .padding(.horizontal, 10 * s)
        .padding(.vertical, 5.5 * s)
        .background(
            RoundedRectangle(cornerRadius: 8 * s, style: .continuous)
                .fill(m.theme.dockFillColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 8 * s, style: .continuous)
                        .stroke(m.theme.rimColor.opacity(0.35), lineWidth: 0.75)
                )
        )
    }
}

// MARK: - Full-Screen Music Stage (Party Mode with CoreAudio vDSP Perimeter Glow)

final class StageEscapePanel: NSPanel {
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            onEscape?()
            return
        }
        super.keyDown(with: event)
    }
}

public final class MusicStageController: ObservableObject {
    public static let shared = MusicStageController()

    @Published public private(set) var isPresented: Bool = false
    private var stageWindow: StageEscapePanel?
    private var keyMonitor: Any?

    private init() {}

    public func present(model: Model, screen: NSScreen?) {
        guard let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        if isPresented {
            close()
            return
        }

        let panel = StageEscapePanel(
            contentRect: targetScreen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.onEscape = { [weak self] in self?.close() }
        panel.contentView = NSHostingView(
            rootView: MusicStageFullScreenView(m: model) { [weak self] in
                self?.close()
            }
        )
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.24
            panel.animator().alphaValue = 1
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] ev in
            if ev.keyCode == 53 {
                self?.close()
                return nil
            }
            return ev
        }

        stageWindow = panel
        isPresented = true
    }

    public func close() {
        if let km = keyMonitor {
            NSEvent.removeMonitor(km)
            keyMonitor = nil
        }
        guard let win = stageWindow else {
            isPresented = false
            return
        }
        stageWindow = nil
        isPresented = false
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.18
            win.animator().alphaValue = 0
        }, completionHandler: {
            win.orderOut(nil)
        })
    }
}

public struct MusicStageFullScreenView: View {
    @ObservedObject var m: Model
    @ObservedObject var lyrics = LyricsService.shared
    @ObservedObject var depth = StageDepthMaskService.shared
    public let onClose: () -> Void

    private static let stageDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "EEE, d MMM"
        return f
    }()

    public init(m: Model, onClose: @escaping () -> Void) {
        self.m = m
        self.onClose = onClose
    }

    public var body: some View {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let activePlaying = (m.nowPlaying?.playing == true) && !reduceMotion
        let glowTint = m.waveformColor
        let hasDepthClock = m.depthStageClockOn && depth.hasDepthPair

        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !activePlaying)) { ctx in
            let frame = AudioBeatService.shared.currentFrame(
                at: ctx.date.timeIntervalSinceReferenceDate,
                active: activePlaying
            )
            let pulse = reduceMotion ? 0.0 : frame.beatPulse
            let rms = reduceMotion ? 0.18 : max(0.14, frame.rms)

            ZStack {
                // 1) Глубокий обсидиановый фон + зеркальный размытый арт обложки ИЛИ Depth-фон с маской переднего плана
                Color(red: 0.024, green: 0.027, blue: 0.039)
                    .ignoresSafeArea()

                if let videoURL = depth.motionVideoURL, !hasDepthClock {
                    StageVideoLoopView(
                        url: videoURL,
                        isPlaying: activePlaying || m.nowPlaying == nil,
                        slowWhenPaused: true
                    )
                    .ignoresSafeArea()
                    .overlay(Color.black.opacity(0.38).ignoresSafeArea())
                } else if hasDepthClock, let bg = depth.backgroundImage {
                    Image(nsImage: bg)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .ignoresSafeArea()
                        .overlay(Color.black.opacity(0.22).ignoresSafeArea())

                    // Крупные часы Liquid Glass позади вырезанного объекта переднего плана (Depth Effect)
                    VStack(spacing: 4) {
                        Text(Self.stageDateFormatter.string(from: Date()))
                            .font(.system(size: 19, weight: .semibold, design: .rounded))
                            .foregroundColor(Color.white.opacity(0.84))
                        Text(verbatim: String(m.time.prefix(5)))
                            .font(.system(size: 146, weight: .bold, design: .rounded))
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.95), Color.white.opacity(0.58)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .shadow(color: .black.opacity(0.28), radius: 18, y: 6)
                        Spacer()
                    }
                    .padding(.top, max(54, m.notchH + 26))
                    .allowsHitTesting(false)

                    if let fgMask = depth.foregroundMaskImage {
                        Image(nsImage: fgMask)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                    }

                    LinearGradient(
                        colors: [Color.clear, Color.black.opacity(0.45), Color.black.opacity(0.84)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                } else if let art = m.nowPlaying?.artImage {
                    // Зеркальный мягко размытый фон обложки без чёрных полос (Movie Mode)
                    HStack(spacing: 0) {
                        Image(nsImage: art)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .scaleEffect(x: -1.15, y: 1.15)
                        Image(nsImage: art)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .scaleEffect(x: 1.15, y: 1.15)
                    }
                    .blur(radius: 62)
                    .opacity(0.48 + min(0.18, pulse * 0.16))
                    .overlay(Color(red: 0.024, green: 0.027, blue: 0.039).opacity(0.54))
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                }

                // Контурное свечение по периметру экрана MacBook (бьётся в такт реальному системному звуку CoreAudio vDSP)
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(
                        glowTint.opacity(0.36 + min(0.52, pulse * 0.45 + rms * 0.25)),
                        lineWidth: 10 + CGFloat(pulse * 14)
                    )
                    .blur(radius: 22 + CGFloat(pulse * 16))
                    .padding(6)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                RadialGradient(
                    colors: [
                        glowTint.opacity(0.20 + min(0.18, pulse * 0.18)),
                        Color.clear
                    ],
                    center: .center,
                    startRadius: 24,
                    endRadius: 520
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)

                VStack(spacing: 0) {
                    if !hasDepthClock {
                        // Верхние системные часы и дата прямо под физическим вырезом камеры
                        VStack(spacing: 2) {
                            Text(verbatim: String(m.time.prefix(5)))
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .foregroundColor(IslandPalette.inkPrimary)
                            Text(Self.stageDateFormatter.string(from: Date()))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(IslandPalette.inkMuted)
                        }
                        .padding(.top, max(44, m.notchH + 14))
                    }

                    Spacer()

                    // Центральная сцена кинетической лирики / спектра
                    stageCenterContent(frame: frame, pulse: pulse, tint: glowTint, reduceMotion: reduceMotion, compactBottom: hasDepthClock)
                        .padding(.horizontal, 64)

                    if !hasDepthClock {
                        Spacer()
                    }

                    // Нижняя парящая капсула управления и выхода из Stage Mode
                    stageBottomControlBar(tint: glowTint)
                        .padding(.top, hasDepthClock ? 16 : 0)
                        .padding(.bottom, 34)
                }
            }
        }
    }

    @ViewBuilder
    private func stageCenterContent(frame: AudioBeatFrame, pulse: Double, tint: Color, reduceMotion: Bool, compactBottom: Bool) -> some View {
        if let np = m.nowPlaying {
            let win = lyrics.currentWindow(for: np)
            let style = m.stageStyle

            VStack(spacing: compactBottom ? 12 : 20) {
                if !compactBottom && (style == .wave || win == nil) {
                    ArtworkThumb(track: np, size: 132, cornerRadius: 22)
                        .scaleEffect(reduceMotion ? 1.0 : (1.0 + CGFloat(pulse * 0.045)))
                }

                if let win = win {
                    VStack(spacing: compactBottom ? 8 : 16) {
                        if !compactBottom, let prev = win.previous {
                            Text(prev)
                                .font(.system(size: 22, weight: .medium, design: .rounded))
                                .foregroundColor(IslandPalette.inkMuted.opacity(0.65))
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                        }

                        ZStack(alignment: .topTrailing) {
                            if m.wordByWordLyricsOn && win.isSynced {
                                StageWordByWordLyricView(
                                    line: win.current,
                                    lineStart: win.lineStart,
                                    nextLineStart: win.nextLineStart,
                                    positionSeconds: np.positionSeconds,
                                    fontSize: compactBottom ? 34 : (style == .poster ? 48 : 42),
                                    accentTint: tint
                                )
                                .scaleEffect(reduceMotion ? 1.0 : (1.0 + CGFloat(pulse * 0.030)))
                                .padding(.horizontal, 24)
                                .padding(.vertical, 8)
                            } else {
                                Text(win.current)
                                    .font(.system(size: compactBottom ? 34 : (style == .poster ? 48 : 42), weight: .heavy, design: .rounded))
                                    .foregroundColor(IslandPalette.inkPrimary)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(3)
                                    .scaleEffect(reduceMotion ? 1.0 : (1.0 + CGFloat(pulse * 0.035)))
                                    .padding(.horizontal, 24)
                                    .padding(.vertical, 8)
                            }

                            if style == .poster, let word = win.punchWord {
                                Text(word)
                                    .font(.system(size: 14, weight: .black, design: .rounded))
                                    .foregroundColor(.black)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(tint))
                                    .rotationEffect(.degrees(-7))
                                    .offset(x: 12, y: -14)
                            }
                        }
                        .animation(.spring(response: 0.30, dampingFraction: 0.80), value: win.activeIndex)

                        if !compactBottom, let nxt = win.next {
                            Text(nxt)
                                .font(.system(size: 22, weight: .medium, design: .rounded))
                                .foregroundColor(IslandPalette.inkMuted.opacity(0.55))
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                        }
                    }
                } else {
                    VStack(spacing: 8) {
                        Text(np.track)
                            .font(.system(size: compactBottom ? 28 : 38, weight: .heavy, design: .rounded))
                            .foregroundColor(IslandPalette.inkPrimary)
                            .multilineTextAlignment(.center)
                        Text(np.artist)
                            .font(.system(size: compactBottom ? 16 : 20, weight: .medium))
                            .foregroundColor(IslandPalette.inkSecondary)
                    }
                }

                if style == .wave && !compactBottom {
                    HStack(alignment: .center, spacing: 9) {
                        ForEach(0..<frame.visualNineBars.count, id: \.self) { idx in
                            let lv = frame.visualNineBars[idx]
                            Capsule()
                                .fill(tint)
                                .frame(width: 11, height: max(12, CGFloat(lv) * 86))
                        }
                    }
                    .frame(height: 92)
                }
            }
        } else if !compactBottom {
            Text("Запустите трек в Spotify или Apple Music")
                .font(.system(size: 24, weight: .semibold))
                .foregroundColor(IslandPalette.inkSecondary)
        }
    }

    private func stageBottomControlBar(tint: Color) -> some View {
        HStack(spacing: 16) {
            if let np = m.nowPlaying {
                ArtworkThumb(track: np, size: 40, cornerRadius: 9)
                VStack(alignment: .leading, spacing: 3) {
                    Text(np.track)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(IslandPalette.inkPrimary)
                        .lineLimit(1)
                    Text(np.artist)
                        .font(.system(size: 11))
                        .foregroundColor(IslandPalette.inkMuted)
                        .lineLimit(1)
                }
                .frame(width: 160, alignment: .leading)

                TrackScrubBarView(track: np, accent: tint, scale: 1.05) { targetSec in
                    m.seekMusic(to: targetSec)
                }
                .frame(width: 210)

                HStack(spacing: 10) {
                    Button { m.controlMusic("previous track") } label: {
                        Image(systemName: "backward.fill").font(.system(size: 13, weight: .semibold))
                            .foregroundColor(IslandPalette.inkPrimary)
                    }
                    .buttonStyle(.plain)
                    .background(PointerCursorArea(.pointingHand))

                    Button { m.controlMusic("playpause") } label: {
                        Image(systemName: np.playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.black)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(tint))
                    }
                    .buttonStyle(.plain)
                    .background(PointerCursorArea(.pointingHand))

                    Button { m.controlMusic("next track") } label: {
                        Image(systemName: "forward.fill").font(.system(size: 13, weight: .semibold))
                            .foregroundColor(IslandPalette.inkPrimary)
                    }
                    .buttonStyle(.plain)
                    .background(PointerCursorArea(.pointingHand))
                }
            }

            Divider().frame(height: 22).background(Color.white.opacity(0.2))

            Button {
                m.wordByWordLyricsOn.toggle()
            } label: {
                Text("По словам")
                    .font(.system(size: 10.5, weight: m.wordByWordLyricsOn ? .bold : .medium))
                    .foregroundColor(m.wordByWordLyricsOn ? .black : IslandPalette.inkSecondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(m.wordByWordLyricsOn ? tint : Color.white.opacity(0.10)))
            }
            .buttonStyle(.plain)
            .background(PointerCursorArea(.pointingHand))

            Button {
                if depth.hasDepthPair {
                    m.depthStageClockOn.toggle()
                } else {
                    depth.pickAndGenerateStageWallpaper()
                    m.depthStageClockOn = true
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.system(size: 10, weight: .semibold))
                    Text(depth.hasDepthPair ? "Depth" : "Depth фон")
                        .font(.system(size: 10.5, weight: (m.depthStageClockOn && depth.hasDepthPair) ? .bold : .medium))
                }
                .foregroundColor((m.depthStageClockOn && depth.hasDepthPair) ? .black : IslandPalette.inkSecondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill((m.depthStageClockOn && depth.hasDepthPair) ? tint : Color.white.opacity(0.10)))
            }
            .buttonStyle(.plain)
            .background(PointerCursorArea(.pointingHand))

            // Переключатель 3 визуальных стилей Stage Mode (Импульс / Постер / Спектр)
            HStack(spacing: 4) {
                ForEach(MusicStageStyle.allCases) { st in
                    let active = m.stageStyle == st
                    Button {
                        m.stageStyleRaw = st.rawValue
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: st.symbolName)
                                .font(.system(size: 10, weight: .semibold))
                            Text(st.title)
                                .font(.system(size: 10.5, weight: active ? .bold : .medium))
                        }
                        .foregroundColor(active ? .black : IslandPalette.inkSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(active ? tint : Color.white.opacity(0.10)))
                    }
                    .buttonStyle(.plain)
                    .background(PointerCursorArea(.pointingHand))
                }
            }

            Button {
                onClose()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                    Text("Закрыть · Esc")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundColor(IslandPalette.inkPrimary)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.14))
                        .overlay(Capsule().stroke(Color.white.opacity(0.28), lineWidth: 0.8))
                )
            }
            .buttonStyle(.plain)
            .background(PointerCursorArea(.pointingHand))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(
            Capsule()
                .fill(Color(red: 0.07, green: 0.08, blue: 0.11).opacity(0.92))
                .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.9))
        )
    }
}

private struct StageWordByWordLyricView: View {
    let line: String
    let lineStart: Double
    let nextLineStart: Double?
    let positionSeconds: Double
    let fontSize: CGFloat
    let accentTint: Color

    var body: some View {
        let tokens = LyricsWordTiming.wordTokens(
            for: line,
            lineStart: lineStart,
            nextLineStart: nextLineStart,
            positionSeconds: positionSeconds
        )
        let combined = tokens.reduce(Text("")) { acc, tok in
            let prefix = tok.id == 0 ? "" : " "
            let color: Color = tok.lit
                ? IslandPalette.inkPrimary
                : IslandPalette.inkMuted.opacity(0.48 + 0.35 * tok.progress)
            return acc + Text(prefix + tok.word).foregroundColor(color)
        }
        combined
            .font(.system(size: fontSize, weight: .heavy, design: .rounded))
            .multilineTextAlignment(.center)
            .lineLimit(3)
    }
}
