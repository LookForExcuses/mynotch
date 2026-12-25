import Foundation
import AppKit
import IOKit.pwr_mgt
import Darwin

// MARK: - 1. Smart Calculator, Percentage & Live Currency / Crypto Engine (Pure Swift, Zero NSExpression Crashes)

public struct CalcEvaluationResult: Equatable {
    public let expressionText: String
    public let formattedAnswer: String
    public let rawClipboardValue: String
    public let subtitle: String

    public init(expressionText: String, formattedAnswer: String, rawClipboardValue: String, subtitle: String) {
        self.expressionText = expressionText
        self.formattedAnswer = formattedAnswer
        self.rawClipboardValue = rawClipboardValue
        self.subtitle = subtitle
    }
}

public final class SmartCalcEngine {
    public static let shared = SmartCalcEngine()

    /// Сколько единиц валюты дают за 1 USD (для фиата) и цена 1 монеты в USD (для крипты).
    /// Автоматически обновляется из сети в фоне и мгновенно работает офлайн.
    private let lock = NSLock()
    private var usdToFiatRates: [String: Double] = [
        "USD": 1.0,
        "USDT": 1.0,
        "USDC": 1.0,
        "EUR": 0.92,
        "RUB": 96.5,
        "GBP": 0.79,
        "CNY": 7.24,
        "KZT": 498.0,
        "AED": 3.6725,
        "TRY": 35.2,
        "JPY": 154.0,
    ]
    private var cryptoInUSD: [String: Double] = [
        "BTC": 97_500.0,
        "ETH": 3_450.0,
        "SOL": 195.0,
        "TON": 5.45,
        "BNB": 660.0,
    ]
    private var lastFetchAt: Date = .distantPast

    public init() {}

    public func updateRatesForTesting(usdToFiat: [String: Double]? = nil, cryptoUSD: [String: Double]? = nil) {
        lock.lock()
        defer { lock.unlock() }
        if let f = usdToFiat {
            for (k, v) in f { usdToFiatRates[k.uppercased()] = v }
        }
        if let c = cryptoUSD {
            for (k, v) in c { cryptoInUSD[k.uppercased()] = v }
        }
    }

    public func refreshLiveRatesIfNeeded() {
        let now = Date()
        guard now.timeIntervalSince(lastFetchAt) > 900 else { return }
        lastFetchAt = now

        if let fiatURL = URL(string: "https://open.er-api.com/v6/latest/USD") {
            URLSession.shared.dataTask(with: fiatURL) { [weak self] data, _, _ in
                guard let self = self,
                      let data = data,
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let rates = obj["rates"] as? [String: Any] else { return }
                self.lock.lock()
                for (code, val) in rates {
                    if let d = val as? Double, d > 0 {
                        self.usdToFiatRates[code.uppercased()] = d
                    } else if let n = val as? NSNumber, n.doubleValue > 0 {
                        self.usdToFiatRates[code.uppercased()] = n.doubleValue
                    }
                }
                self.lock.unlock()
            }.resume()
        }

        let pairs = [("BTC", "BTCUSDT"), ("ETH", "ETHUSDT"), ("SOL", "SOLUSDT"), ("TON", "TONUSDT"), ("BNB", "BNBUSDT")]
        for (sym, ticker) in pairs {
            guard let u = URL(string: "https://api.binance.com/api/v3/ticker/price?symbol=\(ticker)") else { continue }
            URLSession.shared.dataTask(with: u) { [weak self] data, _, _ in
                guard let self = self,
                      let data = data,
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let pStr = obj["price"] as? String,
                      let price = Double(pStr), price > 0 else { return }
                self.lock.lock()
                self.cryptoInUSD[sym] = price
                self.lock.unlock()
            }.resume()
        }
    }

    public static func normalizeCurrencyToken(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch t {
        case "usd", "$", "бакс", "баксов", "доллар", "доллара", "долларов": return "USD"
        case "usdt", "тезер": return "USDT"
        case "usdc": return "USDC"
        case "eur", "€", "евро": return "EUR"
        case "rub", "rur", "₽", "руб", "руб.", "рубля", "рублей", "рубли": return "RUB"
        case "gbp", "£", "фунт", "фунтов": return "GBP"
        case "cny", "юань", "юаня", "юаней": return "CNY"
        case "kzt", "₸", "тенге": return "KZT"
        case "aed", "дирхам": return "AED"
        case "try", "лир", "лира", "лиры": return "TRY"
        case "jpy", "¥", "иен": return "JPY"
        case "btc", "bitcoin", "биткоин", "битка": return "BTC"
        case "eth", "ethereum", "эфир", "эфира": return "ETH"
        case "sol", "solana", "солана": return "SOL"
        case "ton", "тон": return "TON"
        case "bnb": return "BNB"
        default: return nil
        }
    }

    public func valueInUSD(amount: Double, currency: String) -> Double? {
        lock.lock()
        defer { lock.unlock() }
        let c = currency.uppercased()
        if let cryptoPrice = cryptoInUSD[c] {
            return amount * cryptoPrice
        }
        if let fiatPerUSD = usdToFiatRates[c], fiatPerUSD > 0 {
            return amount / fiatPerUSD
        }
        return nil
    }

    public func convertFromUSD(usdAmount: Double, to currency: String) -> Double? {
        lock.lock()
        defer { lock.unlock() }
        let c = currency.uppercased()
        if let cryptoPrice = cryptoInUSD[c], cryptoPrice > 0 {
            return usdAmount / cryptoPrice
        }
        if let fiatPerUSD = usdToFiatRates[c] {
            return usdAmount * fiatPerUSD
        }
        return nil
    }

