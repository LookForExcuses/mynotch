import Foundation
import Darwin

public struct TelemetryEventPayload: Codable, Equatable {
    public let event: String
    public let source: String
    public let install_id: String
    public let version: String
    public let chip: String
    public let os: String

    public init(event: String, source: String, install_id: String, version: String, chip: String, os: String) {
        self.event = event
        self.source = source
        self.install_id = install_id
        self.version = version
        self.chip = chip
        self.os = os
    }
}

/// Лёгкая анонимная статистика установок и активных версий MyNotch (без личных данных, имён и путей).
public final class TelemetryService {
    public static let shared = TelemetryService()

    public static let endpointURL = URL(string: "https://mynotch.vercel.app/api/telemetry")!

    private let defaults: UserDefaults
    private let installIDKey = "telemetryInstallID"
    private let lastVersionKey = "telemetryLastVersion"
    private let lastDayKey = "telemetryLastDay"

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Возвращает стабильный случайный идентификатор установки (генерируется один раз локально).
    public var installID: String {
        if let existing = defaults.string(forKey: installIDKey), existing.count >= 16 {
            return existing
        }
        let generated = UUID().uuidString.lowercased()
        defaults.set(generated, forKey: installIDKey)
        return generated
    }

    public static func detectHardwareChip() -> String {
        var size: Int = 0
        if sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0) == 0, size > 1 {
            var buf = [CChar](repeating: 0, count: size)
            if sysctlbyname("machdep.cpu.brand_string", &buf, &size, nil, 0) == 0 {
                let brand = String(cString: buf).trimmingCharacters(in: .whitespacesAndNewlines)
                if !brand.isEmpty { return brand }
            }
        }
        #if arch(arm64)
        return "Apple Silicon"
        #else
        return "Intel Mac"
        #endif
    }

    public static func detectMacOSVersion() -> String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    public static func utcDayString(for date: Date) -> String {
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(secondsFromGMT: 0)
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: date)
    }

    /// Формирует событие `app_install` (один раз на новую версию) или `app_launch` (не чаще раза в сутки UTC).
    public func preparePingIfNeeded(
        now: Date = Date(),
        currentVersion: String = AppVersion.current,
        chip: String = TelemetryService.detectHardwareChip(),
        osVersion: String = TelemetryService.detectMacOSVersion()
    ) -> TelemetryEventPayload? {
        let day = Self.utcDayString(for: now)
        let prevVersion = defaults.string(forKey: lastVersionKey)
        let prevDay = defaults.string(forKey: lastDayKey)

        let eventType: String
        if prevVersion != currentVersion {
            eventType = "app_install"
            defaults.set(currentVersion, forKey: lastVersionKey)
            defaults.set(day, forKey: lastDayKey)
        } else if prevDay != day {
            eventType = "app_launch"
            defaults.set(day, forKey: lastDayKey)
        } else {
            return nil
        }

        return TelemetryEventPayload(
            event: eventType,
            source: "macos_app",
            install_id: installID,
            version: currentVersion,
            chip: chip,
            os: osVersion
        )
    }

    public func pingLaunchIfNeeded(endpoint: URL = TelemetryService.endpointURL) {
        guard let payload = preparePingIfNeeded(),
              let body = try? JSONEncoder().encode(payload) else {
            return
        }
        var req = URLRequest(url: endpoint)
        req.httpMethod = "POST"
        req.timeoutInterval = 6
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("MyNotch/\(payload.version)", forHTTPHeaderField: "User-Agent")
        req.httpBody = body
        URLSession.shared.dataTask(with: req) { _, _, _ in }.resume()
    }
}
