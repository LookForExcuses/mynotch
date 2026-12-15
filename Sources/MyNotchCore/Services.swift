import Foundation
import AppKit
import EventKit
import UserNotifications
import Carbon.HIToolbox

// MARK: - Notifications

public enum Notifier {
    public static func setup() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    public static func send(_ title: String, _ body: String) {
        if Bundle.main.bundleIdentifier != nil {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
        } else {
            let escT = title.replacingOccurrences(of: "\"", with: "'")
            let escB = body.replacingOccurrences(of: "\"", with: "'")
            var err: NSDictionary?
            _ = NSAppleScript(source: "display notification \"\(escB)\" with title \"\(escT)\"")?.executeAndReturnError(&err)
        }
    }
}

// MARK: - Global HotKey (Carbon HIToolbox, no Accessibility required)

public enum HotKeyPreset: String, CaseIterable, Identifiable {
    case optCmdN = "opt_cmd_n"
    case ctrlOptN = "ctrl_opt_n"
    case shiftCmdN = "shift_cmd_n"
    case optSpace = "opt_space"
    case disabled = "disabled"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .optCmdN: return "⌥⌘N"
        case .ctrlOptN: return "⌃⌥N"
        case .shiftCmdN: return "⇧⌘N"
        case .optSpace: return "⌥Space"
        case .disabled: return "Выключена"
        }
    }

    public var keyCodeAndModifiers: (UInt32, UInt32)? {
        switch self {
        case .optCmdN: return (UInt32(kVK_ANSI_N), UInt32(cmdKey | optionKey))
        case .ctrlOptN: return (UInt32(kVK_ANSI_N), UInt32(controlKey | optionKey))
        case .shiftCmdN: return (UInt32(kVK_ANSI_N), UInt32(cmdKey | shiftKey))
        case .optSpace: return (UInt32(kVK_Space), UInt32(optionKey))
        case .disabled: return nil
        }
    }
}

public final class HotKeyService {
    public static let shared = HotKeyService()
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var action: (() -> Void)?

    public func register(preset: HotKeyPreset, action: @escaping () -> Void) {
        unregister()
        self.action = action
        guard let (keyCode, modifiers) = preset.keyCodeAndModifiers else { return }

        if handlerRef == nil {
            var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let callback: EventHandlerUPP = { _, _, _ in
                DispatchQueue.main.async { HotKeyService.shared.action?() }
                return noErr
            }
            InstallEventHandler(GetApplicationEventTarget(), callback, 1, &eventType, nil, &handlerRef)
        }

        let hotKeyID = EventHotKeyID(signature: OSType(0x4D4E5448), id: 1) // 'MNTH'
        RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    public func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }
}

// MARK: - Bluetooth Devices (AirPods + Apple Watch)

public struct DeviceBatteries: Equatable {
    public var airPodsName: String?
    public var airPodsLevel: Int?
    public var airPodsLeft: Int?
    public var airPodsRight: Int?
    public var airPodsCase: Int?
    public var airPodsConnected: Bool = false

    public var watchName: String?
    public var watchLevel: Int?
    public var watchCharging: Bool = false
    public var watchSource: String = ""

    public init() {}

    public var airPodsDetail: String {
        var parts: [String] = []
        if let l = airPodsLeft { parts.append("L: \(l)%") }
        if let r = airPodsRight { parts.append("R: \(r)%") }
        if let c = airPodsCase { parts.append("Кейс: \(c)%") }
        if parts.isEmpty, let m = airPodsLevel { parts.append("\(m)%") }
        let prefix = airPodsName ?? "AirPods"
        let status = airPodsConnected ? "подключены" : "рядом"
        return "\(prefix) (\(status)) — " + parts.joined(separator: " · ")
    }
}

public final class DevicesService: ObservableObject {
    public static let shared = DevicesService()
    @Published public var info = DeviceBatteries()
    private var timer: Timer?