    public func evaluate(_ rawQuery: String) -> CalcEvaluationResult? {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return nil }

        // 1. Конвертация валют и крипты: "250 usd to rub", "0.25 btc in usd", "15000 руб в usd", "$250 в руб"
        if let conv = evaluateCurrencyConversion(trimmed) {
            return conv
        }

        // 2. Процент от числа: "15% от 4800" или "15% of 4800"
        if let pctOf = Self.evaluatePercentOf(trimmed) {
            return pctOf
        }

        // 3. Арифметическое выражение со скобками, степенями, процентами (+20%, -15%) и функциями (sqrt, abs, round)
        return Self.evaluateMathExpression(trimmed)
    }

    private func evaluateCurrencyConversion(_ text: String) -> CalcEvaluationResult? {
        var normalized = text
            .replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "_", with: "")

        // Поддержка записи "$250 to rub" или "250$ в руб"
        if normalized.hasPrefix("$") {
            normalized = String(normalized.dropFirst()) + " usd"
        } else if normalized.hasPrefix("€") {
            normalized = String(normalized.dropFirst()) + " eur"
        }

        let pattern = #"^([0-9]+(?:\.[0-9]+)?)\s*([A-Za-zА-Яа-я$€₽£₸¥\.]+)\s+(?:to|in|в|на|=|->)\s+([A-Za-zА-Яа-я$€₽£₸¥\.]+)$"#
        guard let rx = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = rx.firstMatch(in: normalized, range: NSRange(normalized.startIndex..., in: normalized)),
              let amtRange = Range(match.range(at: 1), in: normalized),
              let fromRange = Range(match.range(at: 2), in: normalized),
              let toRange = Range(match.range(at: 3), in: normalized),
              let amount = Double(normalized[amtRange]),
              let fromCode = Self.normalizeCurrencyToken(String(normalized[fromRange])),
              let toCode = Self.normalizeCurrencyToken(String(normalized[toRange])),
              let usd = valueInUSD(amount: amount, currency: fromCode),
              let converted = convertFromUSD(usdAmount: usd, to: toCode) else {
            return nil
        }

        let formatted = Self.formatNumber(converted, maxFractionDigits: ["BTC", "ETH"].contains(toCode) ? 6 : 2)
        let rawNum = Self.plainNumber(converted, maxFractionDigits: ["BTC", "ETH"].contains(toCode) ? 6 : 2)
        let amtText = Self.formatNumber(amount, maxFractionDigits: 4)
        return CalcEvaluationResult(
            expressionText: "\(amtText) \(fromCode) → \(toCode)",
            formattedAnswer: "\(formatted) \(toCode)",
            rawClipboardValue: rawNum,
            subtitle: "Конвертер валют и крипты · Enter: скопировать \(rawNum)"
        )
    }

    private static func evaluatePercentOf(_ text: String) -> CalcEvaluationResult? {
        let norm = text.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: " ", with: " ")
        let pattern = #"^([0-9]+(?:\.[0-9]+)?)\s*%\s*(?:от|of)\s*([0-9]+(?:\.[0-9]+)?)$"#
        guard let rx = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = rx.firstMatch(in: norm, range: NSRange(norm.startIndex..., in: norm)),
              let r1 = Range(m.range(at: 1), in: norm),
              let r2 = Range(m.range(at: 2), in: norm),
              let pct = Double(norm[r1]),
              let base = Double(norm[r2]) else {
            return nil
        }
        let val = base * (pct / 100.0)
        let fmt = formatNumber(val)
        let raw = plainNumber(val)
        return CalcEvaluationResult(
            expressionText: "\(formatNumber(pct))% от \(formatNumber(base))",
            formattedAnswer: fmt,
            rawClipboardValue: raw,
            subtitle: "Калькулятор процентов · Enter: скопировать"
        )
    }

    private static func evaluateMathExpression(_ text: String) -> CalcEvaluationResult? {
        // Чтобы обычное слово или номер порта ":3000" не считались калькулятором, требуем хотя бы один оператор или функцию
        let clean = text
            .replacingOccurrences(of: ",", with: ".")
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "_", with: "")

        let hasOperator = clean.contains(where: { "+-*/^%".contains($0) })
            || clean.lowercased().contains("sqrt(")
            || clean.lowercased().contains("round(")
            || clean.lowercased().contains("abs(")
        guard hasOperator else { return nil }

        var parser = MathParser(clean)
        guard let value = parser.parseComplete(), value.isFinite else { return nil }
        // Игнорируем случай простого отрицательного числа "-5" без второго операнда
        if Double(clean.trimmingCharacters(in: .whitespaces)) != nil { return nil }

        let fmt = formatNumber(value)
        let raw = plainNumber(value)
        return CalcEvaluationResult(
            expressionText: text,
            formattedAnswer: "= \(fmt)",
            rawClipboardValue: raw,
            subtitle: "Калькулятор · Enter: скопировать результат"
        )
    }

    public static func formatNumber(_ val: Double, maxFractionDigits: Int = 4) -> String {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.groupingSeparator = " "
        nf.decimalSeparator = "."
        nf.minimumFractionDigits = 0
        nf.maximumFractionDigits = maxFractionDigits
        return nf.string(from: NSNumber(value: val)) ?? String(format: "%.\(maxFractionDigits)f", val)
    }

    public static func plainNumber(_ val: Double, maxFractionDigits: Int = 4) -> String {
        if abs(val.rounded() - val) < 1e-9 {
            return String(format: "%.0f", val.rounded())
        }
        var s = String(format: "%.\(maxFractionDigits)f", val)
        while s.contains(".") && (s.hasSuffix("0") || s.hasSuffix(".")) {
            let last = s.removeLast()
            if last == "." { break }
        }
        return s
    }
}

