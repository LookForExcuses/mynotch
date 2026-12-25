import Foundation
import SwiftUI

public enum AppVersion {
    public static let current = "1.2.0"

    /// Сравнивает семантические версии вида "v0.3.0" / "0.2.1". Возвращает true, если `remote` новее `local`.
    public static func isNewer(remote: String, than local: String) -> Bool {
        let r = parse(remote)
        let l = parse(local)
        for i in 0..<max(r.count, l.count) {
            let rv = i < r.count ? r[i] : 0
            let lv = i < l.count ? l[i] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }

    public static func parse(_ s: String) -> [Int] {
        let clean = s.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^[vV]", with: "", options: .regularExpression)
            .split(separator: "-").first.map(String.init) ?? ""
        return clean.split(separator: ".").map { Int($0) ?? 0 }
    }
}

public let dayFmt: DateFormatter = {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    return f
}()

// MARK: - Equalizer & Battery Display Styles

public enum BatteryDisplayStyle: String, CaseIterable, Identifiable, Codable {
    case rings = "rings"
    case percentOnly = "percent"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .rings: return "Зелёные кольца (как в виджете Mac)"
        case .percentOnly: return "Компактно (просто 100%)"
        }
    }
}

public struct BatteryRingItem: Identifiable, Equatable {
    public let id: String
    public let title: String
    public let symbolName: String
    public let percent: Int
    public let charging: Bool

    public init(id: String, title: String, symbolName: String, percent: Int, charging: Bool) {
        self.id = id
        self.title = title
        self.symbolName = symbolName
        self.percent = max(0, min(100, percent))
        self.charging = charging
    }
}

public enum EqualizerStyle: String, CaseIterable, Identifiable, Codable {
    case bars = "bars"
    case circle = "circle"
    case wave = "wave"
    case dots = "dots"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .bars: return "Полоски (iPhone)"
        case .circle: return "Кружочек (Пульс)"
        case .wave: return "Звуковая волна"
        case .dots: return "Точки-спектр"
        }
    }

    public var iconName: String {
        switch self {
        case .bars: return "waveform"
        case .circle: return "record.circle"
        case .wave: return "water.waves"
        case .dots: return "circle.grid.2x2.fill"
        }
    }
}

// MARK: - Island Pets (Dog, Cat, Food, Props & Ball)

public enum PetSelection: String, CaseIterable, Identifiable, Codable {
    case off = "off"
    case dog = "dog"
    case cat = "cat"
    case parrot = "parrot"
    case fox = "fox"
    case robodog = "robodog"
    case both = "both"
    case all = "all"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .off: return "Выключены"
        case .dog: return "Собака (Корги)"
        case .cat: return "Кошка"
        case .parrot: return "Попугай"
        case .fox: return "Лисичка"
        case .robodog: return "Робо-пёс"
        case .both: return "Собака и кошка"
        case .all: return "Вся компания (5)"
        }
    }

    public var activeSpecies: [PetSpecies] {
        switch self {
        case .off: return []
        case .dog: return [.dog]
        case .cat: return [.cat]
        case .parrot: return [.parrot]
        case .fox: return [.fox]
        case .robodog: return [.robodog]
        case .both: return [.dog, .cat]
        case .all: return [.dog, .cat, .parrot, .fox, .robodog]
        }
    }

    public var hasDog: Bool { activeSpecies.contains(.dog) }
    public var hasCat: Bool { activeSpecies.contains(.cat) }
    public var hasParrot: Bool { activeSpecies.contains(.parrot) }
    public var hasDoghouse: Bool { hasDog || activeSpecies.contains(.fox) || activeSpecies.contains(.robodog) }
    public var isEnabled: Bool { !activeSpecies.isEmpty }
}

public enum PetSpecies: String, CaseIterable, Codable, Equatable, Identifiable {
    case dog = "dog"
    case cat = "cat"
    case parrot = "parrot"
    case fox = "fox"
    case robodog = "robodog"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .dog: return "Корги"
        case .cat: return "Кот"
        case .parrot: return "Попугай"
        case .fox: return "Лиса"
        case .robodog: return "Робо-пёс"
        }
    }

    public var symbolName: String {
        switch self {
        case .dog: return "pawprint.fill"
        case .cat: return "cat.fill"
        case .parrot: return "bird.fill"
        case .fox: return "flame.fill"
        case .robodog: return "cpu.fill"
        }
    }
}

public enum NightLanternMode: String, CaseIterable, Identifiable, Codable {
    case autoQuiet = "auto"
    case alwaysOn = "on"
    case off = "off"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .autoQuiet: return "Авто (ночью в тихие часы)"
        case .alwaysOn: return "Всегда включён"
        case .off: return "Выключен"
        }
    }
}

public enum PetFoodKind: String, CaseIterable, Identifiable, Codable {
    case kibble = "kibble"
    case meat = "meat"
    case fish = "fish"
    case milk = "milk"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .kibble: return "Сухой корм"
        case .meat: return "Мясо с косточкой"
        case .fish: return "Рыбка (лосось)"
        case .milk: return "Молочко / сливки"
        }
    }

    public var fillColor: Color {
        switch self {
        case .kibble: return Color(red: 0.62, green: 0.39, blue: 0.19)
        case .meat: return Color(red: 0.85, green: 0.28, blue: 0.25)
        case .fish: return Color(red: 0.96, green: 0.52, blue: 0.42)
        case .milk: return Color(red: 0.95, green: 0.96, blue: 0.98)
        }
    }
}

public enum PetActivityPace: String, CaseIterable, Identifiable, Codable {
    case calm = "calm"
    case normal = "normal"
    case playful = "playful"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .calm: return "Спокойные"
        case .normal: return "Обычные"
        case .playful: return "Игривые"
        }
    }

    public var speedMultiplier: CGFloat {
        switch self {
        case .calm: return 0.72
        case .normal: return 1.0
        case .playful: return 1.32
        }
    }
}

// MARK: - Bluetooth Connected Devices