    public static var localWatchFile: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".mynotch/devices.json")
    }
    public static var iCloudWatchFile: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/MyNotch/watch.json")
    }

    public func start() {
        stop()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in self?.refresh() }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        info = DeviceBatteries()
    }

    public func refresh() {
        DispatchQueue.global(qos: .utility).async {
            let btData = Self.runSystemProfilerBluetooth()
            var parsed = Self.parseBluetoothJSON(btData)
            if parsed.watchLevel == nil {
                Self.applyWatchFallback(into: &parsed, urls: [Self.localWatchFile, Self.iCloudWatchFile])
            }
            DispatchQueue.main.async {
                self.info = parsed
            }
        }
    }

    private static func runSystemProfilerBluetooth() -> Data {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        p.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do {
            try p.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return data
        } catch {
            return Data()
        }
    }

    public static func parsePercent(_ any: Any?) -> Int? {
        if let n = any as? Int { return max(0, min(100, n)) }
        if let s = any as? String {
            let digits = s.replacingOccurrences(of: "[^0-9]", with: "", options: .regularExpression)
            if let v = Int(digits) { return max(0, min(100, v)) }
        }
        return nil
    }

    public static func parseBluetoothJSON(_ data: Data) -> DeviceBatteries {
        var res = DeviceBatteries()
        guard !data.isEmpty,
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let arr = root["SPBluetoothDataType"] as? [[String: Any]] else {
            return res
        }

        struct Candidate {
            let name: String
            let props: [String: Any]
            let connected: Bool
        }
        var candidates: [Candidate] = []
        for entry in arr {
            if let connList = entry["device_connected"] as? [[String: Any]] {
                for item in connList {
                    for (k, v) in item {
                        if let d = v as? [String: Any] { candidates.append(Candidate(name: k, props: d, connected: true)) }
                    }
                }
            }
            if let disList = entry["device_not_connected"] as? [[String: Any]] {
                for item in disList {
                    for (k, v) in item {
                        if let d = v as? [String: Any] { candidates.append(Candidate(name: k, props: d, connected: false)) }
                    }
                }
            }
        }

        for c in candidates {
            let normName = c.name.replacingOccurrences(of: "\u{00A0}", with: " ")
            let lower = normName.lowercased()
            let minor = (c.props["device_minorType"] as? String ?? "").lowercased()

            let main = parsePercent(c.props["device_batteryLevelMain"] ?? c.props["device_batteryLevel"])
            let left = parsePercent(c.props["device_batteryLevelLeft"])
            let right = parsePercent(c.props["device_batteryLevelRight"])
            let caseLv = parsePercent(c.props["device_batteryLevelCase"])
            let hasAudioBattery = main != nil || left != nil || right != nil
            let hasLiveBeacon = c.connected || c.props["device_rssi"] != nil

            let isHeadphones = lower.contains("airpods") || lower.contains("beats") || minor.contains("headphones") || minor.contains("headset")
            if isHeadphones && hasAudioBattery && hasLiveBeacon {
                // Предпочитаем активно подключённые наушники перед просто лежащими рядом в кейсе
                if res.airPodsLevel == nil || (c.connected && !res.airPodsConnected) {
                    let lr = [left, right].compactMap { $0 }
                    let computed = main ?? (lr.isEmpty ? nil : lr.min())
                    if let computed = computed {
                        res.airPodsName = normName
                        res.airPodsLevel = computed
                        res.airPodsLeft = left
                        res.airPodsRight = right
                        res.airPodsCase = caseLv
                        res.airPodsConnected = c.connected
                    }
                }
            }

            let isWatch = lower.contains("watch") || minor.contains("watch")
            if isWatch {
                if res.watchName == nil { res.watchName = normName }
                if let w = main ?? left ?? right {
                    res.watchName = normName
                    res.watchLevel = w
                    res.watchSource = "Bluetooth"
                }
            }
        }
        return res
    }

    public static func applyWatchFallback(into res: inout DeviceBatteries, urls: [URL], maxAgeSeconds: TimeInterval = 86400) {
        let fm = FileManager.default
        var freshest: (Date, [String: Any], String)?
        for url in urls {
            guard fm.fileExists(atPath: url.path),
                  let data = try? Data(contentsOf: url),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            let mtime = (try? fm.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? Date()
            if Date().timeIntervalSince(mtime) > maxAgeSeconds { continue }
            let src = url.path.contains("Mobile Documents") ? "iCloud" : "CLI/Shortcut"
            if freshest == nil || mtime > freshest!.0 {
                freshest = (mtime, obj, src)
            }
        }
        guard let (_, obj, src) = freshest else { return }
        let watchDict = (obj["watch"] as? [String: Any]) ?? obj
        if let lv = parsePercent(watchDict["level"] ?? watchDict["battery"]) {
            res.watchLevel = lv
            res.watchCharging = (watchDict["charging"] as? Bool) ?? false
            if let customName = watchDict["name"] as? String, !customName.isEmpty {
                res.watchName = customName
            } else if res.watchName == nil {
                res.watchName = "Apple Watch"
            }
            res.watchSource = src
        }
    }
}