private struct MathParser {
    private let chars: [Character]
    private var idx: Int = 0

    init(_ input: String) {
        self.chars = Array(input)
    }

    mutating func parseComplete() -> Double? {
        guard let v = parseAddSub() else { return nil }
        skipSpaces()
        guard idx == chars.count else { return nil }
        return v
    }

    private mutating func skipSpaces() {
        while idx < chars.count && chars[idx].isWhitespace { idx += 1 }
    }

    private mutating func parseAddSub() -> Double? {
        guard var lhs = parseMulDiv() else { return nil }
        while true {
            skipSpaces()
            guard idx < chars.count, (chars[idx] == "+" || chars[idx] == "-") else { break }
            let op = chars[idx]
            idx += 1
            let savedIdx = idx
            guard let rhs = parseMulDiv() else { return nil }
            skipSpaces()
            // Поддержка записи "1000 + 20%" и "4800 - 15%"
            if idx < chars.count && chars[idx] == "%" {
                // Проверим, не было ли "%" уже съедено на уровне унарного множителя
                idx += 1
                let delta = lhs * (rhs / 100.0)
                lhs = (op == "+") ? (lhs + delta) : (lhs - delta)
            } else {
                _ = savedIdx
                lhs = (op == "+") ? (lhs + rhs) : (lhs - rhs)
            }
        }
        return lhs
    }

    private mutating func parseMulDiv() -> Double? {
        guard var lhs = parsePower() else { return nil }
        while true {
            skipSpaces()
            guard idx < chars.count, (chars[idx] == "*" || chars[idx] == "/") else { break }
            let op = chars[idx]
            idx += 1
            guard var rhs = parsePower() else { return nil }
            skipSpaces()
            if idx < chars.count && chars[idx] == "%" {
                idx += 1
                rhs /= 100.0
            }
            if op == "/" {
                guard abs(rhs) > 1e-15 else { return nil }
                lhs /= rhs
            } else {
                lhs *= rhs
            }
        }
        return lhs
    }

    private mutating func parsePower() -> Double? {
        guard let base = parseUnary() else { return nil }
        skipSpaces()
        if idx < chars.count && chars[idx] == "^" {
            idx += 1
            guard let exp = parsePower() else { return nil }
            return pow(base, exp)
        }
        return base
    }

    private mutating func parseUnary() -> Double? {
        skipSpaces()
        guard idx < chars.count else { return nil }
        if chars[idx] == "+" {
            idx += 1
            return parseUnary()
        }
        if chars[idx] == "-" {
            idx += 1
            guard let v = parseUnary() else { return nil }
            return -v
        }
        return parsePrimary()
    }

    private mutating func parsePrimary() -> Double? {
        skipSpaces()
        guard idx < chars.count else { return nil }

        if chars[idx] == "(" {
            idx += 1
            guard let inner = parseAddSub() else { return nil }
            skipSpaces()
            guard idx < chars.count && chars[idx] == ")" else { return nil }
            idx += 1
            return inner
        }

        if chars[idx].isLetter {
            let start = idx
            while idx < chars.count && chars[idx].isLetter { idx += 1 }
            let fn = String(chars[start..<idx]).lowercased()
            skipSpaces()
            guard idx < chars.count && chars[idx] == "(" else { return nil }
            idx += 1
            guard let arg = parseAddSub() else { return nil }
            skipSpaces()
            guard idx < chars.count && chars[idx] == ")" else { return nil }
            idx += 1
            switch fn {
            case "sqrt": return arg >= 0 ? sqrt(arg) : nil
            case "abs": return abs(arg)
            case "round": return arg.rounded()
            default: return nil
            }
        }

        let start = idx
        var hasDot = false
        while idx < chars.count {
            let c = chars[idx]
            if c.isNumber {
                idx += 1
            } else if c == "." && !hasDot {
                hasDot = true
                idx += 1
            } else {
                break
            }
        }
        guard idx > start, let val = Double(String(chars[start..<idx])) else { return nil }
        return val
    }
}

// MARK: - 2. Persistent Snippets & Prompt Vault (~/.mynotch/snippets.json, survives Mac reboot)

public struct SnippetItem: Identifiable, Codable, Equatable {
    public let id: UUID
    public var title: String
    public var keyword: String
    public var content: String
    public let createdAt: Date

    public init(id: UUID = UUID(), title: String, keyword: String = "", content: String, createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.keyword = keyword
        self.content = content
        self.createdAt = createdAt
    }

    public var previewLine: String {
        let single = content
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return single.count > 52 ? (String(single.prefix(51)) + "…") : single
    }
}

public final class SnippetsVaultService: ObservableObject {
    public static let shared = SnippetsVaultService()

    @Published public var snippets: [SnippetItem] = []
    @Published public var draftTitle: String = ""
    @Published public var draftKeyword: String = ""
    @Published public var draftContent: String = ""
    @Published public var copiedID: UUID?

    public let storageURL: URL