public enum BluetoothDeviceKind: String, Codable, Equatable {
    case airpods
    case headphones
    case watch
    case mouse
    case keyboard
    case trackpad
    case gamepad
    case speaker
    case phone
    case other

    public var symbolName: String {
        switch self {
        case .airpods: return "airpodspro"
        case .headphones: return "headphones"
        case .watch: return "applewatch"
        case .mouse: return "computermouse.fill"
        case .keyboard: return "keyboard.fill"
        case .trackpad: return "rectangle.and.hand.point.up.left.fill"
        case .gamepad: return "gamecontroller.fill"
        case .speaker: return "hifispeaker.fill"
        case .phone: return "iphone"
        case .other: return "dot.radiowaves.left.and.right"
        }
    }

    public static func detect(name: String, minorType: String) -> BluetoothDeviceKind {
        let n = name.lowercased()
        let m = minorType.lowercased()
        if n.contains("airpods") { return .airpods }
        if n.contains("watch") || m.contains("watch") { return .watch }
        if m.contains("headphones") || m.contains("headset") || n.contains("beats") || n.contains("wh-") || n.contains("wf-") || n.contains("bose") || n.contains("buds") || n.contains("headphone") {
            return .headphones
        }
        if m.contains("trackpad") || n.contains("trackpad") { return .trackpad }
        if m.contains("mouse") || n.contains("mouse") || n.contains("mx master") || n.contains("mx anywhere") || n.contains("deathadder") || n.contains("superlight") {
            return .mouse
        }
        if m.contains("keyboard") || n.contains("keyboard") || n.contains("_kb") || n.contains("keychron") || n.contains("nuphy") || n.contains("node 75") || n.contains("hhkb") {
            return .keyboard
        }
        if m.contains("gamepad") || m.contains("joystick") || n.contains("dualsense") || n.contains("dualshock") || n.contains("xbox") || n.contains("controller") || n.contains("joy-con") {
            return .gamepad
        }
        if m.contains("speaker") || m.contains("loudspeaker") || m.contains("hi-fi") || m.contains("audio") || n.contains("speaker") || n.contains("homepod") || n.contains("jbl") || n.contains("divoom") || n.contains("marshall") {
            return .speaker
        }
        if m.contains("phone") || n.contains("iphone") || n.contains("galaxy") || n.contains("pixel") {
            return .phone
        }
        return .other
    }
}

public struct BluetoothDeviceItem: Equatable, Identifiable {
    public let id: String
    public var name: String
    public var kind: BluetoothDeviceKind
    public var connected: Bool
    public var battery: Int?
    public var leftBattery: Int?
    public var rightBattery: Int?
    public var caseBattery: Int?
    public var charging: Bool
    public var source: String

    public init(
        id: String,
        name: String,
        kind: BluetoothDeviceKind,
        connected: Bool,
        battery: Int? = nil,
        leftBattery: Int? = nil,
        rightBattery: Int? = nil,
        caseBattery: Int? = nil,
        charging: Bool = false,
        source: String = "Bluetooth"
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.connected = connected
        self.battery = battery
        self.leftBattery = leftBattery
        self.rightBattery = rightBattery
        self.caseBattery = caseBattery
        self.charging = charging
        self.source = source
    }

    public var shortName: String {
        let cleaned = name
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\\s*\\([^)]*\\)\\s*", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.count <= 16 { return cleaned }
        return String(cleaned.prefix(15)).trimmingCharacters(in: .whitespaces) + "…"
    }

    public var chipLabel: String {
        if let b = battery {
            let bolt = charging ? "⚡︎" : ""
            if kind == .airpods || kind == .watch {
                return "\(bolt)\(b)%"
            }
            return "\(shortName) \(bolt)\(b)%"
        }
        return shortName
    }

    /// Компактная подпись для тихой статусной строки: объединяет заряд AirPods и их кейса в один элемент без дублирования пилюль.
    public var telemetryLabel: String {
        if kind == .airpods, let b = battery, let c = caseBattery {
            let bolt = charging ? "⚡︎" : ""
            return "\(bolt)\(b)% · Кейс \(c)%"
        }
        return chipLabel
    }

    public var detailText: String {
        var parts: [String] = []
        if let l = leftBattery { parts.append("L: \(l)%") }
        if let r = rightBattery { parts.append("R: \(r)%") }
        if let c = caseBattery { parts.append("Кейс: \(c)%") }
        if parts.isEmpty, let b = battery {
            parts.append("\(charging ? "заряжается, " : "")\(b)%")
        }
        if parts.isEmpty {
            parts.append("процент заряда не передаётся устройством")
        }
        let state = connected ? "подключено" : "рядом"
        return "\(name) (\(state), \(source)): " + parts.joined(separator: " · ")
    }

    public var isLowBattery: Bool {
        if let b = battery { return b <= 20 }
        return false
    }
}

// MARK: - API Usage & Quota Accounts