// MARK: - Calendar (EventKit)

public struct UpcomingMeeting: Equatable {
    public let title: String
    public let startDate: Date
    public let endDate: Date

    public init(title: String, startDate: Date, endDate: Date) {
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
    }

    public func badgeText(now: Date = Date()) -> String {
        let mins = Int(round(startDate.timeIntervalSince(now) / 60.0))
        let when: String
        if mins <= 0 {
            when = "сейчас"
        } else if mins < 60 {
            when = "через \(mins) мин"
        } else {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            when = "в \(f.string(from: startDate))"
        }
        return "\(title) · \(when)"
    }
}

public final class CalendarService: ObservableObject {
    public static let shared = CalendarService()
    @Published public var nextMeeting: UpcomingMeeting?
    @Published public var authorized: Bool = false
    private let store = EKEventStore()
    private var timer: Timer?

    public func enable() {
        requestAccess { [weak self] granted in
            DispatchQueue.main.async {
                self?.authorized = granted
                if granted {
                    self?.refresh()
                    self?.timer?.invalidate()
                    self?.timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
                }
            }
        }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        nextMeeting = nil
    }

    private func requestAccess(_ completion: @escaping (Bool) -> Void) {
        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents { granted, _ in completion(granted) }
        } else {
            store.requestAccess(to: .event) { granted, _ in completion(granted) }
        }
    }

    public func refresh() {
        let now = Date()
        let end = now.addingTimeInterval(24 * 3600)
        let pred = store.predicateForEvents(withStart: now.addingTimeInterval(-900), end: end, calendars: nil)
        let events = store.events(matching: pred)
            .filter { !$0.isAllDay && $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
        let picked = events.first.map { UpcomingMeeting(title: $0.title ?? "Встреча", startDate: $0.startDate, endDate: $0.endDate) }
        DispatchQueue.main.async { self.nextMeeting = picked }
    }
}

// MARK: - Pomodoro & Downloads

public final class PomodoroService: ObservableObject {
    public static let shared = PomodoroService()
    @Published public var running = false
    @Published public var isBreak = false
    @Published public var workMinutes: Int = UserDefaults.standard.object(forKey: "pomoWork") as? Int ?? 25 {
        didSet { UserDefaults.standard.set(workMinutes, forKey: "pomoWork"); if !running && !isBreak { remaining = workMinutes * 60 } }
    }
    @Published public var breakMinutes: Int = UserDefaults.standard.object(forKey: "pomoBreak") as? Int ?? 5 {
        didSet { UserDefaults.standard.set(breakMinutes, forKey: "pomoBreak"); if !running && isBreak { remaining = breakMinutes * 60 } }
    }
    @Published public var remaining: Int = 25 * 60
    private var timer: Timer?

    public init() {
        remaining = workMinutes * 60
    }

    public var totalSeconds: Int { max(1, (isBreak ? breakMinutes : workMinutes) * 60) }
    public var progress: Double { 1.0 - Double(remaining) / Double(totalSeconds) }

    public var formatted: String {
        let m = remaining / 60
        let s = remaining % 60
        return String(format: "%02d:%02d", m, s)
    }

    public func toggle() {
        running ? pause() : start()
    }