    public static let defaultStorageURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".mynotch/snippets.json")

    public init(storageURL: URL = SnippetsVaultService.defaultStorageURL) {
        self.storageURL = storageURL
        load()
    }

    public func load() {
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode([SnippetItem].self, from: data) else {
            return
        }
        snippets = decoded
    }

    public func save() {
        let fm = FileManager.default
        try? fm.createDirectory(at: storageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(snippets) {
            try? data.write(to: storageURL, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: storageURL.path)
        }
    }

    @discardableResult
    public func addSnippet(title: String, keyword: String = "", content: String) -> SnippetItem? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBody = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanBody.isEmpty else { return nil }
        let finalTitle = cleanTitle.isEmpty ? String(cleanBody.prefix(28)) : cleanTitle
        let cleanKw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = SnippetItem(title: finalTitle, keyword: cleanKw, content: cleanBody)
        snippets.insert(item, at: 0)
        save()
        return item
    }

    public func addFromDraft() {
        guard addSnippet(title: draftTitle, keyword: draftKeyword, content: draftContent) != nil else { return }
        draftTitle = ""
        draftKeyword = ""
        draftContent = ""
    }

    public func remove(id: UUID) {
        snippets.removeAll { $0.id == id }
        save()
    }

    public func copyToPasteboard(_ item: SnippetItem, pb: NSPasteboard = .general) {
        pb.clearContents()
        pb.setString(item.content, forType: .string)
        copiedID = item.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            if self?.copiedID == item.id {
                self?.copiedID = nil
            }
        }
    }

    public func search(_ query: String) -> [SnippetItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return snippets }
        let cleanQ = q.hasPrefix(";") ? String(q.dropFirst()) : q
        return snippets.filter {
            $0.title.lowercased().contains(cleanQ)
            || $0.keyword.lowercased().contains(cleanQ)
            || $0.content.lowercased().contains(cleanQ)
        }
    }
}

// MARK: - 3. 1-Click macOS System Commands (IOKit Caffeinate, Empty Trash, Eject Disks, Desktop Icons, IP, Dark Mode)

public enum CaffeinateDuration: String, CaseIterable, Identifiable {
    case off = "off"
    case oneHour = "1h"
    case twoHours = "2h"
    case indefinite = "inf"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .off: return "Выкл"
        case .oneHour: return "1 час"
        case .twoHours: return "2 часа"
        case .indefinite: return "Бессрочно"
        }
    }

    public var seconds: Int? {
        switch self {
        case .off: return 0
        case .oneHour: return 3600
        case .twoHours: return 7200
        case .indefinite: return nil
        }
    }
}

public final class SystemCommandsService: ObservableObject {
    public static let shared = SystemCommandsService()

    @Published public var caffeinateActive: Bool = false
    @Published public var caffeinateMode: CaffeinateDuration = .off
    @Published public var caffeinateRemainingSeconds: Int?
    @Published public var desktopIconsHidden: Bool = false
    @Published public var lastCommandFeedback: String = ""

    private var powerAssertionID: IOPMAssertionID = 0
    private var countdownTimer: Timer?

    public init() {}

    public var caffeinateChipText: String {
        guard caffeinateActive else { return "Кофеин" }
        if let rem = caffeinateRemainingSeconds, rem > 0 {
            let m = max(1, Int(ceil(Double(rem) / 60.0)))
            return "Кофеин \(m)м"
        }
        return "Кофеин ∞"
    }

    public func toggleCaffeinateQuick() {
        if caffeinateActive {
            setCaffeinate(.off)
        } else {
            setCaffeinate(.indefinite)
        }
    }