public enum QuotaProviderKind: String, CaseIterable, Identifiable, Codable {
    case openrouter = "openrouter"
    case openai = "openai"
    case anthropic = "anthropic"
    case deepseek = "deepseek"
    case antigravityLocal = "antigravity_local"
    case claudeCodeLocal = "claude_code_local"
    case codexLocal = "codex_local"
    case agentManual = "agent_manual"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .openrouter: return "OpenRouter API"
        case .openai: return "OpenAI API (Admin Key)"
        case .anthropic: return "Anthropic API (Admin Key)"
        case .deepseek: return "DeepSeek API (Баланс)"
        case .antigravityLocal: return "Antigravity (локально, без ключа)"
        case .claudeCodeLocal: return "Claude Code (локально, без ключа)"
        case .codexLocal: return "Codex CLI (локально, без ключа)"
        case .agentManual: return "Агент / Своя квота"
        }
    }

    public var shortTitle: String {
        switch self {
        case .openrouter: return "OpenRouter"
        case .openai: return "OpenAI"
        case .anthropic: return "Anthropic"
        case .deepseek: return "DeepSeek"
        case .antigravityLocal: return "Antigravity"
        case .claudeCodeLocal: return "Claude Code"
        case .codexLocal: return "Codex"
        case .agentManual: return "Квота"
        }
    }

    public var requiresAPIKey: Bool {
        switch self {
        case .openrouter, .openai, .anthropic, .deepseek: return true
        case .antigravityLocal, .claudeCodeLocal, .codexLocal, .agentManual: return false
        }
    }

    public var keyPlaceholder: String {
        switch self {
        case .openrouter: return "sk-or-v1-..."
        case .openai: return "sk-admin-..."
        case .anthropic: return "sk-ant-admin01-..."
        case .deepseek: return "sk-..."
        default: return "Ключ не требуется"
        }
    }

    public var defaultUnit: String {
        switch self {
        case .openrouter, .openai, .anthropic, .deepseek: return "$"
        case .antigravityLocal, .claudeCodeLocal, .codexLocal: return "ток."
        case .agentManual: return "запр."
        }
    }

    public var setupHint: String {
        switch self {
        case .openrouter:
            return "Ключ с openrouter.ai/settings/keys показывает расход и лимит в $."
        case .openai:
            return "Для чтения расходов организации нужен Admin Key с platform.openai.com/settings/organization/admin-keys."
        case .anthropic:
            return "Для отчёта о расходах нужен Admin Key с console.anthropic.com/settings/admin-keys."
        case .deepseek:
            return "Ключ с platform.deepseek.com/api_keys показывает текущий остаток баланса."
        case .antigravityLocal:
            return "Ключ не нужен: считывает токены из локальных сессий ~/.gemini/antigravity/brain за 30 дней."
        case .claudeCodeLocal:
            return "Ключ не нужен: считывает токены из локальных сессий ~/.claude/projects за 30 дней."
        case .codexLocal:
            return "Ключ не нужен: считывает токены из локальных логов ~/.codex/sessions за 30 дней."
        case .agentManual:
            return "Для веб-тарифов (ChatGPT Plus, Claude Pro, Cursor): задайте лимит и меняйте счётчик вручную или через mynotch-sub."
        }
    }
}

public struct AISubscriptionPreset: Identifiable, Equatable {
    public var id: String { name }
    public let name: String
    public let price: Double
    public let currency: String
    public let cycle: String
    public let note: String

    public static let allPresets: [AISubscriptionPreset] = [
        AISubscriptionPreset(name: "ChatGPT Plus", price: 20, currency: "USD", cycle: "month", note: "OpenAI"),
        AISubscriptionPreset(name: "Claude Pro", price: 20, currency: "USD", cycle: "month", note: "Anthropic"),
        AISubscriptionPreset(name: "Cursor Pro", price: 20, currency: "USD", cycle: "month", note: "Cursor IDE"),
        AISubscriptionPreset(name: "Gemini AI Pro", price: 20, currency: "USD", cycle: "month", note: "Google One AI"),
        AISubscriptionPreset(name: "Perplexity Pro", price: 20, currency: "USD", cycle: "month", note: "Perplexity"),
    ]
}

public struct QuotaAccount: Codable, Identifiable, Equatable {
    public var id: String
    public var provider: QuotaProviderKind
    public var title: String
    public var used: Double
    public var limit: Double        // 0 = без верхнего лимита (только показ факта / баланса)
    public var unit: String         // "$", "ток.", "запр.", "¥"
    public var isBalanceMode: Bool  // true для DeepSeek, где `used` хранит остаток баланса
    public var keyHint: String
    public var updatedAt: String
    public var status: String
    public var source: String

    public init(
        id: String = UUID().uuidString,
        provider: QuotaProviderKind,
        title: String,
        used: Double = 0,
        limit: Double = 0,
        unit: String? = nil,
        isBalanceMode: Bool = false,
        keyHint: String = "",
        updatedAt: String = "",
        status: String = "Подключено",
        source: String = "вручную"
    ) {
        self.id = id
        self.provider = provider
        self.title = title
        self.used = used
        self.limit = limit
        self.unit = unit ?? provider.defaultUnit
        self.isBalanceMode = isBalanceMode
        self.keyHint = keyHint
        self.updatedAt = updatedAt
        self.status = status
        self.source = source
    }

    public var usageRatio: Double? {
        guard !isBalanceMode, limit > 0 else { return nil }
        return min(1.0, max(0.0, used / limit))
    }

    public var isNearLimit: Bool {
        if isBalanceMode { return used < 2.0 }
        if let r = usageRatio { return r >= 0.85 }
        return false
    }

    public static func formatCompactNumber(_ value: Double, unit: String) -> String {
        if unit == "$" || unit == "€" || unit == "¥" {
            if value >= 100 { return String(format: "%@%.0f", unit, value) }
            return String(format: "%@%.2f", unit, value)
        }
        if unit == "₽" {
            return String(format: "%.0f₽", value)
        }
        if value >= 1_000_000 {
            return String(format: "%.1fM", value / 1_000_000.0)
        }
        if value >= 1_000 {
            return String(format: "%.0fk", value / 1_000.0)
        }
        return String(format: "%.0f", value)
    }

    public var chipText: String {
        if isBalanceMode {
            return "\(title) · ост. \(Self.formatCompactNumber(used, unit: unit))"
        }
        let uText = Self.formatCompactNumber(used, unit: unit)
        if limit > 0 {
            let lText = Self.formatCompactNumber(limit, unit: unit)
            let pct = Int(round((used / limit) * 100))
            return "\(title) \(uText)/\(lText) (\(pct)%)"
        }
        let suffix = (unit == "$" || unit == "€" || unit == "¥" || unit == "₽") ? "" : " \(unit)"
        return "\(title) · \(uText)\(suffix)"
    }
}

// MARK: - Subscriptions & Budget

public struct Sub: Codable, Identifiable, Equatable {
    public var id = UUID()
    public var name: String
    public var price: Double
    public var currency: String
    public var next: Date
    public var cycle: String   // week / month / year
    public var note: String = ""
    public var source: String = "вручную"