    public func start() {
        guard !running else { return }
        if remaining <= 0 { remaining = totalSeconds }
        running = true
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.step() }
    }

    public func pause() {
        running = false
        timer?.invalidate()
        timer = nil
    }

    public func reset() {
        pause()
        isBreak = false
        remaining = workMinutes * 60
    }

    public func step() {
        guard running else { return }
        if remaining > 1 {
            remaining -= 1
        } else {
            isBreak.toggle()
            remaining = (isBreak ? breakMinutes : workMinutes) * 60
            Notifier.send(
                isBreak ? "Помодоро завершён!" : "Перерыв окончен!",
                isBreak ? "Время отдохнуть \(breakMinutes) мин." : "Начинаем фокус-сессию \(workMinutes) мин."
            )
        }
    }
}

public struct DownloadStatus: Equatable {
    public let name: String
    public let fraction: Double? // 0...1 если известен общий размер
    public let bytesText: String
    public let finished: Bool
}

public final class DownloadsService: ObservableObject {
    public static let shared = DownloadsService()
    @Published public var active: DownloadStatus?
    private var lastActiveName: String?
    private var finishedClearAt: Date?

    public static let tempSuffixes = [".crdownload", ".download", ".part"]
    public init() {}

    public func poll(directory: URL? = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first) {
        guard let dir = directory else { return }
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey, .totalFileAllocatedSizeKey, .contentModificationDateKey], options: [.skipsHiddenFiles]) else {
            return
        }
        let inProgress = items.filter { url in
            let lower = url.lastPathComponent.lowercased()
            return Self.tempSuffixes.contains { lower.hasSuffix($0) }
        }

        if let item = inProgress.first {
            let cleanName = Self.cleanDownloadName(item.lastPathComponent)
            let (bytes, frac) = Self.inspectProgress(of: item)
            let text = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            lastActiveName = cleanName
            finishedClearAt = nil
            active = DownloadStatus(name: cleanName, fraction: frac, bytesText: text, finished: false)
        } else if let prev = lastActiveName {
            lastActiveName = nil
            finishedClearAt = Date().addingTimeInterval(6)
            active = DownloadStatus(name: prev, fraction: 1.0, bytesText: "Готово", finished: true)
        } else if let clearAt = finishedClearAt, Date() >= clearAt {
            finishedClearAt = nil
            active = nil
        }
    }

    public static func cleanDownloadName(_ filename: String) -> String {
        for s in tempSuffixes where filename.lowercased().hasSuffix(s) {
            return String(filename.dropLast(s.count))
        }
        return filename
    }

    private static func inspectProgress(of url: URL) -> (Int64, Double?) {
        let fm = FileManager.default
        // Safari .download — это пакет с Info.plist / файлом внутри
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            var totalBytes: Int64 = 0
            if let sub = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.fileSizeKey]) {
                for f in sub where f.lastPathComponent != "Info.plist" {
                    let sz = (try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    totalBytes += Int64(sz)
                }
            }
            let plistURL = url.appendingPathComponent("Info.plist")
            if let dict = NSDictionary(contentsOf: plistURL),
               let expected = (dict["DownloadEntryProgressTotalToLoad"] as? NSNumber)?.int64Value,
               expected > 0 {
                let done = (dict["DownloadEntryProgressBytesSoFar"] as? NSNumber)?.int64Value ?? totalBytes
                return (done, min(1.0, max(0.0, Double(done) / Double(expected))))
            }
            return (totalBytes, nil)
        } else {
            let sz = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            return (sz, nil)
        }
    }
}

// MARK: - GitHub Auto-Updater

public final class Updater: ObservableObject {
    public static let shared = Updater()
    @Published public var latestVersion: String?
    @Published public var downloadURL: URL?
    @Published public var updateAvailable = false
    @Published public var statusText = ""
    @Published public var installing = false

    public static let repo = "LookForExcuses/mynotch"