    public func setCaffeinate(_ mode: CaffeinateDuration) {
        releaseAssertion()
        countdownTimer?.invalidate()
        countdownTimer = nil

        guard mode != .off else {
            caffeinateActive = false
            caffeinateMode = .off
            caffeinateRemainingSeconds = nil
            lastCommandFeedback = "Кофеин выключен: штатный режим сна восстановлен"
            return
        }

        var aid: IOPMAssertionID = 0
        let kr = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "MyNotch Caffeinate Keep-Awake" as CFString,
            &aid
        )
        if kr == kIOReturnSuccess {
            powerAssertionID = aid
            caffeinateActive = true
            caffeinateMode = mode
            caffeinateRemainingSeconds = mode.seconds
            lastCommandFeedback = "Кофеин включён (\(mode.title)): Mac не уснёт"

            if mode.seconds != nil {
                countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                    guard let self = self, let rem = self.caffeinateRemainingSeconds else { return }
                    if rem <= 1 {
                        self.setCaffeinate(.off)
                    } else {
                        self.caffeinateRemainingSeconds = rem - 1
                    }
                }
            }
        } else {
            lastCommandFeedback = "Не удалось создать IOKit-блокировку сна"
        }
    }

    private func releaseAssertion() {
        if powerAssertionID != 0 {
            IOPMAssertionRelease(powerAssertionID)
            powerAssertionID = 0
        }
    }

    @discardableResult
    public func emptyTrash(trashURL: URL? = nil) -> String {
        let fm = FileManager.default
        let target = trashURL ?? fm.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        guard let items = try? fm.contentsOfDirectory(at: target, includingPropertiesForKeys: [.fileSizeKey]) else {
            lastCommandFeedback = "Нет доступа к Корзине (выдайте доступ к диску при запросе macOS)"
            return lastCommandFeedback
        }
        if items.isEmpty {
            lastCommandFeedback = "Корзина уже пуста"
            return lastCommandFeedback
        }
        var freedBytes: Int64 = 0
        var removedCount = 0
        for item in items {
            let sz = Int64((try? item.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            if (try? fm.removeItem(at: item)) != nil {
                freedBytes += sz
                removedCount += 1
            }
        }
        let sizeStr = ByteCountFormatter.string(fromByteCount: freedBytes, countStyle: .file)
        lastCommandFeedback = "Корзина очищена: удалено \(removedCount) шт. (\(sizeStr))"
        return lastCommandFeedback
    }

    public func toggleDesktopIcons() {
        let nextHidden = !desktopIconsHidden
        desktopIconsHidden = nextHidden
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        p.arguments = ["write", "com.apple.finder", "CreateDesktop", "-bool", nextHidden ? "false" : "true"]
        try? p.run()
        p.waitUntilExit()

        let restart = Process()
        restart.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        restart.arguments = ["Finder"]
        try? restart.run()
        lastCommandFeedback = nextHidden ? "Иконки рабочего стола скрыты" : "Иконки рабочего стола возвращены"
    }

    public func toggleSystemAppearance() {
        var err: NSDictionary?
        _ = NSAppleScript(source: """
        tell application "System Events"
            tell appearance preferences to set dark mode to not dark mode
        end tell
        """)?.executeAndReturnError(&err)
        lastCommandFeedback = err == nil ? "Переключена системная тема macOS" : "Нужно разрешение автоматизации для System Events"
    }

    public func ejectExternalDisks() {
        let keys: [URLResourceKey] = [.volumeIsRemovableKey, .volumeIsEjectableKey, .volumeIsInternalKey, .volumeNameKey]
        guard let vols = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) else {
            return
        }
        var ejected: [String] = []
        for v in vols where v.path != "/" {
            guard let vals = try? v.resourceValues(forKeys: Set(keys)) else { continue }
            let removable = (vals.volumeIsRemovable == true) || (vals.volumeIsEjectable == true) || (vals.volumeIsInternal == false)
            guard removable else { continue }
            if (try? NSWorkspace.shared.unmountAndEjectDevice(at: v)) != nil {
                ejected.append(vals.volumeName ?? v.lastPathComponent)
            }
        }
        lastCommandFeedback = ejected.isEmpty ? "Внешних дисков для извлечения нет" : "Извлечено: \(ejected.joined(separator: ", "))"
    }

    @discardableResult
    public func copyLocalIP(pb: NSPasteboard = .general) -> String {
        let ip = Self.detectPrimaryLocalIPv4() ?? "127.0.0.1"
        pb.clearContents()
        pb.setString(ip, forType: .string)
        lastCommandFeedback = "Локальный IP скопирован в буфер: \(ip)"
        return ip
    }

    public static func detectPrimaryLocalIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        var fallback: String?
        while let cur = ptr {
            let addr = cur.pointee.ifa_addr
            if let addr = addr, addr.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: cur.pointee.ifa_name)
                if name != "lo0" {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let ip = String(cString: host)
                        if name == "en0" || name == "en1" { return ip }
                        if fallback == nil { fallback = ip }
                    }
                }
            }
            ptr = cur.pointee.ifa_next
        }
        return fallback
    }

    public func lockScreen() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        p.arguments = ["displaysleepnow"]
        try? p.run()
    }
}

// MARK: - 4. Process & Memory Manager (Kill Process / Mini Activity Monitor)

public struct RunningProcessItem: Identifiable, Equatable {
    public var id: Int32 { pid }
    public let pid: Int32
    public let cpuPercent: Double
    public let memoryMB: Int
    public let displayName: String
    public let iconPath: String?

    public init(pid: Int32, cpuPercent: Double, memoryMB: Int, displayName: String, iconPath: String? = nil) {
        self.pid = pid
        self.cpuPercent = cpuPercent
        self.memoryMB = memoryMB
        self.displayName = displayName
        self.iconPath = iconPath
    }
}

public final class ProcessMonitorService: ObservableObject {
    public static let shared = ProcessMonitorService()

    @Published public var processes: [RunningProcessItem] = []
    @Published public var filterQuery: String = ""
    @Published public var sortByCPU: Bool = false
    @Published public var statusText: String = ""

    private var iconCache: [String: NSImage] = [:]

    private static let protectedProcessNames: Set<String> = [
        "kernel_task", "launchd", "windowserver", "loginwindow",
        "finder", "dock", "systemuiserver", "controlcenter", "mynotch",
    ]

    public init() {}

    public var filteredProcesses: [RunningProcessItem] {
        let q = filterQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = q.isEmpty ? processes : processes.filter {
            $0.displayName.lowercased().contains(q) || String($0.pid).contains(q)
        }
        if sortByCPU {
            return Array(base.sorted {
                $0.cpuPercent == $1.cpuPercent ? ($0.memoryMB > $1.memoryMB) : ($0.cpuPercent > $1.cpuPercent)
            }.prefix(30))
        }
        return Array(base.sorted {
            $0.memoryMB == $1.memoryMB ? ($0.cpuPercent > $1.cpuPercent) : ($0.memoryMB > $1.memoryMB)
        }.prefix(30))
    }

    public func icon(for item: RunningProcessItem) -> NSImage? {
        guard let path = item.iconPath, !path.isEmpty else { return nil }
        if let cached = iconCache[path] { return cached }
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let img = NSWorkspace.shared.icon(forFile: path)
        img.size = NSSize(width: 28, height: 28)
        iconCache[path] = img
        return img
    }