    enum CodingKeys: String, CodingKey { case name, price, currency, next, cycle, note, source }

    public init(name: String, price: Double, currency: String, next: Date, cycle: String, note: String = "", source: String = "вручную") {
        self.name = name
        self.price = price
        self.currency = currency.uppercased()
        self.next = next
        self.cycle = cycle
        self.note = note
        self.source = source
    }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        price = try c.decode(Double.self, forKey: .price)
        currency = (try c.decodeIfPresent(String.self, forKey: .currency) ?? "USD").uppercased()
        cycle = try c.decodeIfPresent(String.self, forKey: .cycle) ?? "month"
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? "вручную"
        let ds = try c.decode(String.self, forKey: .next)
        guard let dt = dayFmt.date(from: ds) else {
            throw DecodingError.dataCorruptedError(forKey: .next, in: c, debugDescription: "expected YYYY-MM-DD")
        }
        next = dt
    }

    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(price, forKey: .price)
        try c.encode(currency, forKey: .currency)
        try c.encode(dayFmt.string(from: next), forKey: .next)
        try c.encode(cycle, forKey: .cycle)
        try c.encode(note, forKey: .note)
        try c.encode(source, forKey: .source)
    }

    public func nextCharge(from referenceDate: Date = Date(), calendar: Calendar = .current) -> Date {
        let parts = dayFmt.string(from: next).split(separator: "-").compactMap { Int($0) }
        var d: Date
        if parts.count == 3, let anchored = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) {
            d = calendar.startOfDay(for: anchored)
        } else {
            d = calendar.startOfDay(for: next)
        }
        let today = calendar.startOfDay(for: referenceDate)
        let comp: Calendar.Component = cycle == "week" ? .weekOfYear : cycle == "year" ? .year : .month
        var guardCount = 0
        while d < today && guardCount < 500 {
            d = calendar.date(byAdding: comp, value: 1, to: d) ?? d.addingTimeInterval(86400 * 30)
            guardCount += 1
        }
        return d
    }

    public var perMonth: Double {
        switch cycle {
        case "week": return price * 52.0 / 12.0
        case "year": return price / 12.0
        default: return price
        }
    }

    public static func symbol(for currency: String) -> String {
        ["RUB": "₽", "USD": "$", "EUR": "€", "GBP": "£"][currency.uppercased()] ?? currency.uppercased()
    }

    public var symbol: String { Sub.symbol(for: currency) }
}

public enum BudgetCalculator {
    /// Приблизительные курсы к RUB для сводного бюджета при мультивалютных подписках.
    public static let defaultRubRates: [String: Double] = [
        "RUB": 1.0,
        "USD": 96.0,
        "EUR": 104.0,
        "GBP": 122.0,
    ]

    public static func convert(_ amount: Double, from: String, to: String, rubRates: [String: Double] = defaultRubRates) -> Double {
        let f = from.uppercased()
        let t = to.uppercased()
        if f == t { return amount }
        guard let fromRub = rubRates[f], let toRub = rubRates[t], toRub > 0 else { return 0 }
        return amount * fromRub / toRub
    }

    public static func monthlySpent(subs: [Sub], targetCurrency: String, convertCurrencies: Bool) -> Double {
        let target = targetCurrency.uppercased()
        return subs.reduce(0.0) { acc, sub in
            if sub.currency.uppercased() == target {
                return acc + sub.perMonth
            } else if convertCurrencies {
                return acc + convert(sub.perMonth, from: sub.currency, to: target)
            } else {
                return acc
            }
        }
    }
}

public enum QuietHours {
    public static func isQuiet(hour: Int, enabled: Bool, from: Int, to: Int) -> Bool {
        guard enabled else { return false }
        if from == to { return false }
        if from > to {
            return hour >= from || hour < to
        } else {
            return hour >= from && hour < to
        }
    }
}