    public var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? AppVersion.current
    }

    public func check(userInitiated: Bool = false) {
        if userInitiated { statusText = "Проверяю GitHub…" }
        guard let url = URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest") else { return }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 12
        URLSession.shared.dataTask(with: req) { data, _, err in
            DispatchQueue.main.async {
                if let err = err {
                    if userInitiated { self.statusText = "Ошибка сети: \(err.localizedDescription)" }
                    return
                }
                guard let data = data,
                      let parsed = Self.parseReleaseJSON(data) else {
                    if userInitiated { self.statusText = "Не удалось прочитать ответ GitHub" }
                    return
                }
                self.latestVersion = parsed.tag
                self.downloadURL = parsed.assetURL
                self.updateAvailable = AppVersion.isNewer(remote: parsed.tag, than: self.currentVersion)
                if self.updateAvailable {
                    self.statusText = "Доступна версия \(parsed.tag) (сейчас \(self.currentVersion))"
                } else if userInitiated {
                    self.statusText = "Установлена актуальная версия (\(self.currentVersion))"
                }
            }
        }.resume()
    }

    public static func parseReleaseJSON(_ data: Data) -> (tag: String, assetURL: URL?)? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = obj["tag_name"] as? String else { return nil }
        var zipURL: URL?
        if let assets = obj["assets"] as? [[String: Any]] {
            for a in assets {
                if let name = a["name"] as? String, name.hasSuffix(".zip"),
                   let s = a["browser_download_url"] as? String, let u = URL(string: s) {
                    zipURL = u
                    break
                }
            }
        }
        if zipURL == nil {
            zipURL = URL(string: "https://github.com/\(repo)/releases/latest/download/MyNotch.zip")
        }
        return (tag, zipURL)
    }

    public func installUpdate() {
        guard let url = downloadURL, !installing else { return }
        installing = true
        statusText = "Скачиваю обновление…"
        URLSession.shared.downloadTask(with: url) { tmpFile, _, err in
            if let err = err {
                DispatchQueue.main.async {
                    self.installing = false
                    self.statusText = "Ошибка скачивания: \(err.localizedDescription)"
                }
                return
            }
            guard let tmpFile = tmpFile else { return }
            let fm = FileManager.default
            let workDir = fm.temporaryDirectory.appendingPathComponent("mynotch-update-\(UUID().uuidString)")
            do {
                try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
                let zipPath = workDir.appendingPathComponent("MyNotch.zip")
                try fm.moveItem(at: tmpFile, to: zipPath)

                let ditto = Process()
                ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                ditto.arguments = ["-x", "-k", zipPath.path, workDir.path]
                try ditto.run()
                ditto.waitUntilExit()

                let newApp = workDir.appendingPathComponent("MyNotch.app")
                guard fm.fileExists(atPath: newApp.appendingPathComponent("Contents/MacOS/MyNotch").path) else {
                    throw NSError(domain: "Updater", code: 2, userInfo: [NSLocalizedDescriptionKey: "В архиве не найден MyNotch.app"])
                }

                let currentBundle = Bundle.main.bundleURL
                let destApp: URL
                if currentBundle.pathExtension == "app" && fm.isWritableFile(atPath: currentBundle.deletingLastPathComponent().path) {
                    destApp = currentBundle
                } else if fm.isWritableFile(atPath: "/Applications") {
                    destApp = URL(fileURLWithPath: "/Applications/MyNotch.app")
                } else {
                    let userApps = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
                    try? fm.createDirectory(at: userApps, withIntermediateDirectories: true)
                    destApp = userApps.appendingPathComponent("MyNotch.app")
                }

                let xattr = Process()
                xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
                xattr.arguments = ["-dr", "com.apple.quarantine", newApp.path]
                try? xattr.run()
                xattr.waitUntilExit()

                if fm.fileExists(atPath: destApp.path) {
                    try fm.removeItem(at: destApp)
                }
                try fm.moveItem(at: newApp, to: destApp)
                try? fm.removeItem(at: workDir)

                DispatchQueue.main.async {
                    self.statusText = "Перезапуск…"
                    let open = Process()
                    open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                    open.arguments = ["-n", destApp.path]
                    try? open.run()
                    NSApp.terminate(nil)
                }
            } catch {
                DispatchQueue.main.async {
                    self.installing = false
                    self.statusText = "Ошибка установки: \(error.localizedDescription)"
                }
            }
        }.resume()
    }
}