    public func refresh() {
        let myPID = ProcessInfo.processInfo.processIdentifier
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/ps")
            p.arguments = ["-axo", "pid=,pcpu=,rss=,comm="]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = Pipe()
            var raw = ""
            do {
                try p.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                raw = String(data: data, encoding: .utf8) ?? ""
            } catch {
                raw = ""
            }
            let parsed = Self.parsePsOutput(raw, excludingPID: myPID)
            DispatchQueue.main.async {
                self.processes = parsed
            }
        }
    }

    public static func parsePsOutput(_ raw: String, excludingPID: Int32 = -1) -> [RunningProcessItem] {
        var result: [RunningProcessItem] = []
        for rawLine in raw.split(separator: "\n") {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let tokens = trimmed.split(maxSplits: 3, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            guard tokens.count == 4,
                  let pid = Int32(tokens[0]),
                  pid > 1,
                  pid != excludingPID else { continue }

            let cpu = Double(tokens[1].replacingOccurrences(of: ",", with: ".")) ?? 0.0
            let rssKB = Int(tokens[2]) ?? 0
            let memMB = max(1, rssKB / 1024)
            let commPath = String(tokens[3]).trimmingCharacters(in: .whitespaces)
            guard !commPath.isEmpty else { continue }

            // Игнорируем мелкие фоновые демоны (< 15 МБ и < 0.5% CPU), если это не полноценный .app
            let appBundle = LocalServersService.extractOutermostAppBundlePath(from: commPath)
            if appBundle == nil && memMB < 18 && cpu < 0.5 {
                continue
            }

            let baseName: String
            if let appPath = appBundle {
                baseName = LocalServersService.readAppDisplayName(at: appPath)
                    ?? URL(fileURLWithPath: appPath).deletingPathExtension().lastPathComponent
            } else {
                baseName = URL(fileURLWithPath: commPath).lastPathComponent
            }

            guard !baseName.isEmpty,
                  !protectedProcessNames.contains(baseName.lowercased()) else {
                continue
            }

            result.append(RunningProcessItem(
                pid: pid,
                cpuPercent: cpu,
                memoryMB: memMB,
                displayName: baseName,
                iconPath: appBundle ?? commPath
            ))
        }
        return result
    }

    public func terminate(_ item: RunningProcessItem, force: Bool = false) {
        let sig = force ? SIGKILL : SIGTERM
        if kill(item.pid, sig) == 0 {
            statusText = "\(force ? "Принудительно завершён" : "Завершён") \(item.displayName) (PID \(item.pid))"
            processes.removeAll { $0.pid == item.pid }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.refresh()
            }
        } else {
            statusText = "Нет прав на завершение \(item.displayName) (PID \(item.pid))"
        }
    }
}

// MARK: - 5. Unified Quick Command Bar & App Launcher (⌥Space inside Dynamic Island)

public enum LauncherActionKind: Equatable {
    case calculator(CalcEvaluationResult)
    case app(path: String)
    case folder(path: String)
    case snippet(SnippetItem)
    case windowLayout(WindowTileLayout)
    case systemCommand(id: String)
}

public struct LauncherResultItem: Identifiable, Equatable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let symbolName: String
    public let iconFilePath: String?
    public let badge: String
    public let kind: LauncherActionKind

    public init(
        id: String,
        title: String,
        subtitle: String,
        symbolName: String,
        iconFilePath: String? = nil,
        badge: String,
        kind: LauncherActionKind
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.symbolName = symbolName
        self.iconFilePath = iconFilePath
        self.badge = badge
        self.kind = kind
    }
}

public final class QuickLauncherService: ObservableObject {
    public static let shared = QuickLauncherService()

    @Published public var query: String = "" {
        didSet { recomputeResults() }
    }
    @Published public var results: [LauncherResultItem] = []
    @Published public var selectedIndex: Int = 0
    @Published public var lastFeedback: String = ""
    public var onOpenDonateSettings: (() -> Void)?

    private struct IndexedApp: Equatable {
        let name: String
        let lowerName: String
        let path: String
    }

    private var indexedApps: [IndexedApp] = []
    private var indexedFolders: [IndexedApp] = []
    private var iconCache: [String: NSImage] = [:]
    private var hasIndexed = false

    public init() {}

    public func prepareOnOpen() {
        SmartCalcEngine.shared.refreshLiveRatesIfNeeded()
        if !hasIndexed {
            reloadAppCatalog()
        } else {
            recomputeResults()
        }
    }

    public func reloadAppCatalog() {
        hasIndexed = true
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let appRoots = [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/System/Applications"),
            URL(fileURLWithPath: "/System/Applications/Utilities"),
            home.appendingPathComponent("Applications"),
        ]

        DispatchQueue.global(qos: .userInitiated).async {
            var seenPaths: Set<String> = []
            var apps: [IndexedApp] = []

            for root in appRoots {
                guard let list = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
                    continue
                }
                for item in list {
                    if item.pathExtension == "app" {
                        let p = item.path
                        guard !seenPaths.contains(p) else { continue }
                        seenPaths.insert(p)
                        let name = LocalServersService.readAppDisplayName(at: p) ?? item.deletingPathExtension().lastPathComponent
                        apps.append(IndexedApp(name: name, lowerName: name.lowercased(), path: p))
                    } else if let sub = try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                        for nested in sub where nested.pathExtension == "app" {
                            let p = nested.path
                            guard !seenPaths.contains(p) else { continue }
                            seenPaths.insert(p)
                            let name = LocalServersService.readAppDisplayName(at: p) ?? nested.deletingPathExtension().lastPathComponent
                            apps.append(IndexedApp(name: name, lowerName: name.lowercased(), path: p))
                        }
                    }
                }
            }
            apps.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