public enum IslandTheme: String, CaseIterable, Identifiable, Codable {
    case classic = "classic"
    case liquidGlass = "glass"
    case graphite = "graphite"
    case midnight = "midnight"
    case emerald = "emerald"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .classic: return "Чёрный (вырез)"
        case .liquidGlass: return "Жидкое стекло"
        case .graphite: return "Графит"
        case .midnight: return "Полночь"
        case .emerald: return "Изумруд"
        }
    }

    public var shortTitle: String {
        switch self {
        case .classic: return "Чёрный"
        case .liquidGlass: return "Стекло"
        case .graphite: return "Графит"
        case .midnight: return "Полночь"
        case .emerald: return "Изумруд"
        }
    }

    public var isTranslucentGlass: Bool {
        self == .liquidGlass
    }

    /// Верхняя кромка у физического выреза камеры: плавно стыкуется с чёрной рамкой экрана MacBook.
    public var topFillColor: Color {
        switch self {
        case .classic, .liquidGlass: return .black
        case .graphite: return Color(red: 0.051, green: 0.059, blue: 0.078) // #0D0F14
        case .midnight: return Color(red: 0.031, green: 0.063, blue: 0.125) // #081020
        case .emerald: return Color(red: 0.027, green: 0.086, blue: 0.067)  // #071611
        }
    }

    /// Основной тон раскрытой поверхности острова (проверен через contrast-check.py со всеми текстовыми токенами >= 5.84:1).
    public var fillColor: Color {
        switch self {
        case .classic: return .black                                                    // #000000
        case .liquidGlass: return Color(red: 0.039, green: 0.051, blue: 0.078).opacity(0.84) // #0A0D14 scrim over NSVisualEffectView
        case .graphite: return Color(red: 0.118, green: 0.133, blue: 0.176)             // #1E222D
        case .midnight: return Color(red: 0.071, green: 0.137, blue: 0.267)             // #122344
        case .emerald: return Color(red: 0.059, green: 0.180, blue: 0.141)              // #0F2E24
        }
    }

    /// Мягкий нижний отлив боковых крыльев в свёрнутом виде при воспроизведении музыки или HUD.
    public var wingBottomColor: Color {
        switch self {
        case .classic: return .black
        case .liquidGlass: return Color(red: 0.067, green: 0.082, blue: 0.118)
        case .graphite: return Color(red: 0.094, green: 0.106, blue: 0.141)
        case .midnight: return Color(red: 0.055, green: 0.110, blue: 0.216)
        case .emerald: return Color(red: 0.047, green: 0.145, blue: 0.114)
        }
    }

    /// Подложка двухрядного дока быстрых инструментов.
    public var dockFillColor: Color {
        switch self {
        case .classic: return Color(red: 0.067, green: 0.071, blue: 0.086)              // #111216
        case .liquidGlass: return Color(red: 0.063, green: 0.075, blue: 0.106).opacity(0.88)
        case .graphite: return Color(red: 0.137, green: 0.157, blue: 0.208)             // #232835
        case .midnight: return Color(red: 0.086, green: 0.161, blue: 0.306)             // #16294E
        case .emerald: return Color(red: 0.075, green: 0.212, blue: 0.169)              // #13362B
        }
    }

    /// Поверхность интерактивной ячейки инструмента / карточки сервера в покое.
    public var cellFillColor: Color {
        switch self {
        case .classic: return Color(red: 0.094, green: 0.102, blue: 0.125)              // #181A20
        case .liquidGlass: return Color(red: 0.086, green: 0.102, blue: 0.137).opacity(0.90) // #23252C worst-case on white (>= 5.87:1)
        case .graphite: return Color(red: 0.157, green: 0.176, blue: 0.231)             // #282D3B
        case .midnight: return Color(red: 0.102, green: 0.184, blue: 0.349)             // #1A2F59
        case .emerald: return Color(red: 0.090, green: 0.235, blue: 0.188)              // #173C30
        }
    }

    /// Поверхность интерактивной ячейки при наведении курсора.
    public var cellHoverFillColor: Color {
        switch self {
        case .classic: return Color(red: 0.153, green: 0.165, blue: 0.200)
        case .liquidGlass: return Color(red: 0.149, green: 0.173, blue: 0.227).opacity(0.92)
        case .graphite: return Color(red: 0.216, green: 0.243, blue: 0.314)
        case .midnight: return Color(red: 0.145, green: 0.251, blue: 0.455)
        case .emerald: return Color(red: 0.125, green: 0.310, blue: 0.251)
        }
    }

    /// Подложка раскрытой встроенной панели (Поиск, Окна, Буфер, Зеркало, Система, Процессы).
    public var drawerFillColor: Color {
        switch self {
        case .classic: return Color(red: 0.082, green: 0.086, blue: 0.106)
        case .liquidGlass: return Color(red: 0.075, green: 0.090, blue: 0.125).opacity(0.92)
        case .graphite: return Color(red: 0.145, green: 0.165, blue: 0.220)
        case .midnight: return Color(red: 0.094, green: 0.173, blue: 0.329)
        case .emerald: return Color(red: 0.082, green: 0.224, blue: 0.176)
        }
    }

    /// Тактильная грань ячеек внутри темы (WCAG 1.4.11 >= 4.41:1..6.09:1 на фоне соответствующей темы).
    public var rimColor: Color {
        switch self {
        case .classic: return Color(red: 0.431, green: 0.451, blue: 0.490)     // #6E737D (4.41:1)
        case .liquidGlass: return Color(red: 0.557, green: 0.588, blue: 0.659) // #8E96A8 (6.09:1)
        case .graphite: return Color(red: 0.514, green: 0.541, blue: 0.600)    // #838A99 (4.58:1)
        case .midnight: return Color(red: 0.455, green: 0.596, blue: 0.839)    // #7498D6 (5.34:1)
        case .emerald: return Color(red: 0.404, green: 0.702, blue: 0.588)     // #67B396 (5.89:1)
        }
    }

    /// Внешний контур капсулы острова.
    public var borderColor: Color {
        switch self {
        case .classic: return Color.white.opacity(0.18)
        case .liquidGlass: return Color.white.opacity(0.32)
        case .graphite: return Color(red: 0.74, green: 0.78, blue: 0.86).opacity(0.42)
        case .midnight: return Color(red: 0.42, green: 0.68, blue: 1.00).opacity(0.52)
        case .emerald: return Color(red: 0.30, green: 0.88, blue: 0.66).opacity(0.48)
        }
    }

    public var hexBody: String {
        switch self {
        case .classic: return "#000000"
        case .liquidGlass: return "#161B26"
        case .graphite: return "#1E222D"
        case .midnight: return "#122344"
        case .emerald: return "#0F2E24"
        }
    }
}

