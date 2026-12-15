import Foundation
import SwiftUI

public enum AppVersion {
    public static let current = "0.5.0"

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
    /// Проверяет, попадает ли час `hour` (0...23) в тихий интервал `[from, to)`.
    /// Поддерживает переход через полночь (например, 22 -> 8) и дневной интервал (9 -> 18).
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

public enum IslandTheme: String, CaseIterable, Identifiable {
    case classic = "classic"
    case graphite = "graphite"
    case midnight = "midnight"
    case emerald = "emerald"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .classic: return "Чёрный (вырез)"
        case .graphite: return "Графит"
        case .midnight: return "Полночь"
        case .emerald: return "Изумруд"
        }
    }

    public var fillColor: Color {
        switch self {
        case .classic: return .black
        case .graphite: return Color(red: 0.09, green: 0.09, blue: 0.11)
        case .midnight: return Color(red: 0.05, green: 0.07, blue: 0.14)
        case .emerald: return Color(red: 0.04, green: 0.11, blue: 0.09)
        }
    }

    public var borderColor: Color {
        switch self {
        case .classic: return .clear
        case .graphite: return Color.white.opacity(0.14)
        case .midnight: return Color.blue.opacity(0.28)
        case .emerald: return Color.green.opacity(0.28)
        }
    }
}

/// Рассчитывает адаптивные размеры элементов раскрытого острова, исключая наложения на вырез и ручку растягивания.
public struct IslandLayoutMetrics: Equatable {
    public let width: CGFloat
    public let height: CGFloat
    public let notchW: CGFloat
    public let notchH: CGFloat
    public let topRadius: CGFloat

    public init(width: CGFloat, height: CGFloat, notchW: CGFloat, notchH: CGFloat, topRadius: CGFloat = 8) {
        self.width = width
        self.height = height
        self.notchW = notchW
        self.notchH = notchH
        self.topRadius = topRadius
    }

    /// Внутренняя ширина между вертикальными стенками острова (без верхних скруглений у рамки).
    public var innerWidth: CGFloat { max(0, width - 2 * topRadius) }

    /// Доступная ширина слева и справа от физического выреза камеры в верхней полосе.
    public var sideSlotWidth: CGFloat { max(0, (innerWidth - notchW) / 2) }

    /// Помещается ли строка ближайшей подписки слева от выреза без захода под физическую чёлку.
    public var showSubInHeader: Bool { sideSlotWidth >= 130 }

    public var isCompactHeight: Bool { height < 200 }
    public var isUltraCompactHeight: Bool { height < 176 }
    public var isCompactWidth: Bool { width < 430 }

    public var rowSpacing: CGFloat { isUltraCompactHeight ? 3 : (isCompactHeight ? 5 : 8) }
    public var artworkSize: CGFloat { isUltraCompactHeight ? 34 : (isCompactHeight ? 40 : 50) }
    public var chipFontSize: CGFloat { isCompactHeight ? 10 : 11 }
    public var chipVerticalPad: CGFloat { isCompactHeight ? 2.5 : 4.0 }
    public var eqMaxHeight: CGFloat { isCompactHeight ? 15 : 20 }
    public var bottomPadding: CGFloat { isCompactHeight ? 8 : 11 }
    public var bottomTrailingForHandle: CGFloat { 34 }
    public var showPlayerBadge: Bool { !isCompactWidth }
    public var useShortClock: Bool { width < 415 }

    /// Оценка суммарной высоты всех 4 активных рядов для проверки отсутствия вертикальных наложений.
    public var estimatedContentHeight: CGFloat {
        let chipRowH = chipFontSize + 2 * chipVerticalPad + 4
        let bottomRowH = max(eqMaxHeight, 16) + bottomPadding
        return notchH + rowSpacing + artworkSize + rowSpacing + chipRowH + rowSpacing + bottomRowH
    }
}
