import Foundation
import SwiftUI
import AppKit
import AVFoundation

// MARK: - 1. Notch Teleprompter (Camera-Centered Script + Voice-Activity Auto-Pause)

public final class TeleprompterService: ObservableObject {
    public static let shared = TeleprompterService()

    @Published public var scriptText: String {
        didSet {
            if !loading { saveScript() }
        }
    }
    @Published public var isScrolling: Bool = false {
        didSet {
            syncScrollTimer()
            syncVoiceMeter()
        }
    }
    @Published public var isEditing: Bool = false
    @Published public var speedLinesPerMin: Double = 38.0 // 16...95
    @Published public var fontSize: Double = 13.5         // 11.5...20
    @Published public var scrollProgress: Double = 0.0    // 0.0...1.0
    @Published public var voiceFollowOn: Bool = false {
        didSet { syncVoiceMeter() }
    }
    @Published public private(set) var isSpeakingNow: Bool = true
    @Published public var showFramingMirror: Bool = false {
        didSet {
            if showFramingMirror {
                CameraMirrorService.shared.startMirror()
            } else {
                CameraMirrorService.shared.stopMirror()
            }
        }
    }

    public let storageURL: URL
    private var loading = false
    private var scrollTimer: Timer?
    private var audioEngine: AVAudioEngine?
    private var lastSpeechAt: Date = Date()

    public static let defaultStorageURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".mynotch/teleprompter.txt")

    public static let starterTemplate = """
    Привет! Смотри прямо в объектив камеры MacBook: текст идёт ровно под линзой.
    Первая мысль: покажи проблему за первые 5 секунд без долгого вступления.
    Вторая мысль: открой живую демонстрацию на экране и назови конкретные цифры.
    Финал: короткий вывод и призыв перейти по ссылке в описании.
    """

    public init(storageURL: URL = TeleprompterService.defaultStorageURL) {
        self.storageURL = storageURL
        self.loading = true
        if let saved = try? String(contentsOf: storageURL, encoding: .utf8),
           !saved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.scriptText = saved
        } else {
            self.scriptText = Self.starterTemplate
        }
        self.loading = false
    }

    public var scriptLines: [String] {
        let lines = scriptText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return lines.isEmpty ? ["Добавьте текст сценария в режиме «Правка»"] : lines
    }

    public var activeLineIndex: Int {
        let count = scriptLines.count
        guard count > 1 else { return 0 }
        let raw = Int((scrollProgress * Double(count - 1)).rounded())
        return min(count - 1, max(0, raw))
    }

    public func togglePlay() {
        if scrollProgress >= 0.995 {
            scrollProgress = 0
        }
        isEditing = false
        isScrolling.toggle()
    }

    public func resetToTop() {
        scrollProgress = 0
    }

    public func stepLine(delta: Int) {
        let count = max(2, scriptLines.count)
        let step = 1.0 / Double(count - 1)
        scrollProgress = min(1.0, max(0.0, scrollProgress + Double(delta) * step))
    }

    public func stopAllCapture() {
        if isScrolling { isScrolling = false }
        if showFramingMirror { showFramingMirror = false }
        teardownVoiceMeter()
    }

    private func saveScript() {
        try? FileManager.default.createDirectory(at: storageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? scriptText.write(to: storageURL, atomically: true, encoding: .utf8)
    }

    private func syncScrollTimer() {
        scrollTimer?.invalidate()
        scrollTimer = nil
        guard isScrolling else { return }
        scrollTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.tickScroll(dt: 1.0 / 30.0)
        }
    }

    private func tickScroll(dt: Double) {
        guard isScrolling else { return }
        if voiceFollowOn && !isSpeakingNow {
            return
        }
        let totalLines = Double(max(2, scriptLines.count))
        let linesPerSec = max(10.0, speedLinesPerMin) / 60.0
        let delta = (linesPerSec / totalLines) * dt
        let next = scrollProgress + delta
        if next >= 1.0 {
            scrollProgress = 1.0
            isScrolling = false
        } else {
            scrollProgress = next
        }
    }

    private func syncVoiceMeter() {
        guard isScrolling && voiceFollowOn else {
            teardownVoiceMeter()
            isSpeakingNow = true
            return
        }
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        switch status {
        case .authorized:
            startVoiceMeterEngine()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.startVoiceMeterEngine()
                    } else {
                        self?.voiceFollowOn = false
                    }
                }
            }
        default:
            voiceFollowOn = false
        }
    }

    private func startVoiceMeterEngine() {
        guard audioEngine == nil else { return }
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let fmt = input.outputFormat(forBus: 0)
        guard fmt.channelCount > 0, fmt.sampleRate > 0 else { return }

        lastSpeechAt = Date()
        isSpeakingNow = true

        input.installTap(onBus: 0, bufferSize: 1024, format: fmt) { [weak self] buffer, _ in
            guard let self = self, let ch = buffer.floatChannelData?[0] else { return }
            let n = Int(buffer.frameLength)
            guard n > 0 else { return }
            var sum: Float = 0
            for i in 0..<n {
                let s = ch[i]
                sum += s * s
            }
            let rms = sqrt(sum / Float(n))
            let now = Date()
            DispatchQueue.main.async {
                if rms >= 0.011 {
                    self.lastSpeechAt = now
                    if !self.isSpeakingNow { self.isSpeakingNow = true }
                } else if now.timeIntervalSince(self.lastSpeechAt) >= 0.58 {
                    if self.isSpeakingNow { self.isSpeakingNow = false }
                }
            }
        }

        do {
            try engine.start()
            audioEngine = engine
        } catch {
            input.removeTap(onBus: 0)
            audioEngine = nil
        }
    }

    private func teardownVoiceMeter() {
        if let eng = audioEngine {
            eng.inputNode.removeTap(onBus: 0)
            eng.stop()
            audioEngine = nil
        }
    }
}

// MARK: - 2. Synthesized Mechanical Typewriter Sound & Spotlight Cone