/// Калиброванные акцентные цвета острова: проходят WCAG AA (>= 4.67:1) на всех 4 тёмных темах и AAA (>= 8.05:1) с чёрным текстом,
/// а также имеют адаптивный высококонтрастный вариант (>= 4.95:1) для светлой темы окна Настроек macOS.
public enum IslandAccent: String, CaseIterable, Identifiable, Codable {
    case green = "green"
    case blue = "blue"
    case orange = "orange"
    case pink = "pink"
    case purple = "purple"
    case red = "red"
    case white = "white"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .green: return "Зелёный"
        case .blue: return "Синий"
        case .orange: return "Оранжевый"
        case .pink: return "Розовый"
        case .purple: return "Фиолетовый"
        case .red: return "Красный"
        case .white: return "Белый"
        }
    }

    public var hexOnDark: String {
        switch self {
        case .green: return "#3AE36B"
        case .blue: return "#66B5FF"
        case .orange: return "#FFA63E"
        case .pink: return "#FF78BA"
        case .purple: return "#C88EFF"
        case .red: return "#FF7575"
        case .white: return "#F4F4F6"
        }
    }

    public var rgbOnDark: (Double, Double, Double) {
        switch self {
        case .green: return (0.227, 0.890, 0.420)  // #3AE36B (>= 7.17:1)
        case .blue: return (0.400, 0.710, 1.000)   // #66B5FF (>= 5.57:1)
        case .orange: return (1.000, 0.651, 0.243) // #FFA63E (>= 6.25:1)
        case .pink: return (1.000, 0.471, 0.729)   // #FF78BA (>= 5.01:1)
        case .purple: return (0.784, 0.557, 1.000) // #C88EFF (>= 5.08:1)
        case .red: return (1.000, 0.459, 0.459)    // #FF7575 (>= 4.67:1)
        case .white: return (0.957, 0.957, 0.965)  // #F4F4F6 (>= 11.08:1)
        }
    }

    public var rgbOnLightSettings: (Double, Double, Double) {
        switch self {
        case .green: return (0.067, 0.439, 0.200)  // #117033 (>= 5.02:1 on #E6E7EC)
        case .blue: return (0.043, 0.388, 0.808)   // #0B63CE (>= 4.86:1 on #E6E7EC)
        case .orange: return (0.620, 0.290, 0.000) // #9E4A00 (>= 4.95:1 on #E6E7EC)
        case .pink: return (0.741, 0.118, 0.400)   // #BD1E66 (>= 5.14:1 on #E6E7EC)
        case .purple: return (0.478, 0.180, 0.902) // #7A2EE6 (>= 5.36:1 on #E6E7EC)
        case .red: return (0.776, 0.157, 0.157)    // #C62828 (>= 4.98:1 on #E6E7EC)
        case .white: return (0.114, 0.122, 0.141)  // #1D1F24 (>= 13.1:1 on #E6E7EC)
        }
    }

    /// Яркий цвет акцента для тёмной поверхности самого динамического острова.
    public var color: Color {
        let (r, g, b) = rgbOnDark
        return Color(red: r, green: g, blue: b)
    }

    /// Адаптивный цвет акцента для окна Настроек macOS (читаем и в светлой, и в тёмной системной теме, включая режим «Белый»).
    public var settingsColor: Color {
        let dark = rgbOnDark
        let light = rgbOnLightSettings
        return Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight]) == .darkAqua
                || appearance.bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight]) == .vibrantDark
            if isDark {
                return NSColor(srgbRed: dark.0, green: dark.1, blue: dark.2, alpha: 1.0)
            } else {
                return NSColor(srgbRed: light.0, green: light.1, blue: light.2, alpha: 1.0)
            }
        })
    }
}

/// Рассчитывает адаптивные размеры элементов раскрытого острова, исключая наложения на вырез и ручку растягивания.
public struct IslandLayoutMetrics: Equatable {
    public let width: CGFloat
    public let height: CGFloat
    public let notchW: CGFloat
    public let notchH: CGFloat
    public let topRadius: CGFloat
    public let scale: CGFloat

    public init(width: CGFloat, height: CGFloat, notchW: CGFloat, notchH: CGFloat, topRadius: CGFloat = 8, scale: CGFloat = 1.0) {
        self.width = width
        self.height = height
        self.notchW = notchW
        self.notchH = notchH
        self.topRadius = topRadius
        self.scale = max(0.85, min(1.75, scale))
    }

    /// Логическая ширина с учётом масштаба интерфейса (чтобы адаптация подписей работала одинаково на любом масштабе).
    public var logicalWidth: CGFloat { width / scale }
    public var logicalHeight: CGFloat { height / scale }

    public var innerWidth: CGFloat { max(0, width - 2 * topRadius) }
    public var sideSlotWidth: CGFloat { max(0, (innerWidth - notchW) / 2) }
    public var showSubInHeader: Bool { sideSlotWidth >= 130 * scale }

    public var isCompactHeight: Bool { logicalHeight < 200 }
    public var isUltraCompactHeight: Bool { logicalHeight < 176 }
    public var isCompactWidth: Bool { logicalWidth < 430 }

    public var rowSpacing: CGFloat { (isUltraCompactHeight ? 3 : (isCompactHeight ? 5 : 8)) * scale }
    public var artworkSize: CGFloat { (isUltraCompactHeight ? 34 : (isCompactHeight ? 40 : 50)) * scale }
    public var chipFontSize: CGFloat { (isCompactHeight ? 10 : 11) * scale }
    public var chipVerticalPad: CGFloat { (isCompactHeight ? 2.5 : 4.2) * scale }
    public var eqMaxHeight: CGFloat { (isCompactHeight ? 15 : 22) * scale }
    public var bottomPadding: CGFloat { (isCompactHeight ? 8 : 11) * scale }
    public var bottomTrailingForHandle: CGFloat { 34 * scale }
    public var showPlayerBadge: Bool { !isCompactWidth }
    public var useShortClock: Bool { logicalWidth < 415 }

    public var estimatedContentHeight: CGFloat {
        let chipRowH = chipFontSize + 2 * chipVerticalPad + 4 * scale
        let bottomRowH = max(eqMaxHeight, 16 * scale) + bottomPadding
        return notchH + rowSpacing + artworkSize + rowSpacing + chipRowH + rowSpacing + bottomRowH
    }
}

// MARK: - Anti-Slop Native Island Design System & 2-Row Workspace Planner (v0.9.3)

/// Выверенная по WCAG AA/AAA палитра нативного острова (проверена через contrast-check.py во всех 4 темах).
public enum IslandPalette {
    /// Основной текст (#F4F4F6: 19.12:1 на чёрном, 14.79:1 на приподнятой ячейке).
    public static let inkPrimary = Color(red: 0.957, green: 0.957, blue: 0.965)
    /// Спокойные подписи кнопок в покое (#E6E8EC: 14.48:1 на поверхности дока).
    public static let inkSecondary = Color(red: 0.902, green: 0.910, blue: 0.925)
    /// Монохромные иконки инструментов в покое (#C4C7CE: 10.49:1, заменяют 13 неоновых акцентов).
    public static let iconNeutral = Color(red: 0.769, green: 0.780, blue: 0.808)
    /// Тихая телеметрия и пассивные датчики (#B0B6C2: >= 5.84:1 во всех 4 насыщенных темах острова).
    public static let inkMuted = Color(red: 0.690, green: 0.714, blue: 0.761)
    /// Тактильная грань интерактивных элементов (#6E737D: 3.83:1 >= 3:1 WCAG 1.4.11).
    public static let rimNeutral = Color(red: 0.431, green: 0.451, blue: 0.490)
    /// Семантический янтарный сигнал предупреждения (#FFB340: 10.01:1, всегда в паре со значком/текстом).
    public static let warningAmber = Color(red: 1.000, green: 0.702, blue: 0.251)
    /// Реальный индикатор физического питания / активного Кофеина (#30D64A).
    public static let appleGreen = Color(red: 0.190, green: 0.840, blue: 0.290)
}