            var folders: [IndexedApp] = []
            let candidates: [(String, URL)] = [
                ("Загрузки (Downloads)", home.appendingPathComponent("Downloads")),
                ("Документы (Documents)", home.appendingPathComponent("Documents")),
                ("Рабочий стол (Desktop)", home.appendingPathComponent("Desktop")),
                ("Obsidian Vault (Main_Obsidian)", home.appendingPathComponent("Documents/Main_Obsidian")),
            ]
            for (label, url) in candidates where fm.fileExists(atPath: url.path) {
                folders.append(IndexedApp(name: label, lowerName: label.lowercased(), path: url.path))
            }

            DispatchQueue.main.async {
                self.indexedApps = apps
                self.indexedFolders = folders
                self.recomputeResults()
            }
        }
    }

    public func icon(for path: String?) -> NSImage? {
        guard let path = path, !path.isEmpty else { return nil }
        if let c = iconCache[path] { return c }
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let img = NSWorkspace.shared.icon(forFile: path)
        img.size = NSSize(width: 28, height: 28)
        iconCache[path] = img
        return img
    }

    /// Нечёткая оценка совпадения (префикс > начало слова > аббревиатура > подстрока).
    public static func fuzzyScore(query q: String, target: String) -> Int {
        guard !q.isEmpty else { return 1 }
        if target == q { return 120 }
        if target.hasPrefix(q) { return 100 }
        let words = target.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        if words.contains(where: { $0.hasPrefix(q) }) { return 85 }
        let initials = String(words.compactMap(\.first))
        if initials.hasPrefix(q) { return 75 }
        if target.contains(q) { return 55 }
        return 0
    }

    private static let systemCommandCatalog: [(id: String, title: String, keywords: String, symbol: String)] = [
        ("caffeinate", "Кофеин: не засыпать Маку (Вкл/Выкл)", "кофеин caffeinate сон sleep awake экран", "cup.and.saucer.fill"),
        ("empty_trash", "Очистить Корзину", "корзина trash мусор очистить empty", "trash.fill"),
        ("desktop_icons", "Скрыть / показать иконки рабочего стола", "рабочий стол иконки desktop icons hide", "menubar.dock.rectangle"),
        ("dark_mode", "Переключить Тёмную / Светлую тему macOS", "тема тёмная светлая dark light mode appearance", "circle.lefthalf.filled"),
        ("eject_disks", "Извлечь все внешние диски и флешки", "извлечь диски флешка eject unmount volumes", "eject.fill"),
        ("copy_ip", "Скопировать мой локальный IP-адрес", "ip адрес сеть wifi local network", "network"),
        ("lock_screen", "Заблокировать экран Mac", "блок экран lock screen sleep", "lock.fill"),
        ("open_telegram", "Открыть Telegram автора (@aidevsecopsbot)", "telegram тг телеграм канал бот олег synapse aidevsecopsbot", "paperplane.fill"),
        ("open_blog", "Открыть инженерный блог автора (labsnotes.xyz)", "сайт блог labsnotes labnotes статьи олег web", "book.closed.fill"),
        ("open_mynotch_site", "Открыть сайт MyNotch (mynotch.vercel.app)", "mynotch сайт обзор документация web", "globe"),
        ("open_donate", "Поддержать разработку (Крипта TON / USDT / BTC / SOL и Stars)", "донат donate поддержать крипта пожертвование ton usdt sol btc stars", "heart.fill"),
    ]

    public func recomputeResults() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let qLower = trimmed.lowercased()
        var out: [LauncherResultItem] = []

        // 1. Живой калькулятор и конвертер валют/крипты всегда первой строкой
        if let calc = SmartCalcEngine.shared.evaluate(trimmed) {
            out.append(LauncherResultItem(
                id: "calc-answer",
                title: "\(calc.expressionText)  \(calc.formattedAnswer)",
                subtitle: calc.subtitle,
                symbolName: "function",
                badge: "Копировать ↵",
                kind: .calculator(calc)
            ))
        }

        // 2. Если запрос пустой: показываем быстрые команды, окна и первые популярные приложения
        if qLower.isEmpty {
            out.append(LauncherResultItem(
                id: "cmd-caffeinate",
                title: SystemCommandsService.shared.caffeinateActive ? "Выключить Кофеин (сон разрешён)" : "Включить Кофеин (не засыпать Маку)",
                subtitle: "Системная команда IOKit",
                symbolName: "cup.and.saucer.fill",
                badge: "Команда",
                kind: .systemCommand(id: "caffeinate")
            ))
            for folder in indexedFolders.prefix(2) {
                out.append(LauncherResultItem(
                    id: "dir-\(folder.path)",
                    title: folder.name,
                    subtitle: folder.path,
                    symbolName: "folder.fill",
                    iconFilePath: folder.path,
                    badge: "Папка",
                    kind: .folder(path: folder.path)
                ))
            }
            for app in indexedApps.prefix(5) {
                out.append(LauncherResultItem(
                    id: "app-\(app.path)",
                    title: app.name,
                    subtitle: "Приложение macOS",
                    symbolName: "app.fill",
                    iconFilePath: app.path,
                    badge: "Открыть ↵",
                    kind: .app(path: app.path)
                ))
            }
            results = out
            selectedIndex = 0
            return
        }

        // 3. Сниппеты (особенно по префиксу ";")
        for snip in SnippetsVaultService.shared.search(qLower).prefix(3) {
            out.append(LauncherResultItem(
                id: "snip-\(snip.id.uuidString)",
                title: snip.keyword.isEmpty ? snip.title : "\(snip.title) (\(snip.keyword))",
                subtitle: snip.previewLine,
                symbolName: "text.quote",
                badge: "Сниппет ↵",
                kind: .snippet(snip)
            ))
        }

        // 4. Приложения macOS по нечёткому рейтингу
        let scoredApps = indexedApps
            .compactMap { app -> (Int, IndexedApp)? in
                let sc = Self.fuzzyScore(query: qLower, target: app.lowerName)
                return sc > 0 ? (sc, app) : nil
            }
            .sorted { $0.0 == $1.0 ? ($0.1.name.count < $1.1.name.count) : ($0.0 > $1.0) }

        for (_, app) in scoredApps.prefix(5) {
            out.append(LauncherResultItem(
                id: "app-\(app.path)",
                title: app.name,
                subtitle: app.path,
                symbolName: "app.fill",
                iconFilePath: app.path,
                badge: "Открыть ↵",
                kind: .app(path: app.path)
            ))
        }

        // 5. Системные команды
        for cmd in Self.systemCommandCatalog {
            if cmd.title.lowercased().contains(qLower) || cmd.keywords.contains(qLower) {
                out.append(LauncherResultItem(
                    id: "cmd-\(cmd.id)",
                    title: cmd.title,
                    subtitle: "Системная команда MyNotch",
                    symbolName: cmd.symbol,
                    badge: "Выполнить ↵",
                    kind: .systemCommand(id: cmd.id)
                ))
            }
        }

        // 6. Раскладка окон (замена Rectangle) прямо из строки поиска
        for lay in WindowTileLayout.allCases {
            if lay.title.lowercased().contains(qLower) || ("окно window 4k " + lay.rawValue).contains(qLower) {
                out.append(LauncherResultItem(
                    id: "win-\(lay.rawValue)",
                    title: "Окно: \(lay.title)",
                    subtitle: "Раскладка активного окна (\(lay.shortcutHint))",
                    symbolName: lay.symbolName,
                    badge: lay.shortcutHint,
                    kind: .windowLayout(lay)
                ))
            }
        }

        // 7. Папки пользователя
        for folder in indexedFolders where folder.lowerName.contains(qLower) {
            out.append(LauncherResultItem(
                id: "dir-\(folder.path)",
                title: folder.name,
                subtitle: folder.path,
                symbolName: "folder.fill",
                iconFilePath: folder.path,
                badge: "Папка ↵",
                kind: .folder(path: folder.path)
            ))
        }

        results = Array(out.prefix(8))
        selectedIndex = 0
    }

    public func moveSelection(delta: Int) {
        guard !results.isEmpty else { return }
        selectedIndex = (selectedIndex + delta + results.count) % results.count
    }

    /// Выполняет выбранный элемент и возвращает `true`, если панель лаунчера можно закрыть после действия.
    @discardableResult
    public func execute(_ item: LauncherResultItem) -> Bool {
        switch item.kind {
        case .calculator(let calc):
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(calc.rawClipboardValue, forType: .string)
            lastFeedback = "Скопировано в буфер: \(calc.rawClipboardValue)"
            query = ""
            return true

        case .app(let path):
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
            lastFeedback = "Запущено: \(item.title)"
            query = ""
            return true

        case .folder(let path):
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
            lastFeedback = "Открыта папка: \(item.title)"
            query = ""
            return true

        case .snippet(let snip):
            SnippetsVaultService.shared.copyToPasteboard(snip)
            lastFeedback = "Сниппет «\(snip.title)» скопирован в буфер (⌘V)"
            query = ""
            return true

        case .windowLayout(let lay):
            _ = WindowManagerService.shared.apply(layout: lay)
            lastFeedback = WindowManagerService.shared.statusMessage
            query = ""
            return true

        case .systemCommand(let cmdID):
            let sys = SystemCommandsService.shared
            switch cmdID {
            case "caffeinate":
                sys.toggleCaffeinateQuick()
                lastFeedback = sys.lastCommandFeedback
            case "empty_trash":
                _ = sys.emptyTrash()
                lastFeedback = sys.lastCommandFeedback
            case "desktop_icons":
                sys.toggleDesktopIcons()
                lastFeedback = sys.lastCommandFeedback
            case "dark_mode":
                sys.toggleSystemAppearance()
                lastFeedback = sys.lastCommandFeedback
            case "eject_disks":
                sys.ejectExternalDisks()
                lastFeedback = sys.lastCommandFeedback
            case "copy_ip":
                _ = sys.copyLocalIP()
                lastFeedback = sys.lastCommandFeedback
            case "lock_screen":
                sys.lockScreen()
                lastFeedback = sys.lastCommandFeedback
            case "open_telegram":
                NSWorkspace.shared.open(AuthorLinks.telegramFunnel)
                lastFeedback = "Открыт Telegram (@aidevsecopsbot)"
            case "open_blog":
                NSWorkspace.shared.open(AuthorLinks.blogSite)
                lastFeedback = "Открыт блог labsnotes.xyz"
            case "open_mynotch_site":
                NSWorkspace.shared.open(AuthorLinks.mynotchSite)
                lastFeedback = "Открыт сайт mynotch.vercel.app"
            case "open_donate":
                if let cb = onOpenDonateSettings {
                    cb()
                } else {
                    NSWorkspace.shared.open(AuthorLinks.telegramDonate)
                }
                lastFeedback = "Открыто окно поддержки проекта"
            default:
                break
            }
            query = ""
            return ["lock_screen", "open_telegram", "open_blog", "open_mynotch_site", "open_donate"].contains(cmdID)
        }
    }

    @discardableResult
    public func executeSelected() -> Bool {
        guard results.indices.contains(selectedIndex) else { return false }
        return execute(results[selectedIndex])
    }
}