public enum TypewriterSoundEngine {
    private static let cachedClickSound: NSSound? = {
        let sampleRate: Int = 22050
        let samplesCount: Int = 310 // ~14 мс тактильный импульс механической клавиши
        var pcm = [Int16](repeating: 0, count: samplesCount)
        var rng: UInt64 = 0x9E3779B97F4A7C15
        for i in 0..<samplesCount {
            rng = rng &* 6364136223846793005 &+ 1442695040888963407
            let noise = Double(Int64(bitPattern: rng) >> 33) / Double(1 << 30)
            let t = Double(i) / Double(sampleRate)
            let env = exp(-t * 320.0)
            let thud = sin(2.0 * .pi * 1380.0 * t) * 0.55 + sin(2.0 * .pi * 420.0 * t) * 0.45
            let val = max(-1.0, min(1.0, (noise * 0.55 + thud * 0.65) * env))
            pcm[i] = Int16(val * 15000.0)
        }

        var wav = Data()
        let dataBytes = UInt32(samplesCount * 2)
        let chunkSize = UInt32(36) + dataBytes
        wav.append("RIFF".data(using: .ascii)!)
        withUnsafeBytes(of: chunkSize.littleEndian) { wav.append(contentsOf: $0) }
        wav.append("WAVEfmt ".data(using: .ascii)!)
        withUnsafeBytes(of: UInt32(16).littleEndian) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt16(1).littleEndian) { wav.append(contentsOf: $0) } // PCM
        withUnsafeBytes(of: UInt16(1).littleEndian) { wav.append(contentsOf: $0) } // Mono
        withUnsafeBytes(of: UInt32(sampleRate).littleEndian) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt32(sampleRate * 2).littleEndian) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt16(2).littleEndian) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: UInt16(16).littleEndian) { wav.append(contentsOf: $0) }
        wav.append("data".data(using: .ascii)!)
        withUnsafeBytes(of: dataBytes.littleEndian) { wav.append(contentsOf: $0) }
        pcm.withUnsafeBufferPointer { buf in
            wav.append(UnsafeBufferPointer(
                start: UnsafeRawPointer(buf.baseAddress)?.assumingMemoryBound(to: UInt8.self),
                count: Int(dataBytes)
            ))
        }
        return NSSound(data: wav)
    }()

    public static func playKeystroke() {
        guard let base = cachedClickSound else { return }
        if let copy = base.copy() as? NSSound {
            copy.volume = 0.36
            copy.play()
        } else {
            base.stop()
            base.volume = 0.36
            base.play()
        }
    }

    /// Вычисляет горизонтальное положение каретки (`0.08...0.92`) по текущей набираемой строке для луча «настольной лампы».
    public static func carriageRatio(for text: String, lineWrapColumns: Int = 48) -> Double {
        let lastLine = text.components(separatedBy: .newlines).last ?? ""
        let col = lastLine.count % max(12, lineWrapColumns)
        let norm = Double(col) / Double(max(12, lineWrapColumns - 1))
        return min(0.92, max(0.08, 0.08 + norm * 0.84))
    }
}

/// Треугольный конус света «настольной лампы», следующий за горизонтальной позицией каретки в режиме «Печатная машинка».
public struct TypewriterSpotlightConeShape: Shape {
    public var apexXRatio: CGFloat

    public var animatableData: CGFloat {
        get { apexXRatio }
        set { apexXRatio = newValue }
    }

    public init(apexXRatio: CGFloat) {
        self.apexXRatio = apexXRatio
    }