public struct IslandToolDescriptor: Identifiable, Equatable {
    public let id: String
    public let shortTitle: String
    public let symbolName: String
    public let badgeText: String
    public let isSelected: Bool
    public let hasWarning: Bool
    public let hasLivePositiveState: Bool
    public let helpText: String

    public init(
        id: String,
        shortTitle: String,
        symbolName: String,
        badgeText: String = "",
        isSelected: Bool = false,
        hasWarning: Bool = false,
        hasLivePositiveState: Bool = false,
        helpText: String = ""
    ) {
        self.id = id
        self.shortTitle = shortTitle
        self.symbolName = symbolName
        self.badgeText = badgeText
        self.isSelected = isSelected
        self.hasWarning = hasWarning
        self.hasLivePositiveState = hasLivePositiveState
        self.helpText = helpText
    }
}

public enum IslandWorkspacePlanner {
    /// Раскладывает включённые быстрые инструменты в сбалансированную сетку под ширину острова (5+5 на >=485pt, <=4 на 415..484pt, <=3 на узкой ширине <415pt).
    public static func twoRowToolGrid(from tools: [IslandToolDescriptor], logicalWidth: CGFloat = 500) -> [[IslandToolDescriptor]] {
        guard !tools.isEmpty else { return [] }
        let maxCols: Int
        if logicalWidth < 415 {
            maxCols = 3
        } else if logicalWidth < 485 {
            maxCols = 4
        } else {
            maxCols = max(3, (tools.count + 1) / 2)
        }
        let rowCount = max(1, Int(ceil(Double(tools.count) / Double(maxCols))))
        if rowCount == 1 {
            return [tools]
        }
        var rows: [[IslandToolDescriptor]] = []
        var idx = 0
        var remainingRows = rowCount
        while idx < tools.count {
            let remainingItems = tools.count - idx
            let take = Int(ceil(Double(remainingItems) / Double(remainingRows)))
            rows.append(Array(tools[idx..<(idx + take)]))
            idx += take
            remainingRows -= 1
        }
        return rows
    }

    /// Группирует локальные серверы по 2 колонки на обычной/широкой панели (>= 445 pt) и по 1 колонке на узкой.
    public static func serverRows<T>(from items: [T], logicalWidth: CGFloat) -> [[T]] {
        guard !items.isEmpty else { return [] }
        let cols = (logicalWidth >= 445 && items.count >= 2) ? 2 : 1
        if cols == 1 {
            return items.map { [$0] }
        }
        var rows: [[T]] = []
        var idx = 0
        while idx < items.count {
            let end = min(idx + cols, items.count)
            rows.append(Array(items[idx..<end]))
            idx = end
        }
        return rows
    }
}

// MARK: - Spatial Workspaces, Mode Bar, Studio Papers & Music Stage (v1.0.0)

public enum IslandWorkspace: String, CaseIterable, Identifiable, Codable {
    case home = "home"
    case shelf = "shelf"
    case studio = "studio"
    case dev = "dev"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .home: return "Пульт"
        case .shelf: return "Буфер"
        case .studio: return "Студия"
        case .dev: return "Агенты"
        }
    }

    public var symbolName: String {
        switch self {
        case .home: return "slider.horizontal.3"
        case .shelf: return "rectangle.stack.fill"
        case .studio: return "text.viewfinder"
        case .dev: return "terminal.fill"
        }
    }

    public var helpText: String {
        switch self {
        case .home: return "Пульт: музыка с живой лирикой, ползунки звука и яркости, Bluetooth и быстрые утилиты"
        case .shelf: return "Буфер и Полка: карточки текста, скриншотов, цветов и файлов с прямым перетаскиванием в окна"
        case .studio: return "Студия под камерой: Телесуфлёр с автопаузой по голосу и Печатная машинка с лучом света"
        case .dev: return "Разработка и Рынок: 3-строчная лента ИИ-агентов, котировки, порты localhost и процессы"
        }
    }
}

public enum ModeBarStyle: String, CaseIterable, Identifiable, Codable {
    case floating = "floating"
    case integrated = "integrated"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .floating: return "Парящая капсула под островом"
        case .integrated: return "Внутри нижней кромки острова"
        }
    }

    public var shortTitle: String {
        switch self {
        case .floating: return "Парящая капсула"
        case .integrated: return "Внутри острова"
        }
    }
}

public enum StudioSubmode: String, CaseIterable, Identifiable, Codable {
    case teleprompter = "teleprompter"
    case typewriter = "typewriter"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .teleprompter: return "Телесуфлёр"
        case .typewriter: return "Машинка"
        }
    }

    public var symbolName: String {
        switch self {
        case .teleprompter: return "text.viewfinder"
        case .typewriter: return "keyboard"
        }
    }
}

/// Калиброванные поверхности режима «Печатная машинка» (контраст текста >= 14.63:1, приглушённых меток >= 6.31:1 по contrast-check.py).
public enum TypewriterPaper: String, CaseIterable, Identifiable, Codable {
    case noir = "noir"
    case graphite = "graphite"
    case cream = "cream"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .noir: return "Нуар"
        case .graphite: return "Графит"
        case .cream: return "Бумага"
        }
    }

    public var backgroundColor: Color {
        switch self {
        case .noir: return Color(red: 0.055, green: 0.063, blue: 0.078)     // #0E1014
        case .graphite: return Color(red: 0.102, green: 0.118, blue: 0.157) // #1A1E28
        case .cream: return Color(red: 0.949, green: 0.918, blue: 0.851)    // #F2EAD9
        }
    }

    public var inkColor: Color {
        switch self {
        case .noir: return Color(red: 0.925, green: 0.933, blue: 0.949)     // #ECEEF2 (16.39:1)
        case .graphite: return Color(red: 0.941, green: 0.949, blue: 0.969) // #F0F2F7 (14.88:1)
        case .cream: return Color(red: 0.110, green: 0.098, blue: 0.082)    // #1C1915 (14.63:1)
        }
    }

    public var mutedColor: Color {
        switch self {
        case .noir: return Color(red: 0.608, green: 0.635, blue: 0.690)     // #9BA2B0 (7.42:1)
        case .graphite: return Color(red: 0.647, green: 0.678, blue: 0.741) // #A5ADBD (7.39:1)
        case .cream: return Color(red: 0.361, green: 0.325, blue: 0.275)    // #5C5346 (6.31:1)
        }
    }

    public var rimColor: Color {
        switch self {
        case .noir: return Color(red: 0.431, green: 0.455, blue: 0.502)
        case .graphite: return Color(red: 0.494, green: 0.525, blue: 0.592)
        case .cream: return Color(red: 0.490, green: 0.447, blue: 0.388)    // #7D7263 (3.94:1 >= 3.0:1)
        }
    }

    public var spotlightColor: Color {
        switch self {
        case .noir: return Color(red: 1.0, green: 0.86, blue: 0.58)
        case .graphite: return Color(red: 0.68, green: 0.84, blue: 1.0)
        case .cream: return Color(red: 0.90, green: 0.62, blue: 0.18)
        }
    }

    public var isLightPaper: Bool { self == .cream }
}

public enum TypewriterLimitPreset: String, CaseIterable, Identifiable, Codable {
    case telegram915 = "tg915"
    case x280 = "x280"
    case free2000 = "free2000"

    public var id: String { rawValue }

    public var maxCharacters: Int {
        switch self {
        case .telegram915: return 915
        case .x280: return 280
        case .free2000: return 2000
        }
    }

    public var title: String {
        switch self {
        case .telegram915: return "ТГ с фото (915)"
        case .x280: return "X / Пост (280)"
        case .free2000: return "Заметка (2000)"
        }
    }
}

public enum MusicStageStyle: String, CaseIterable, Identifiable, Codable {
    case pulse = "pulse"
    case poster = "poster"
    case wave = "wave"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pulse: return "Импульс"
        case .poster: return "Постер"
        case .wave: return "Спектр"
        }
    }

    public var symbolName: String {
        switch self {
        case .pulse: return "sparkles.tv"
        case .poster: return "quote.bubble.fill"
        case .wave: return "waveform"
        }
    }
}

public enum ClipboardFilterKind: String, CaseIterable, Identifiable, Codable {
    case all = "all"
    case pinned = "pinned"
    case text = "text"
    case images = "images"
    case colors = "colors"
    case links = "links"
    case shelf = "shelf"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "Все"
        case .pinned: return "Закреп"
        case .text: return "Текст"
        case .images: return "Фото"
        case .colors: return "Цвета"
        case .links: return "Ссылки"
        case .shelf: return "Полка"
        }
    }
}

// MARK: - Canopy-Inspired Refinements: Haptic Strength, Word-by-Word Lyrics & Bottom Screen Corners

public enum HapticStrength: String, CaseIterable, Identifiable, Codable {
    case off = "off"
    case light = "light"
    case hard = "hard"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .off: return "Выкл"
        case .light: return "Лёгкий"
        case .hard: return "Сильный"
        }
    }
}

public struct LyricWordToken: Equatable, Identifiable {
    public let id: Int
    public let word: String
    public let lit: Bool
    public let progress: Double

    public init(id: Int, word: String, lit: Bool, progress: Double) {
        self.id = id
        self.word = word
        self.lit = lit
        self.progress = progress
    }
}

public enum LyricsWordTiming {
    /// Распределяет время текущей строки `.lrc` по словам пропорционально их длине, чтобы подсвечивать вокал слово за словом.
    public static func wordTokens(
        for line: String,
        lineStart: Double,
        nextLineStart: Double?,
        positionSeconds: Double
    ) -> [LyricWordToken] {
        let words = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty else { return [] }
        let span = max(0.9, min(9.0, (nextLineStart ?? (lineStart + 3.4)) - lineStart))
        let elapsed = max(0, positionSeconds + 0.18 - lineStart)
        let lineProgress = min(1.0, max(0.0, elapsed / span))

        let weights = words.map { Double(max(2, $0.count)) }
        let totalWeight = max(1.0, weights.reduce(0, +))

        var cursor = 0.0
        var out: [LyricWordToken] = []
        for (idx, word) in words.enumerated() {
            let share = weights[idx] / totalWeight
            let startFrac = cursor
            let endFrac = cursor + share
            cursor = endFrac
            let wordProg: Double
            if lineProgress <= startFrac {
                wordProg = 0.0
            } else if lineProgress >= endFrac {
                wordProg = 1.0
            } else {
                wordProg = (lineProgress - startFrac) / max(0.0001, share)
            }
            out.append(LyricWordToken(
                id: idx,
                word: word,
                lit: lineProgress >= startFrac,
                progress: wordProg
            ))
        }
        return out
    }
}

public enum RoundBottomCornersMath {
    public enum Corner {
        case bottomLeft
        case bottomRight
    }

    public static func frames(for screenFrame: CGRect, radius: CGFloat) -> (left: CGRect, right: CGRect, clampedRadius: CGFloat) {
        let clamped = max(6, min(28, radius))
        let box = ceil(clamped)
        let left = CGRect(x: screenFrame.minX, y: screenFrame.minY, width: box, height: box)
        let right = CGRect(x: screenFrame.maxX - box, y: screenFrame.minY, width: box, height: box)
        return (left, right, clamped)
    }
}