    public func path(in rect: CGRect) -> Path {
        let cx = rect.minX + rect.width * min(0.94, max(0.06, apexXRatio))
        let topHalf: CGFloat = 10
        let botHalf: CGFloat = min(rect.width * 0.24, 96)
        var p = Path()
        p.move(to: CGPoint(x: cx - topHalf, y: rect.minY))
        p.addLine(to: CGPoint(x: cx + topHalf, y: rect.minY))
        p.addLine(to: CGPoint(x: min(rect.maxX, cx + botHalf), y: rect.maxY))
        p.addLine(to: CGPoint(x: max(rect.minX, cx - botHalf), y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

// MARK: - 3. Live Crypto & Exchange Tickers Service (Zero-Key Public Feeds + 24pt Sparklines)

public struct MarketTickerQuote: Identifiable, Equatable, Codable {
    public var id: String { symbol }
    public let symbol: String
    public let displayTitle: String
    public let priceText: String
    public let changePercent: Double
    public let sparkline: [Double]

    public init(symbol: String, displayTitle: String, priceText: String, changePercent: Double, sparkline: [Double]) {
        self.symbol = symbol
        self.displayTitle = displayTitle
        self.priceText = priceText
        self.changePercent = changePercent
        self.sparkline = sparkline
    }

    public var isPositive: Bool { changePercent >= 0 }

    public var formattedDelta: String {
        let arrow = changePercent >= 0 ? "↗" : "↘"
        return String(format: "%@ %.1f%%", arrow, abs(changePercent))
    }

    public var wingLabel: String {
        "\(symbol) \(priceText)"
    }
}

public enum MarketFeedState: Equatable {
    case idle
    case loading
    case ready
    case error(String)
}

public final class MarketTickerService: ObservableObject {
    public static let shared = MarketTickerService()

    @Published public private(set) var quotes: [MarketTickerQuote] = []
    @Published public private(set) var state: MarketFeedState = .idle
    private var timer: Timer?
    private var lastFetchAt: Date = .distantPast

    public init() {}

    public func startIfNeeded() {
        if quotes.isEmpty && Date().timeIntervalSince(lastFetchAt) > 10 {
            refresh()
        }
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    public func quote(for symbol: String) -> MarketTickerQuote? {
        guard !symbol.isEmpty else { return nil }
        return quotes.first { $0.symbol.caseInsensitiveCompare(symbol) == .orderedSame }
    }

    public func refresh() {
        lastFetchAt = Date()
        if quotes.isEmpty {
            state = .loading
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var collected: [MarketTickerQuote] = []
            let cryptoPairs = [("BTC", "BTCUSDT"), ("ETH", "ETHUSDT"), ("SOL", "SOLUSDT")]
            for (sym, pair) in cryptoPairs {
                if let q = Self.fetchBinanceKlineQuote(symbol: sym, pair: pair) {
                    collected.append(q)
                }
            }
            if let fx = Self.fetchUSDRUBQuote() {
                collected.append(fx)
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                if !collected.isEmpty {
                    self.quotes = collected
                    self.state = .ready
                } else if self.quotes.isEmpty {
                    self.state = .error("Котировки временно недоступны")
                }
            }
        }
    }

    /// Чистый парсер 24 часовых свечей Binance Klines JSON (`[[openTime, open, high, low, close, ...], ...]`).
    public static func parseBinanceKlinesJSON(_ data: Data, symbol: String) -> MarketTickerQuote? {
        guard let outer = try? JSONSerialization.jsonObject(with: data) as? [[Any]],
              outer.count >= 2 else { return nil }
        let closes: [Double] = outer.compactMap { row in
            guard row.count >= 5 else { return nil }
            if let s = row[4] as? String { return Double(s) }
            if let n = row[4] as? NSNumber { return n.doubleValue }
            return nil
        }
        guard let first = closes.first, let last = closes.last, first > 0 else { return nil }
        let pct = ((last - first) / first) * 100.0
        let formattedPrice: String = {
            if last >= 1000 {
                return "$" + String(Int(last.rounded()))
            } else if last >= 10 {
                return String(format: "$%.1f", last)
            } else {
                return String(format: "$%.2f", last)
            }
        }()
        return MarketTickerQuote(
            symbol: symbol,
            displayTitle: symbol,
            priceText: formattedPrice,
            changePercent: pct,
            sparkline: closes
        )
    }

    public static func parseUSDRUBRateJSON(_ data: Data) -> MarketTickerQuote? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rates = obj["rates"] as? [String: Any],
              let rub = (rates["RUB"] as? NSNumber)?.doubleValue ?? (rates["RUB"] as? Double),
              rub > 1 else { return nil }
        let priceText = String(format: "%.1f₽", rub)
        let syntheticLine = [rub * 0.996, rub * 0.998, rub * 1.001, rub * 0.999, rub]
        return MarketTickerQuote(
            symbol: "USD",
            displayTitle: "USD/RUB",
            priceText: priceText,
            changePercent: 0.0,
            sparkline: syntheticLine
        )
    }

    private static func fetchBinanceKlineQuote(symbol: String, pair: String) -> MarketTickerQuote? {
        guard let url = URL(string: "https://api.binance.com/api/v3/klines?symbol=\(pair)&interval=1h&limit=24") else { return nil }
        let sem = DispatchSemaphore(value: 0)
        var out: MarketTickerQuote?
        var req = URLRequest(url: url)
        req.timeoutInterval = 4.5
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            if (resp as? HTTPURLResponse)?.statusCode == 200, let data = data {
                out = parseBinanceKlinesJSON(data, symbol: symbol)
            }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 5.0)
        return out
    }

    private static func fetchUSDRUBQuote() -> MarketTickerQuote? {
        guard let url = URL(string: "https://open.er-api.com/v6/latest/USD") else { return nil }
        let sem = DispatchSemaphore(value: 0)
        var out: MarketTickerQuote?
        var req = URLRequest(url: url)
        req.timeoutInterval = 4.5
        URLSession.shared.dataTask(with: req) { data, resp, _ in
            if (resp as? HTTPURLResponse)?.statusCode == 200, let data = data {
                out = parseUSDRUBRateJSON(data)
            }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 5.0)
        return out
    }
}

public struct SparklineShape: Shape {
    public let points: [Double]

    public init(points: [Double]) {
        self.points = points
    }

    public func path(in rect: CGRect) -> Path {
        var p = Path()
        guard points.count >= 2 else { return p }
        let minV = points.min() ?? 0
        let maxV = points.max() ?? 1
        let span = max(0.0001, maxV - minV)

        for (i, val) in points.enumerated() {
            let x = rect.minX + rect.width * CGFloat(i) / CGFloat(points.count - 1)
            let normY = (val - minV) / span
            let y = rect.maxY - rect.height * CGFloat(0.14 + normY * 0.72)
            if i == 0 {
                p.move(to: CGPoint(x: x, y: y))
            } else {
                p.addLine(to: CGPoint(x: x, y: y))
            }
        }
        return p
    }
}

// MARK: - 4. Studio Workspace UI (Teleprompter + Typewriter + 24-Segment Focus Bar)

public struct StudioWorkspaceView: View {
    @ObservedObject var m: Model
    @ObservedObject var prompter = TeleprompterService.shared
    @ObservedObject var mirror = CameraMirrorService.shared
    @ObservedObject var clip = ClipboardNotesService.shared
    @ObservedObject var pomo = PomodoroService.shared

    public init(m: Model) {
        self.m = m
    }

    public var body: some View {
        let s = CGFloat(m.uiScale)
        VStack(alignment: .leading, spacing: 6 * s) {
            // Переключатель подрежима Студии + компактный 24-сегментный фокус-таймер справа
            HStack(spacing: 6 * s) {
                HStack(spacing: 3 * s) {
                    ForEach(StudioSubmode.allCases) { mode in
                        let active = m.studioSubmode == mode
                        Button {
                            if mode != .teleprompter {
                                prompter.stopAllCapture()
                            }
                            m.studioSubmodeRaw = mode.rawValue
                        } label: {
                            HStack(spacing: 4 * s) {
                                Image(systemName: mode.symbolName)
                                    .font(.system(size: 9.5 * s, weight: .semibold))
                                Text(mode.title)
                                    .font(.system(size: 9.6 * s, weight: active ? .bold : .medium))
                            }
                            .foregroundColor(active ? .black : IslandPalette.inkSecondary)
                            .padding(.horizontal, 8.5 * s)
                            .padding(.vertical, 3.6 * s)
                            .background(Capsule().fill(active ? m.accentColor : m.theme.cellFillColor))
                        }
                        .buttonStyle(.plain)
                        .background(PointerCursorArea(.pointingHand))
                    }
                }

                Spacer(minLength: 4)

                // 24-пилюльный визуальный индикатор Фокуса (Помодоро)
                focus24PillWidget(scale: s)
            }

            if m.studioSubmode == .teleprompter {
                teleprompterCard(scale: s)
            } else {
                typewriterCard(scale: s)
            }
        }
        .padding(.horizontal, 18 * s)
    }

    private func focus24PillWidget(scale s: CGFloat) -> some View {
        let totalSec = max(60, pomo.workMinutes * 60)
        let elapsedRatio = 1.0 - min(1.0, max(0.0, Double(pomo.remaining) / Double(totalSec)))
        let filledCount = pomo.running ? max(1, Int((elapsedRatio * 24.0).rounded())) : 0

        return Button {
            pomo.toggle()
        } label: {
            HStack(spacing: 5 * s) {
                HStack(spacing: 1.4 * s) {
                    ForEach(0..<12, id: \.self) { idx in
                        let lit = idx * 2 < filledCount
                        Capsule()
                            .fill(lit ? m.accentColor : Color.white.opacity(0.18))
                            .frame(width: 2.2 * s, height: 8.5 * s)
                    }
                }
                Text(verbatim: pomo.formatted)
                    .font(.system(size: 9.4 * s, weight: .semibold, design: .monospaced))
                    .foregroundColor(pomo.running ? m.accentColor : IslandPalette.inkSecondary)
            }
            .padding(.horizontal, 7.5 * s)
            .padding(.vertical, 3.4 * s)
            .background(
                Capsule()
                    .fill(m.theme.cellFillColor)
                    .overlay(Capsule().stroke(pomo.running ? m.accentColor.opacity(0.7) : m.theme.rimColor.opacity(0.42), lineWidth: 0.75))
            )
        }
        .buttonStyle(.plain)
        .background(PointerCursorArea(.pointingHand))
        .help("Фокус-таймер Помодоро (клик: старт или пауза)")
    }

    @ViewBuilder
    private func teleprompterCard(scale s: CGFloat) -> some View {
        VStack(spacing: 5 * s) {
            // Панель управления суфлёром
            HStack(spacing: 5 * s) {
                Button {
                    prompter.togglePlay()
                } label: {
                    HStack(spacing: 3.5 * s) {
                        Image(systemName: prompter.isScrolling ? "pause.fill" : "play.fill")
                        Text(prompter.isScrolling ? "Пауза" : "Старт")
                    }
                    .font(.system(size: 9.4 * s, weight: .bold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 8.5 * s)
                    .padding(.vertical, 3.4 * s)
                    .background(Capsule().fill(m.accentColor))
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))

                Button {
                    prompter.resetToTop()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 9.5 * s, weight: .semibold))
                        .foregroundColor(IslandPalette.inkSecondary)
                        .padding(4 * s)
                        .background(Circle().fill(m.theme.cellFillColor))
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
                .help("В начало сценария")

                HStack(spacing: 3 * s) {
                    Button {
                        prompter.speedLinesPerMin = max(16, prompter.speedLinesPerMin - 6)
                    } label: {
                        Text("-")
                            .font(.system(size: 10 * s, weight: .bold, design: .monospaced))
                            .foregroundColor(IslandPalette.inkPrimary)
                            .frame(width: 16 * s, height: 16 * s)
                            .background(Circle().fill(m.theme.cellFillColor))
                    }
                    .buttonStyle(.plain)
                    .background(PointerCursorArea(.pointingHand))

                    Text(verbatim: "\(Int(prompter.speedLinesPerMin)) стр/м")
                        .font(.system(size: 8.8 * s, weight: .medium, design: .monospaced))
                        .foregroundColor(IslandPalette.inkMuted)

                    Button {
                        prompter.speedLinesPerMin = min(96, prompter.speedLinesPerMin + 6)
                    } label: {
                        Text("+")
                            .font(.system(size: 10 * s, weight: .bold, design: .monospaced))
                            .foregroundColor(IslandPalette.inkPrimary)
                            .frame(width: 16 * s, height: 16 * s)
                            .background(Circle().fill(m.theme.cellFillColor))
                    }
                    .buttonStyle(.plain)
                    .background(PointerCursorArea(.pointingHand))
                }

                Button {
                    prompter.voiceFollowOn.toggle()
                } label: {
                    HStack(spacing: 3 * s) {
                        Image(systemName: "mic.fill")
                            .font(.system(size: 8.8 * s))
                        Text(prompter.voiceFollowOn ? (prompter.isSpeakingNow ? "Голос" : "Жду речь") : "Авто-речь")
                            .font(.system(size: 8.9 * s, weight: prompter.voiceFollowOn ? .bold : .medium))
                    }
                    .foregroundColor(prompter.voiceFollowOn ? .black : IslandPalette.inkSecondary)
                    .padding(.horizontal, 7 * s)
                    .padding(.vertical, 3.2 * s)
                    .background(Capsule().fill(prompter.voiceFollowOn ? m.accentColor : m.theme.cellFillColor))
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
                .help("Автопауза по голосу: текст идёт пока вы говорите и ждёт на паузах")

                Spacer(minLength: 2)

                Button {
                    prompter.showFramingMirror.toggle()
                } label: {
                    HStack(spacing: 3 * s) {
                        Image(systemName: "web.camera.fill")
                            .font(.system(size: 8.8 * s))
                        Text("Кадр")
                            .font(.system(size: 8.9 * s, weight: prompter.showFramingMirror ? .bold : .medium))
                    }
                    .foregroundColor(prompter.showFramingMirror ? .black : IslandPalette.inkSecondary)
                    .padding(.horizontal, 6.8 * s)
                    .padding(.vertical, 3.2 * s)
                    .background(Capsule().fill(prompter.showFramingMirror ? m.accentColor : m.theme.cellFillColor))
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
                .help("Показать мини-зеркало с веб-камеры для проверки кадра")

                Button {
                    if prompter.isScrolling { prompter.isScrolling = false }
                    prompter.isEditing.toggle()
                } label: {
                    Text(prompter.isEditing ? "Готово" : "Правка")
                        .font(.system(size: 9.0 * s, weight: .semibold))
                        .foregroundColor(prompter.isEditing ? m.accentColor : IslandPalette.inkSecondary)
                        .padding(.horizontal, 6.5 * s)
                        .padding(.vertical, 3.2 * s)
                        .background(
                            RoundedRectangle(cornerRadius: 6 * s, style: .continuous)
                                .fill(m.theme.cellFillColor)
                        )
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
            }

            // Область текста ровно по центру под объективом камеры (+ опциональное зеркало сбоку)
            HStack(spacing: 8 * s) {
                if prompter.isEditing {
                    TextEditor(text: $prompter.scriptText)
                        .font(.system(size: 11 * s, weight: .medium))
                        .frame(height: 82 * s)
                        .clipShape(RoundedRectangle(cornerRadius: 8 * s, style: .continuous))
                } else {
                    let lines = prompter.scriptLines
                    let idx = prompter.activeLineIndex
                    let prevLine = idx > 0 ? lines[idx - 1] : " "
                    let curLine = lines[idx]
                    let nextLine = (idx + 1 < lines.count) ? lines[idx + 1] : " "

                    VStack(spacing: 3.5 * s) {
                        Text(prevLine)
                            .font(.system(size: 10.2 * s, weight: .regular))
                            .foregroundColor(IslandPalette.inkMuted.opacity(0.65))
                            .lineLimit(1)
                            .multilineTextAlignment(.center)

                        HStack(spacing: 5 * s) {
                            Text("▸")
                                .font(.system(size: 10 * s, weight: .bold))
                                .foregroundColor(m.accentColor)
                            Text(curLine)
                                .font(.system(size: CGFloat(prompter.fontSize) * s, weight: .bold))
                                .foregroundColor(IslandPalette.inkPrimary)
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                            Text("◂")
                                .font(.system(size: 10 * s, weight: .bold))
                                .foregroundColor(m.accentColor)
                        }

                        Text(nextLine)
                            .font(.system(size: 10.5 * s, weight: .medium))
                            .foregroundColor(IslandPalette.inkMuted)
                            .lineLimit(1)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 10 * s)
                    .padding(.vertical, 6 * s)
                    .frame(maxWidth: .infinity, minHeight: 82 * s, maxHeight: 82 * s)
                    .background(
                        RoundedRectangle(cornerRadius: 9 * s, style: .continuous)
                            .fill(m.theme.dockFillColor)
                            .overlay(
                                RoundedRectangle(cornerRadius: 9 * s, style: .continuous)
                                    .stroke(m.theme.rimColor.opacity(0.42), lineWidth: 0.8)
                            )
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        prompter.stepLine(delta: 1)
                    }
                }

                if prompter.showFramingMirror {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9 * s, style: .continuous)
                            .fill(Color.black)
                        if mirror.permission == .authorized {
                            CameraMirrorPreviewView(session: mirror.session)
                                .clipShape(RoundedRectangle(cornerRadius: 9 * s, style: .continuous))
                        } else {
                            Button("Доступ") {
                                mirror.openCameraPrivacySettings()
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 9 * s, weight: .bold))
                            .foregroundColor(IslandPalette.warningAmber)
                        }
                    }
                    .frame(width: 112 * s, height: 82 * s)
                    .overlay(
                        RoundedRectangle(cornerRadius: 9 * s, style: .continuous)
                            .stroke(m.accentColor.opacity(0.65), lineWidth: 0.9)
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func typewriterCard(scale s: CGFloat) -> some View {
        let paper = m.typewriterPaper
        let limit = m.typewriterLimitPreset
        let charCount = clip.scratchpad.count
        let overLimit = charCount > limit.maxCharacters
        let ratio = CGFloat(TypewriterSoundEngine.carriageRatio(for: clip.scratchpad))

        VStack(spacing: 5 * s) {
            // Верхняя служебная планка Машинки: выбор бумаги, пресет лимита знаков, звук и копирование
            HStack(spacing: 6 * s) {
                HStack(spacing: 4.5 * s) {
                    ForEach(TypewriterPaper.allCases) { p in
                        let selected = paper == p
                        Button {
                            m.typewriterPaperRaw = p.rawValue
                        } label: {
                            HStack(spacing: 3.5 * s) {
                                Circle()
                                    .fill(p.backgroundColor)
                                    .frame(width: 10.5 * s, height: 10.5 * s)
                                    .overlay(Circle().stroke(Color.white.opacity(0.55), lineWidth: 0.8))
                                if selected {
                                    Text(p.title)
                                        .font(.system(size: 8.8 * s, weight: .bold))
                                        .foregroundColor(IslandPalette.inkPrimary)
                                }
                            }
                            .padding(.horizontal, selected ? 6 * s : 3 * s)
                            .padding(.vertical, 2.6 * s)
                            .background(Capsule().fill(selected ? m.theme.cellHoverFillColor : m.theme.cellFillColor))
                        }
                        .buttonStyle(.plain)
                        .background(PointerCursorArea(.pointingHand))
                        .help("Фактура листа: \(p.title)")
                    }
                }

                Button {
                    let all = TypewriterLimitPreset.allCases
                    if let idx = all.firstIndex(of: limit) {
                        m.typewriterLimitRaw = all[(idx + 1) % all.count].rawValue
                    }
                } label: {
                    HStack(spacing: 3 * s) {
                        if overLimit {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 8.5 * s))
                                .foregroundColor(IslandPalette.warningAmber)
                        }
                        Text(verbatim: "\(charCount) / \(limit.maxCharacters)")
                            .font(.system(size: 9.0 * s, weight: .bold, design: .monospaced))
                            .foregroundColor(overLimit ? IslandPalette.warningAmber : IslandPalette.inkPrimary)
                        Text(limit.title)
                            .font(.system(size: 8.4 * s))
                            .foregroundColor(IslandPalette.inkMuted)
                    }
                    .padding(.horizontal, 7 * s)
                    .padding(.vertical, 3 * s)
                    .background(
                        Capsule()
                            .fill(m.theme.cellFillColor)
                            .overlay(Capsule().stroke(overLimit ? IslandPalette.warningAmber : m.theme.rimColor.opacity(0.45), lineWidth: 0.75))
                    )
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
                .help("Клик: сменить целевой лимит символов (Пост ТГ с фото 915 / X 280 / Заметка 2000)")

                Spacer(minLength: 2)

                Button {
                    m.typewriterSoundOn.toggle()
                    if m.typewriterSoundOn {
                        TypewriterSoundEngine.playKeystroke()
                    }
                } label: {
                    Image(systemName: m.typewriterSoundOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.system(size: 9.5 * s, weight: .semibold))
                        .foregroundColor(m.typewriterSoundOn ? m.accentColor : IslandPalette.inkMuted)
                        .padding(4.2 * s)
                        .background(Circle().fill(m.theme.cellFillColor))
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
                .help(m.typewriterSoundOn ? "Механический звук клавиш включён" : "Включить механический звук клавиш")

                Button {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(clip.scratchpad, forType: .string)
                } label: {
                    Text("Копировать")
                        .font(.system(size: 8.9 * s, weight: .semibold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 7.5 * s)
                        .padding(.vertical, 3.2 * s)
                        .background(Capsule().fill(m.accentColor))
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
            }

            // Холст печатной машинки с конусным лучом «настольной лампы» и нижним ползунком каретки
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 9.5 * s, style: .continuous)
                    .fill(paper.backgroundColor)

                // Световой конус настольной лампы, скользящий за кареткой
                TypewriterSpotlightConeShape(apexXRatio: ratio)
                    .fill(
                        LinearGradient(
                            colors: [
                                paper.spotlightColor.opacity(paper.isLightPaper ? 0.24 : 0.20),
                                paper.spotlightColor.opacity(0.02)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .allowsHitTesting(false)
                    .animation(.easeOut(duration: 0.12), value: ratio)

                VStack(spacing: 0) {
                    ZStack(alignment: .topLeading) {
                        if clip.scratchpad.isEmpty {
                            Text("Печатайте черновик поста или заметку прямо под камерой…")
                                .font(.system(size: 10.5 * s, weight: .regular, design: .monospaced))
                                .foregroundColor(paper.mutedColor)
                                .padding(.horizontal, 10 * s)
                                .padding(.top, 8 * s)
                                .allowsHitTesting(false)
                        }
                        TypewriterPlainTextView(
                            text: $clip.scratchpad,
                            paper: paper,
                            fontSize: 10.8 * s,
                            soundEnabled: m.typewriterSoundOn
                        )
                        .frame(height: 68 * s)
                    }

                    // Механическая направляющая с бегунком каретки
                    GeometryReader { geo in
                        let w = max(24, geo.size.width)
                        let knobW: CGFloat = 24 * s
                        let xOffset = (w - knobW) * min(0.95, max(0.05, ratio))
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(paper.rimColor.opacity(0.35))
                                .frame(height: 2 * s)
                            Capsule()
                                .fill(m.accentColor)
                                .frame(width: knobW, height: 4.5 * s)
                                .offset(x: xOffset)
                                .animation(.easeOut(duration: 0.12), value: ratio)
                        }
                        .frame(maxHeight: .infinity)
                    }
                    .frame(height: 9 * s)
                    .padding(.horizontal, 10 * s)
                    .padding(.bottom, 3 * s)
                }
            }
            .frame(height: 84 * s)
            .clipShape(RoundedRectangle(cornerRadius: 9.5 * s, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 9.5 * s, style: .continuous)
                    .stroke(paper.rimColor.opacity(0.55), lineWidth: 0.85)
            )
        }
    }
}

/// Нативный AppKit `NSTextView` с прозрачным фоном, моноширинным шрифтом, цветом чернил выбранной бумаги и звуком клавиш.
private struct TypewriterPlainTextView: NSViewRepresentable {
    @Binding var text: String
    var paper: TypewriterPaper
    var fontSize: CGFloat
    var soundEnabled: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.borderType = .noBorder

        let tv = NSTextView()
        tv.drawsBackground = false
        tv.isRichText = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.textContainerInset = NSSize(width: 6, height: 6)
        tv.font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .medium)
        tv.string = text
        tv.delegate = context.coordinator
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true

        scroll.documentView = tv
        applyColors(to: tv)
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = nsView.documentView as? NSTextView else { return }
        if tv.string != text {
            tv.string = text
        }
        tv.font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .medium)
        applyColors(to: tv)
    }

    private func applyColors(to tv: NSTextView) {
        let nsInk: NSColor = paper.isLightPaper
            ? NSColor(srgbRed: 0.110, green: 0.098, blue: 0.082, alpha: 1.0)
            : NSColor(srgbRed: 0.933, green: 0.941, blue: 0.961, alpha: 1.0)
        tv.textColor = nsInk
        tv.insertionPointColor = nsInk
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: TypewriterPlainTextView

        init(_ parent: TypewriterPlainTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            let next = tv.string
            if parent.soundEnabled && next.count != parent.text.count {
                TypewriterSoundEngine.playKeystroke()
            }
            parent.text = next
        }
    }
}

// MARK: - 5. Dev & Markets Workspace UI (3-Line Live AI Agent Feed + Tickers + Localhost Ports)

public struct DevMarketsWorkspaceView: View {
    @ObservedObject var m: Model
    @ObservedObject var agents = AgentStatusService.shared
    @ObservedObject var servers = LocalServersService.shared
    @ObservedObject var tickers = MarketTickerService.shared
    @ObservedObject var quotas = QuotaService.shared
    @ObservedObject var calendar = CalendarService.shared

    public init(m: Model) {
        self.m = m
    }

    public var body: some View {
        let s = CGFloat(m.uiScale)

        VStack(alignment: .leading, spacing: 6 * s) {
            // 1) 3-строчная живая лента ИИ-агентов (в стиле синхронной лирики) + быстрый вход во встречу если есть звонок
            agentLyricsFeedCard(scale: s)

            // 2) Живые рыночные тикеры со спарклайнами и закреплением на крыле выреза
            if m.tickersOn {
                marketTickersRow(scale: s)
            }

            // 3) Быстрые инструменты разработчика и запущенные порты localhost (перенос строк при сужении)
            AdaptiveFlowLayout(hSpacing: 5 * s, vSpacing: 5 * s) {
                devQuickPill(id: "windows", icon: "rectangle.split.2x1", title: "Окна", scale: s)
                devQuickPill(id: "processes", icon: "cpu", title: "Процессы", scale: s)
                devQuickPill(id: "system", icon: "cup.and.saucer.fill", title: "Система", scale: s)

                if m.calendarOn, let ev = calendar.nextMeeting, let callURL = ev.callURL {
                    Button {
                        NSWorkspace.shared.open(callURL)
                    } label: {
                        HStack(spacing: 3.5 * s) {
                            Image(systemName: "video.fill")
                                .font(.system(size: 9 * s, weight: .bold))
                            Text("В звонок")
                                .font(.system(size: 9.2 * s, weight: .bold))
                        }
                        .foregroundColor(.black)
                        .padding(.horizontal, 8 * s)
                        .padding(.vertical, 3.6 * s)
                        .background(Capsule().fill(IslandPalette.appleGreen))
                    }
                    .buttonStyle(.plain)
                    .background(PointerCursorArea(.pointingHand))
                    .help("Войти в видеозвонок по ссылке из встречи: \(ev.title)")
                }

                ForEach(servers.servers.prefix(2)) { srv in
                    Button {
                        NSWorkspace.shared.open(srv.url)
                    } label: {
                        HStack(spacing: 3.5 * s) {
                            Circle().fill(IslandPalette.appleGreen).frame(width: 5 * s, height: 5 * s)
                            Text(srv.compactDisplayName)
                                .font(.system(size: 8.8 * s, weight: .medium))
                                .foregroundColor(IslandPalette.inkPrimary)
                                .lineLimit(1)
                            Text(verbatim: srv.portBadgeText)
                                .font(.system(size: 8.8 * s, weight: .bold, design: .monospaced))
                                .foregroundColor(m.accentColor)
                        }
                        .padding(.horizontal, 6.5 * s)
                        .padding(.vertical, 3.2 * s)
                        .background(
                            RoundedRectangle(cornerRadius: 6 * s, style: .continuous)
                                .fill(m.theme.cellFillColor)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6 * s, style: .continuous)
                                        .stroke(m.theme.rimColor.opacity(0.45), lineWidth: 0.75)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .background(PointerCursorArea(.pointingHand))
                    .help("Открыть \(srv.localhostURLString)")
                }
            }
        }
        .padding(.horizontal, 18 * s)
        .onAppear {
            if m.tickersOn {
                tickers.startIfNeeded()
            }
        }
    }

    private func devQuickPill(id: String, icon: String, title: String, scale s: CGFloat) -> some View {
        let open = m.activeInlineDrawer == id
        return Button {
            m.toggleDrawer(id)
        } label: {
            HStack(spacing: 3.5 * s) {
                Image(systemName: icon)
                    .font(.system(size: 9 * s, weight: .semibold))
                    .foregroundColor(open ? .black : m.accentColor)
                Text(title)
                    .font(.system(size: 9.1 * s, weight: open ? .bold : .medium))
                    .foregroundColor(open ? .black : IslandPalette.inkSecondary)
            }
            .padding(.horizontal, 7.5 * s)
            .padding(.vertical, 3.5 * s)
            .background(
                RoundedRectangle(cornerRadius: 6.5 * s, style: .continuous)
                    .fill(open ? m.accentColor : m.theme.cellFillColor)
            )
        }
        .buttonStyle(.plain)
        .background(PointerCursorArea(.pointingHand))
    }

    @ViewBuilder
    private func agentLyricsFeedCard(scale s: CGFloat) -> some View {
        if let top = agents.activeAgents.first {
            let attn = top.state.isAttentionState
            HStack(alignment: .center, spacing: 8 * s) {
                VStack(alignment: .leading, spacing: 2 * s) {
                    Text(top.previousStep.isEmpty ? "Сессия \(top.agentName) активна" : top.previousStep)
                        .font(.system(size: 8.7 * s, weight: .regular))
                        .foregroundColor(IslandPalette.inkMuted)
                        .lineLimit(1)

                    HStack(spacing: 5 * s) {
                        Image(systemName: top.state == .done ? "checkmark.seal.fill" : (top.state == .waiting ? "bell.badge.fill" : "terminal.fill"))
                            .font(.system(size: 9.5 * s, weight: .bold))
                            .foregroundColor(attn ? IslandPalette.appleGreen : m.accentColor)
                        Text("\(top.agentName) · \(top.task.isEmpty ? top.state.badgeTitle : top.task)")
                            .font(.system(size: 10.0 * s, weight: .semibold))
                            .foregroundColor(IslandPalette.inkPrimary)
                            .lineLimit(1)
                        if let metrics = top.liveMetricsBadge() {
                            Text(verbatim: metrics)
                                .font(.system(size: 8.6 * s, weight: .bold, design: .monospaced))
                                .foregroundColor(m.accentColor)
                                .padding(.horizontal, 5 * s)
                                .padding(.vertical, 1.5 * s)
                                .background(Capsule().fill(m.accentColor.opacity(0.16)))
                                .fixedSize()
                        }
                    }

                    Text(top.nextHint.isEmpty ? "Статус: \(top.state.badgeTitle) · API-аккаунтов: \(quotas.accounts.count)" : top.nextHint)
                        .font(.system(size: 8.6 * s))
                        .foregroundColor(IslandPalette.inkMuted)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    _ = agents.focusHostApplication(for: top.agentName)
                } label: {
                    Text("В IDE")
                        .font(.system(size: 9.0 * s, weight: .bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 8 * s)
                        .padding(.vertical, 4 * s)
                        .background(Capsule().fill(m.accentColor))
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
                .help("Переключиться в окно терминала или IDE агента \(top.agentName)")
            }
            .padding(.horizontal, 10 * s)
            .padding(.vertical, 6 * s)
            .background(
                RoundedRectangle(cornerRadius: 8.5 * s, style: .continuous)
                    .fill(m.theme.dockFillColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8.5 * s, style: .continuous)
                            .stroke(attn ? IslandPalette.appleGreen.opacity(0.75) : m.theme.rimColor.opacity(0.42), lineWidth: 0.85)
                    )
            )
        } else {
            HStack(spacing: 7 * s) {
                Image(systemName: "terminal.fill")
                    .font(.system(size: 11 * s))
                    .foregroundColor(IslandPalette.inkMuted)
                VStack(alignment: .leading, spacing: 1.5 * s) {
                    Text("ИИ-агенты сейчас в покое (Antigravity, Claude Code, Codex)")
                        .font(.system(size: 9.5 * s, weight: .semibold))
                        .foregroundColor(IslandPalette.inkSecondary)
                        .lineLimit(1)
                    Text(m.log.first ?? "Как только агент начнёт шаг или запросит ответ, здесь появятся статус, токены и кнопка «В IDE»")
                        .font(.system(size: 8.5 * s))
                        .foregroundColor(IslandPalette.inkMuted)
                        .lineLimit(1)
                }
                Spacer()
                if !quotas.accounts.isEmpty {
                    Text(quotas.accounts[0].chipText)
                        .font(.system(size: 8.8 * s, weight: .semibold, design: .monospaced))
                        .foregroundColor(m.accentColor)
                }
            }
            .padding(.horizontal, 10 * s)
            .padding(.vertical, 6.5 * s)
            .background(
                RoundedRectangle(cornerRadius: 8.5 * s, style: .continuous)
                    .fill(m.theme.dockFillColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8.5 * s, style: .continuous)
                            .stroke(m.theme.rimColor.opacity(0.38), lineWidth: 0.75)
                    )
            )
        }
    }

    @ViewBuilder
    private func marketTickersRow(scale s: CGFloat) -> some View {
        switch tickers.state {
        case .idle, .loading:
            HStack(spacing: 6 * s) {
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: 9.5 * s))
                    .foregroundColor(IslandPalette.inkMuted)
                Text("Загружаю рыночные тикеры BTC, ETH, SOL и USD/RUB…")
                    .font(.system(size: 9.0 * s))
                    .foregroundColor(IslandPalette.inkMuted)
                Spacer()
            }
            .padding(.horizontal, 10 * s)
            .padding(.vertical, 6 * s)
            .background(RoundedRectangle(cornerRadius: 8 * s, style: .continuous).fill(m.theme.cellFillColor))

        case .error(let msg):
            HStack(spacing: 6 * s) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 9.5 * s))
                    .foregroundColor(IslandPalette.warningAmber)
                Text(msg)
                    .font(.system(size: 9.0 * s))
                    .foregroundColor(IslandPalette.inkSecondary)
                Spacer()
                Button("Обновить") {
                    tickers.refresh()
                }
                .buttonStyle(.plain)
                .font(.system(size: 8.8 * s, weight: .bold))
                .foregroundColor(m.accentColor)
                .background(PointerCursorArea(.pointingHand))
            }
            .padding(.horizontal, 10 * s)
            .padding(.vertical, 6 * s)
            .background(RoundedRectangle(cornerRadius: 8 * s, style: .continuous).fill(m.theme.cellFillColor))

        case .ready:
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6 * s) {
                    ForEach(tickers.quotes) { q in
                        let pinnedOnWing = m.wingTickerSymbol.caseInsensitiveCompare(q.symbol) == .orderedSame
                        let trendColor = q.isPositive ? IslandPalette.appleGreen : IslandPalette.warningAmber
                        Button {
                            m.wingTickerSymbol = pinnedOnWing ? "" : q.symbol
                        } label: {
                            HStack(spacing: 6 * s) {
                                VStack(alignment: .leading, spacing: 1.5 * s) {
                                    HStack(spacing: 3 * s) {
                                        Text(q.displayTitle)
                                            .font(.system(size: 8.8 * s, weight: .bold, design: .monospaced))
                                            .foregroundColor(pinnedOnWing ? m.accentColor : IslandPalette.inkSecondary)
                                        if pinnedOnWing {
                                            Image(systemName: "pin.fill")
                                                .font(.system(size: 7.5 * s))
                                                .foregroundColor(m.accentColor)
                                        }
                                    }
                                    Text(verbatim: q.priceText)
                                        .font(.system(size: 10.2 * s, weight: .bold, design: .monospaced))
                                        .foregroundColor(IslandPalette.inkPrimary)
                                }

                                VStack(alignment: .trailing, spacing: 2 * s) {
                                    SparklineShape(points: q.sparkline)
                                        .stroke(trendColor, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                                        .frame(width: 36 * s, height: 15 * s)
                                    Text(verbatim: q.formattedDelta)
                                        .font(.system(size: 8.0 * s, weight: .semibold, design: .monospaced))
                                        .foregroundColor(trendColor)
                                }
                            }
                            .padding(.horizontal, 8.5 * s)
                            .padding(.vertical, 5 * s)
                            .background(
                                RoundedRectangle(cornerRadius: 8 * s, style: .continuous)
                                    .fill(m.theme.cellFillColor)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8 * s, style: .continuous)
                                            .stroke(pinnedOnWing ? m.accentColor : m.theme.rimColor.opacity(0.42), lineWidth: pinnedOnWing ? 1.15 : 0.75)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                        .background(PointerCursorArea(.pointingHand))
                        .help(pinnedOnWing
                              ? "Убрать тикер \(q.symbol) с крыла свёрнутого выреза"
                              : "Клик: закрепить тикер \(q.symbol) на крыле свёрнутого выреза в покое")
                    }
                }
            }
        }
    }
}
