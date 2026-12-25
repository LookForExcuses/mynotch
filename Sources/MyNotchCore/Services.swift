import Foundation
import AppKit
import EventKit
import IOBluetooth
import IOKit.ps
import UserNotifications
import Carbon.HIToolbox
import ServiceManagement

// MARK: - Notifications

private final class NotificationCenterDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationCenterDelegate()
    static let updateCategoryID = "MYNOTCH_UPDATE_CATEGORY"
    static let installActionID = "MYNOTCH_INSTALL_UPDATE"

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let cat = response.notification.request.content.categoryIdentifier
        if response.actionIdentifier == Self.installActionID ||
            (cat == Self.updateCategoryID && response.actionIdentifier == UNNotificationDefaultActionIdentifier) {
            DispatchQueue.main.async {
                Updater.shared.installUpdate()
            }
        }
        completionHandler()
    }
}

public enum Notifier {
    public static func setup() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = NotificationCenterDelegate.shared
        let installAction = UNNotificationAction(
            identifier: NotificationCenterDelegate.installActionID,
            title: "Обновить и перезапустить",
            options: [.foreground]
        )
        let updateCat = UNNotificationCategory(
            identifier: NotificationCenterDelegate.updateCategoryID,
            actions: [installAction],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([updateCat])
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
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

    public static func sendUpdateAvailable(version: String, summary: String) {
        let cleanVer = version.hasPrefix("v") ? version : "v\(version)"
        let title = "Доступно обновление MyNotch \(cleanVer)"
        let body = summary.isEmpty
            ? "Нажмите на уведомление или кнопку «Обновить» на острове: свежая сборка установится автоматически."
            : "\(summary). Нажмите, чтобы обновить и перезапустить MyNotch."
        if Bundle.main.bundleIdentifier != nil {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            content.categoryIdentifier = NotificationCenterDelegate.updateCategoryID
            let req = UNNotificationRequest(identifier: "mynotch-update-\(cleanVer)", content: content, trigger: nil)
            UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
        } else {
            send(title, body)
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

/// Отдельная горячая клавиша полного скрытия и показа самого динамического острова с экрана (не конфликтует с системным ⌥⌘H «Скрыть остальные»).
public enum HideHotKeyPreset: String, CaseIterable, Identifiable {
    case ctrlOptH = "ctrl_opt_h"
    case optCmdBackslash = "opt_cmd_backslash"
    case ctrlOptZero = "ctrl_opt_0"
    case disabled = "disabled"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .ctrlOptH: return "⌃⌥H"
        case .optCmdBackslash: return "⌥⌘\\"
        case .ctrlOptZero: return "⌃⌥0"
        case .disabled: return "Выключена"
        }
    }

    public var keyCodeAndModifiers: (UInt32, UInt32)? {
        switch self {
        case .ctrlOptH: return (UInt32(kVK_ANSI_H), UInt32(controlKey | optionKey))
        case .optCmdBackslash: return (UInt32(kVK_ANSI_Backslash), UInt32(cmdKey | optionKey))
        case .ctrlOptZero: return (UInt32(kVK_ANSI_0), UInt32(controlKey | optionKey))
        case .disabled: return nil
        }
    }
}

public final class HotKeyService {
    public static let shared = HotKeyService()

    private var handlerRef: EventHandlerRef?
    private var registeredRefs: [UInt32: EventHotKeyRef] = [:]
    private var actions: [UInt32: () -> Void] = [:]

    private func ensureHandlerInstalled() {
        guard handlerRef == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { _, event, _ in
            guard let event = event else { return noErr }
            var hkID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hkID
            )
            if status == noErr {
                let triggeredID = hkID.id
                DispatchQueue.main.async {
                    HotKeyService.shared.actions[triggeredID]?()
                }
            }
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), callback, 1, &eventType, nil, &handlerRef)
    }

    private func bind(id: UInt32, keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        ensureHandlerInstalled()
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x4D4E5448), id: id) // 'MNTH'
        if RegisterEventHotKey(keyCode, modifiers, hkID, GetApplicationEventTarget(), 0, &ref) == noErr,
           let ref = ref {
            registeredRefs[id] = ref
            actions[id] = action
        }
    }

    public func register(preset: HotKeyPreset, action: @escaping () -> Void) {
        unregister()
        guard let (keyCode, modifiers) = preset.keyCodeAndModifiers else { return }
        bind(id: 1, keyCode: keyCode, modifiers: modifiers, action: action)
    }

    /// Регистрирует полный набор глобальных хоткеев MyNotch: закрепление/показ острова, полное скрытие острова, лаунчер `⌥Space`, буфер `⌥⌘V` и окна в стиле Rectangle (`⌃⌥`).
    public func registerSuite(
        islandPreset: HotKeyPreset,
        onToggleIsland: @escaping () -> Void,
        hidePreset: HideHotKeyPreset = .disabled,
        onToggleHideIsland: @escaping () -> Void = {},
        launcherHotKeyEnabled: Bool,
        onToggleLauncher: @escaping () -> Void,
        clipboardHotKeyEnabled: Bool,
        onToggleClipboard: @escaping () -> Void,
        windowHotKeysEnabled: Bool,
        onWindowTile: @escaping (WindowTileLayout) -> Void
    ) {
        unregister()

        if let (kc, mods) = islandPreset.keyCodeAndModifiers {
            bind(id: 1, keyCode: kc, modifiers: mods, action: onToggleIsland)
        }

        if let (hkc, hmods) = hidePreset.keyCodeAndModifiers {
            bind(id: 4, keyCode: hkc, modifiers: hmods, action: onToggleHideIsland)
        }

        // Лаунчер + калькулятор по ⌥Space (если сам основной хоткей не занят под ⌥Space)
        if launcherHotKeyEnabled && islandPreset != .optSpace {
            bind(id: 2, keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey), action: onToggleLauncher)
        }

        // Буфер обмена и сниппеты по ⌥⌘V
        if clipboardHotKeyEnabled {
            bind(id: 3, keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(cmdKey | optionKey), action: onToggleClipboard)
        }

        // Полная замена хоткеев Rectangle (⌃⌥ + стрелки / Enter / C / Delete / Tab)
        if windowHotKeysEnabled {
            let ctrlOpt = UInt32(controlKey | optionKey)
            bind(id: 10, keyCode: UInt32(kVK_LeftArrow), modifiers: ctrlOpt) { onWindowTile(.leftHalf) }
            bind(id: 11, keyCode: UInt32(kVK_RightArrow), modifiers: ctrlOpt) { onWindowTile(.rightHalf) }
            bind(id: 12, keyCode: UInt32(kVK_UpArrow), modifiers: ctrlOpt) { onWindowTile(.topHalf) }
            bind(id: 13, keyCode: UInt32(kVK_DownArrow), modifiers: ctrlOpt) { onWindowTile(.bottomHalf) }
            bind(id: 14, keyCode: UInt32(kVK_Return), modifiers: ctrlOpt) { onWindowTile(.maximize) }
            bind(id: 15, keyCode: UInt32(kVK_ANSI_C), modifiers: ctrlOpt) { onWindowTile(.center) }
            bind(id: 16, keyCode: UInt32(kVK_Delete), modifiers: ctrlOpt) { onWindowTile(.restore) }
            bind(id: 17, keyCode: UInt32(kVK_Tab), modifiers: ctrlOpt) { onWindowTile(.nextDisplay) }
        }
    }

    public func unregister() {
        for (_, ref) in registeredRefs {
            UnregisterEventHotKey(ref)
        }
        registeredRefs.removeAll()
        actions.removeAll()
    }
}

// MARK: - All Connected Bluetooth Devices + HID Battery Levels

public struct DeviceBatteries: Equatable {
    public var connectedDevices: [BluetoothDeviceItem] = []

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
        return "\(prefix) (\(status)): " + parts.joined(separator: " · ")
    }
}

public struct AccessoryPowerEntry: Equatable {
    public var name: String
    public var category: String
    public var battery: Int
    public var leftBattery: Int?
    public var rightBattery: Int?
    public var caseBattery: Int?
    public var charging: Bool
    public var transport: String

    public init(
        name: String,
        category: String = "",
        battery: Int,
        leftBattery: Int? = nil,
        rightBattery: Int? = nil,
        caseBattery: Int? = nil,
        charging: Bool = false,
        transport: String = "Bluetooth LE"
    ) {
        self.name = name
        self.category = category
        self.battery = battery
        self.leftBattery = leftBattery
        self.rightBattery = rightBattery
        self.caseBattery = caseBattery
        self.charging = charging
        self.transport = transport
    }
}

public final class DevicesService: ObservableObject {
    public static let shared = DevicesService()
    @Published public var info = DeviceBatteries()
    private var timer: Timer?
    private var powerRunLoopSource: CFRunLoopSource?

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
        // Мгновенная реакция на изменение заряда или подключение BLE-аксессуара в IOKit Power Sources
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        if let src = IOPSNotificationCreateRunLoopSource({ ptr in
            guard let ptr = ptr else { return }
            let svc = Unmanaged<DevicesService>.fromOpaque(ptr).takeUnretainedValue()
            svc.refresh()
        }, ctx)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
            powerRunLoopSource = src
        }
        timer = Timer.scheduledTimer(withTimeInterval: 12, repeats: true) { [weak self] _ in self?.refresh() }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        if let src = powerRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
            powerRunLoopSource = nil
        }
        info = DeviceBatteries()
    }

    public func refresh() {
        DispatchQueue.global(qos: .utility).async {
            let btData = Self.runProcess("/usr/sbin/system_profiler", ["SPBluetoothDataType", "-json"])
            let ioRegData = Self.runProcess("/usr/sbin/ioreg", ["-a", "-r", "-k", "BatteryPercent"])
            let hidEntries = Self.parseIORegBatteryPlist(ioRegData)
            var iopsEntries = Self.queryIOPSAccessoryBatteries()
            if iopsEntries.isEmpty {
                let pmsetOut = String(data: Self.runProcess("/usr/bin/pmset", ["-g", "accps"]), encoding: .utf8) ?? ""
                iopsEntries = Self.parsePmsetAccpsOutput(pmsetOut)
            }
            let liveIOBT = Self.queryConnectedIOBluetoothDevices()

            var parsed = Self.parseBluetoothJSON(
                btData,
                hidBatteries: hidEntries,
                accessoryPower: iopsEntries,
                extraConnected: liveIOBT
            )
            if parsed.watchLevel == nil {
                Self.applyWatchFallback(into: &parsed, urls: [Self.localWatchFile, Self.iCloudWatchFile])
            }
            DispatchQueue.main.async {
                self.info = parsed
            }
        }
    }

    private static func runProcess(_ path: String, _ args: [String]) -> Data {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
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

    private static func queryConnectedIOBluetoothDevices() -> [(name: String, address: String, minorType: String)] {
        guard let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else { return [] }
        var out: [(String, String, String)] = []
        for d in paired where d.isConnected() {
            let name = (d.nameOrAddress ?? "Bluetooth").replacingOccurrences(of: "\u{00A0}", with: " ")
            let addr = (d.addressString ?? name).uppercased().replacingOccurrences(of: "-", with: ":")
            let minor: String
            switch d.deviceClassMajor {
            case 4: minor = "Headphones"
            case 5:
                if d.deviceClassMinor == 1 { minor = "Keyboard" }
                else if d.deviceClassMinor == 2 { minor = "Gamepad" }
                else { minor = "Mouse" }
            default: minor = ""
            }
            out.append((name, addr, minor))
        }
        return out
    }

    /// Извлекает проценты заряда Bluetooth/BLE HID-устройств (мыши, клавиатуры, трекпады, геймпады) из XML plist `ioreg -a -r -k BatteryPercent`.
    public static func parseIORegBatteryPlist(_ data: Data) -> [(name: String, battery: Int, isBluetooth: Bool, address: String)] {
        guard !data.isEmpty,
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) else {
            return []
        }
        var results: [(name: String, battery: Int, isBluetooth: Bool, address: String)] = []

        func walk(_ node: Any) {
            if let arr = node as? [Any] {
                for el in arr { walk(el) }
            } else if let dict = node as? [String: Any] {
                if let pct = parsePercent(dict["BatteryPercent"]) {
                    let rawName = (dict["Product"] as? String)
                        ?? (dict["DeviceName"] as? String)
                        ?? (dict["IORegistryEntryName"] as? String)
                        ?? ""
                    let cleanName = rawName.replacingOccurrences(of: "\u{00A0}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
                    let transport = ((dict["Transport"] as? String) ?? "").lowercased()
                    let isBT = transport.contains("bluetooth") || transport.contains("ble") || (dict["BD_ADDR"] != nil) || (dict["DeviceAddress"] != nil)
                    let addr = ((dict["DeviceAddress"] as? String) ?? (dict["SerialNumber"] as? String) ?? cleanName)
                        .uppercased()
                        .replacingOccurrences(of: "-", with: ":")
                    if !cleanName.isEmpty {
                        results.append((cleanName, pct, isBT, addr))
                    }
                }
                if let children = dict["IORegistryEntryChildren"] {
                    walk(children)
                }
            }
        }

        walk(plist)
        return results
    }

    /// Читает заряд всех BLE GATT и Bluetooth-аксессуаров напрямую из системной шины `IOPSCopyPowerSourcesByType(4)`
    /// (именно отсюда само меню Bluetooth в macOS берёт заряд BLE-клавиатур вроде Node 75 LP-1, мышей Logitech и кейсов AirPods).
    public static func queryIOPSAccessoryBatteries() -> [AccessoryPowerEntry] {
        typealias CopyByTypeFn = @convention(c) (Int32) -> Unmanaged<CFTypeRef>?
        guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "IOPSCopyPowerSourcesByType") else {
            return []
        }
        let fn = unsafeBitCast(sym, to: CopyByTypeFn.self)
        // Type 4 = kIOPSSourceTypeAccessory (или 0 = все источники, фильтруем Type == "Accessory Source")
        let blobUnmanaged = fn(4) ?? fn(0)
        guard let blob = blobUnmanaged?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return []
        }
        var dicts: [[String: Any]] = []
        for src in list {
            if let desc = IOPSGetPowerSourceDescription(blob, src)?.takeUnretainedValue() as? [String: Any] {
                dicts.append(desc)
            }
        }
        return parseIOPSAccessoryDicts(dicts)
    }

    /// Чистый парсер словарей `IOPSGetPowerSourceDescription` для аксессуаров (покрыт модульными тестами).
    public static func parseIOPSAccessoryDicts(_ dicts: [[String: Any]]) -> [AccessoryPowerEntry] {
        var byBaseName: [String: AccessoryPowerEntry] = [:]
        var orderedKeys: [String] = []

        for d in dicts {
            let psType = (d["Type"] as? String) ?? ""
            let transport = (d["Transport Type"] as? String) ?? ""
            if psType == "InternalBattery" || transport == "Internal" { continue }
            if let present = d["Is Present"] as? Int, present == 0 { continue }

            guard let rawName = d["Name"] as? String else { continue }
            let cleanRaw = rawName.replacingOccurrences(of: "\u{00A0}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanRaw.isEmpty, let cap = parsePercent(d["Current Capacity"]) else { continue }

            let category = (d["Accessory Category"] as? String) ?? ""
            let partID = (d["Part Identifier"] as? String) ?? ""
            let isCase = partID == "Case" || category.lowercased().contains("case") || cleanRaw.hasSuffix(" Case")
            let baseName = isCase && cleanRaw.hasSuffix(" Case")
                ? String(cleanRaw.dropLast(5)).trimmingCharacters(in: .whitespaces)
                : cleanRaw
            let key = baseName.lowercased()

            let charging = ((d["Is Charging"] as? Int) == 1)
                || ((d["Is Charging"] as? Bool) == true)
                || (((d["Power Source State"] as? String) ?? "") == "AC Power")

            var leftLv: Int?
            var rightLv: Int?
            if let parts = d["Combined Parts"] as? [[String: Any]] {
                for p in parts {
                    let pid = ((p["Part Identifier"] as? String) ?? "").lowercased()
                    let pCap = parsePercent(p["Current Capacity"])
                    if pid == "left" { leftLv = pCap }
                    else if pid == "right" { rightLv = pCap }
                }
            }

            if var existing = byBaseName[key] {
                if isCase {
                    existing.caseBattery = cap
                } else {
                    existing.battery = cap
                    existing.charging = charging
                    if !category.isEmpty { existing.category = category }
                    if let l = leftLv { existing.leftBattery = l }
                    if let r = rightLv { existing.rightBattery = r }
                }
                byBaseName[key] = existing
            } else {
                orderedKeys.append(key)
                byBaseName[key] = AccessoryPowerEntry(
                    name: baseName,
                    category: category,
                    battery: cap,
                    leftBattery: leftLv,
                    rightBattery: rightLv,
                    caseBattery: isCase ? cap : nil,
                    charging: isCase ? false : charging,
                    transport: transport.isEmpty ? "Bluetooth LE" : transport
                )
            }
        }

        return orderedKeys.compactMap { byBaseName[$0] }
    }

    /// Резервный текстовый парсер `pmset -g accps` (на случай отсутствия символа `IOPSCopyPowerSourcesByType`).
    public static func parsePmsetAccpsOutput(_ text: String) -> [AccessoryPowerEntry] {
        var out: [AccessoryPowerEntry] = []
        for rawLine in text.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("-") else { continue }
            if line.contains("InternalBattery") { continue }
            // Пример строки: "-Node 75 LP-1 (id=39589351)\t17%; charging;"
            guard let idRange = line.range(of: "(id=") else { continue }
            let namePart = line[line.index(after: line.startIndex)..<idRange.lowerBound]
                .replacingOccurrences(of: "\u{00A0}", with: " ")
                .trimmingCharacters(in: .whitespaces)
            guard !namePart.isEmpty else { continue }
            let afterParen = String(line[idRange.lowerBound...])
            guard let pctMatch = afterParen.range(of: "[0-9]{1,3}%", options: .regularExpression),
                  let pct = parsePercent(String(afterParen[pctMatch])) else { continue }
            let charging = afterParen.lowercased().contains("charging") && !afterParen.lowercased().contains("discharging")
            out.append(AccessoryPowerEntry(name: namePart, battery: pct, charging: charging))
        }
        return out
    }

    private static func matchAccessoryPower(for name: String, in entries: [AccessoryPowerEntry]) -> AccessoryPowerEntry? {
        let lower = name.lowercased()
        if let exact = entries.first(where: { $0.name.lowercased() == lower }) {
            return exact
        }
        return entries.first(where: {
            let e = $0.name.lowercased()
            return (e.count >= 4 && lower.contains(e)) || (lower.count >= 4 && e.contains(lower))
        })
    }

    public static func parsePercent(_ any: Any?) -> Int? {
        if let n = any as? Int { return max(0, min(100, n)) }
        if let n = any as? NSNumber { return max(0, min(100, n.intValue)) }
        if let s = any as? String {
            let digits = s.replacingOccurrences(of: "[^0-9]", with: "", options: .regularExpression)
            if let v = Int(digits) { return max(0, min(100, v)) }
        }
        return nil
    }

    private static func matchHIDBattery(for name: String, address: String, in hid: [(name: String, battery: Int, isBluetooth: Bool, address: String)]) -> Int? {
        let lowerName = name.lowercased()
        let normAddr = address.uppercased().replacingOccurrences(of: "-", with: ":")
        if !normAddr.isEmpty, let exactAddr = hid.first(where: { !$0.address.isEmpty && $0.address == normAddr }) {
            return exactAddr.battery
        }
        if let exactName = hid.first(where: { $0.name.lowercased() == lowerName }) {
            return exactName.battery
        }
        if let partial = hid.first(where: {
            let h = $0.name.lowercased()
            return (h.count >= 4 && lowerName.contains(h)) || (lowerName.count >= 4 && h.contains(lowerName))
        }) {
            return partial.battery
        }
        return nil
    }

    public static func parseBluetoothJSON(
        _ data: Data,
        hidBatteries: [(name: String, battery: Int, isBluetooth: Bool, address: String)] = [],
        accessoryPower: [AccessoryPowerEntry] = [],
        extraConnected: [(name: String, address: String, minorType: String)] = []
    ) -> DeviceBatteries {
        var res = DeviceBatteries()
        var itemsByKey: [String: BluetoothDeviceItem] = [:]
        var orderedKeys: [String] = []

        func upsert(_ item: BluetoothDeviceItem) {
            if let existing = itemsByKey[item.id] {
                var merged = existing
                if item.connected && !merged.connected { merged.connected = true }
                if merged.battery == nil { merged.battery = item.battery }
                if merged.leftBattery == nil { merged.leftBattery = item.leftBattery }
                if merged.rightBattery == nil { merged.rightBattery = item.rightBattery }
                if merged.caseBattery == nil { merged.caseBattery = item.caseBattery }
                if merged.kind == .other && item.kind != .other { merged.kind = item.kind }
                itemsByKey[item.id] = merged
            } else {
                itemsByKey[item.id] = item
                orderedKeys.append(item.id)
            }
        }

        struct Candidate {
            let name: String
            let props: [String: Any]
            let connected: Bool
        }
        var candidates: [Candidate] = []
        if !data.isEmpty,
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let arr = root["SPBluetoothDataType"] as? [[String: Any]] {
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
        }

        for c in candidates {
            let normName = c.name.replacingOccurrences(of: "\u{00A0}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            let minor = (c.props["device_minorType"] as? String) ?? ""
            let addr = ((c.props["device_address"] as? String) ?? "").uppercased().replacingOccurrences(of: "-", with: ":")
            let key = addr.isEmpty ? normName.lowercased() : addr

            let main = parsePercent(c.props["device_batteryLevelMain"] ?? c.props["device_batteryLevel"])
            let left = parsePercent(c.props["device_batteryLevelLeft"])
            let right = parsePercent(c.props["device_batteryLevelRight"])
            let caseLv = parsePercent(c.props["device_batteryLevelCase"])
            let hidLv = matchHIDBattery(for: normName, address: addr, in: hidBatteries)
            let acc = matchAccessoryPower(for: normName, in: accessoryPower)

            let finalLeft = left ?? acc?.leftBattery
            let finalRight = right ?? acc?.rightBattery
            let finalCase = caseLv ?? acc?.caseBattery
            let lr = [finalLeft, finalRight].compactMap { $0 }
            let computedBattery = main ?? (lr.isEmpty ? nil : lr.min()) ?? hidLv ?? acc?.battery
            let isCharging = acc?.charging ?? false
            let effectiveMinor = minor.isEmpty ? (acc?.category ?? "") : minor
            let kind = BluetoothDeviceKind.detect(name: normName, minorType: effectiveMinor)
            let hasLiveBeacon = c.connected || c.props["device_rssi"] != nil

            // Все реально подключённые к Маку Bluetooth-устройства всегда попадают в список
            if c.connected {
                upsert(BluetoothDeviceItem(
                    id: key,
                    name: normName,
                    kind: kind,
                    connected: true,
                    battery: computedBattery,
                    leftBattery: finalLeft,
                    rightBattery: finalRight,
                    caseBattery: finalCase,
                    charging: isCharging,
                    source: acc != nil ? "Bluetooth LE" : "Bluetooth"
                ))
            }

            // Наушники AirPods / Beats (подключённые или открытый кейс рядом по BLE-маяку)
            let isHeadphones = kind == .airpods || kind == .headphones
            if isHeadphones && computedBattery != nil && hasLiveBeacon {
                if res.airPodsLevel == nil || (c.connected && !res.airPodsConnected) {
                    res.airPodsName = normName
                    res.airPodsLevel = computedBattery
                    res.airPodsLeft = finalLeft
                    res.airPodsRight = finalRight
                    res.airPodsCase = finalCase
                    res.airPodsConnected = c.connected
                }
                if !c.connected && kind == .airpods {
                    upsert(BluetoothDeviceItem(
                        id: key,
                        name: normName,
                        kind: .airpods,
                        connected: false,
                        battery: computedBattery,
                        leftBattery: finalLeft,
                        rightBattery: finalRight,
                        caseBattery: finalCase,
                        charging: isCharging,
                        source: "BLE-маяк"
                    ))
                }
            }

            // Apple Watch
            if kind == .watch {
                if res.watchName == nil { res.watchName = normName }
                if let w = computedBattery {
                    res.watchName = normName
                    res.watchLevel = w
                    res.watchSource = "Bluetooth"
                    if !c.connected {
                        upsert(BluetoothDeviceItem(
                            id: key,
                            name: normName,
                            kind: .watch,
                            connected: false,
                            battery: w,
                            source: "Bluetooth"
                        ))
                    }
                }
            }
        }

        // Дополняем активными соединениями из IOBluetooth (если устройство подключилось секунду назад)
        for ext in extraConnected {
            let key = ext.address.isEmpty ? ext.name.lowercased() : ext.address
            let acc = matchAccessoryPower(for: ext.name, in: accessoryPower)
            let kind = BluetoothDeviceKind.detect(name: ext.name, minorType: ext.minorType.isEmpty ? (acc?.category ?? "") : ext.minorType)
            let hidLv = matchHIDBattery(for: ext.name, address: ext.address, in: hidBatteries) ?? acc?.battery
            upsert(BluetoothDeviceItem(
                id: key,
                name: ext.name,
                kind: kind,
                connected: true,
                battery: hidLv,
                leftBattery: acc?.leftBattery,
                rightBattery: acc?.rightBattery,
                caseBattery: acc?.caseBattery,
                charging: acc?.charging ?? false,
                source: "Bluetooth"
            ))
        }

        // Дополняем ВСЕМИ присутствующими аксессуарами из IOKit Accessory Power Sources (Is Present == 1):
        // наушники AirPods + зарядный кейс, BLE-клавиатуры, мыши, трекпады, геймпады и часы (ровно как системный виджет Батареи macOS).
        for acc in accessoryPower {
            let lower = acc.name.lowercased()
            let kind = BluetoothDeviceKind.detect(name: acc.name, minorType: acc.category)

            if kind == .airpods || kind == .headphones {
                if res.airPodsLevel == nil {
                    res.airPodsName = acc.name
                    res.airPodsLevel = acc.battery
                    res.airPodsLeft = acc.leftBattery
                    res.airPodsRight = acc.rightBattery
                    res.airPodsCase = acc.caseBattery
                    res.airPodsConnected = false
                } else if res.airPodsCase == nil, let c = acc.caseBattery {
                    res.airPodsCase = c
                }
            } else if kind == .watch, res.watchLevel == nil {
                res.watchName = acc.name
                res.watchLevel = acc.battery
                res.watchCharging = acc.charging
                res.watchSource = acc.transport
            }

            if let matchKey = itemsByKey.keys.first(where: { k in
                guard let item = itemsByKey[k] else { return false }
                let n = item.name.lowercased()
                return n == lower || (n.count >= 4 && lower.contains(n)) || (lower.count >= 4 && n.contains(lower))
            }), var existing = itemsByKey[matchKey] {
                if existing.battery == nil { existing.battery = acc.battery }
                if existing.leftBattery == nil { existing.leftBattery = acc.leftBattery }
                if existing.rightBattery == nil { existing.rightBattery = acc.rightBattery }
                if existing.caseBattery == nil { existing.caseBattery = acc.caseBattery }
                if acc.charging { existing.charging = true }
                itemsByKey[matchKey] = existing
            } else {
                let isInputPeripheral = (kind == .keyboard || kind == .mouse || kind == .trackpad || kind == .gamepad)
                upsert(BluetoothDeviceItem(
                    id: "iops:\(lower)",
                    name: acc.name,
                    kind: kind,
                    connected: isInputPeripheral,
                    battery: acc.battery,
                    leftBattery: acc.leftBattery,
                    rightBattery: acc.rightBattery,
                    caseBattery: acc.caseBattery,
                    charging: acc.charging,
                    source: acc.transport
                ))
            }
        }

        // Дополняем BLE HID-устройствами (мыши, клавиатуры, трекпады), которые активны в IORegistry
        for hid in hidBatteries where hid.isBluetooth {
            let lower = hid.name.lowercased()
            let alreadyMatched = itemsByKey.values.contains {
                let n = $0.name.lowercased()
                return n == lower || (n.count >= 4 && lower.contains(n)) || (lower.count >= 4 && n.contains(lower))
            }
            if !alreadyMatched {
                let key = "hid:\(lower)"
                let kind = BluetoothDeviceKind.detect(name: hid.name, minorType: "")
                upsert(BluetoothDeviceItem(
                    id: key,
                    name: hid.name,
                    kind: kind,
                    connected: true,
                    battery: hid.battery,
                    source: "Bluetooth HID"
                ))
            }
        }

        res.connectedDevices = orderedKeys.compactMap { itemsByKey[$0] }.sorted { a, b in
            if a.connected != b.connected { return a.connected && !b.connected }
            if (a.battery != nil) != (b.battery != nil) { return a.battery != nil }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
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

            let wName = res.watchName ?? "Apple Watch"
            if let idx = res.connectedDevices.firstIndex(where: { $0.kind == .watch }) {
                res.connectedDevices[idx].battery = lv
                res.connectedDevices[idx].charging = res.watchCharging
                res.connectedDevices[idx].source = src
            } else {
                res.connectedDevices.append(BluetoothDeviceItem(
                    id: "watch-bridge",
                    name: wName,
                    kind: .watch,
                    connected: false,
                    battery: lv,
                    charging: res.watchCharging,
                    source: src
                ))
            }
        }
    }
}

// MARK: - Calendar Sync (EventKit)

public enum CalendarAuthState: String, Equatable {
    case notDetermined
    case authorized
    case denied
}

public struct CalendarSourceItem: Identifiable, Equatable {
    public let id: String
    public let title: String
    public let accountTitle: String

    public init(id: String, title: String, accountTitle: String = "") {
        self.id = id
        self.title = title
        self.accountTitle = accountTitle
    }
}

public struct UpcomingMeeting: Equatable, Identifiable {
    public var id: String { "\(title)-\(Int(startDate.timeIntervalSince1970))" }
    public let title: String
    public let startDate: Date
    public let endDate: Date
    public let calendarTitle: String
    public let location: String
    public let callURL: URL?

    public init(
        title: String,
        startDate: Date,
        endDate: Date,
        calendarTitle: String = "",
        location: String = "",
        callURL: URL? = nil
    ) {
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.calendarTitle = calendarTitle
        self.location = location
        self.callURL = callURL ?? Self.extractMeetingCallURL(from: [location])
    }

    /// Извлекает ссылку на видеозвонок (Zoom, Google Meet, Microsoft Teams, Telegram, Webex, Discord) из полей события Календаря.
    public static func extractMeetingCallURL(from fields: [String?], explicitURL: URL? = nil) -> URL? {
        let callHosts = [
            "zoom.us", "meet.google.com", "teams.microsoft.com", "teams.live.com",
            "webex.com", "t.me", "discord.gg", "discord.com", "telemost.yandex.ru",
            "salutejazz.ru", "whereby.com", "around.co", "cal.com",
        ]
        if let u = explicitURL, let h = u.host?.lowercased(), callHosts.contains(where: { h == $0 || h.hasSuffix(".\($0)") }) {
            return u
        }
        let pattern = #"https?://[^\s<>\"\)\]]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return explicitURL
        }
        for raw in fields {
            guard let text = raw, !text.isEmpty else { continue }
            let ns = text as NSString
            let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            for m in matches {
                let candidate = ns.substring(with: m.range).trimmingCharacters(in: CharacterSet(charactersIn: ".,;"))
                guard let url = URL(string: candidate), let host = url.host?.lowercased() else { continue }
                if callHosts.contains(where: { host == $0 || host.hasSuffix(".\($0)") }) {
                    return url
                }
            }
        }
        return explicitURL
    }

    public func badgeText(now: Date = Date()) -> String {
        let mins = Int(round(startDate.timeIntervalSince(now) / 60.0))
        let when: String
        if mins <= 0 && endDate > now {
            when = "сейчас"
        } else if mins > 0 && mins < 60 {
            when = "через \(mins) мин"
        } else if Calendar.current.isDate(startDate, inSameDayAs: now) {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            when = "в \(f.string(from: startDate))"
        } else if Calendar.current.isDate(startDate, inSameDayAs: now.addingTimeInterval(86400)) {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            when = "завтра \(f.string(from: startDate))"
        } else {
            let f = DateFormatter()
            f.locale = Locale(identifier: "ru_RU")
            f.dateFormat = "d MMM HH:mm"
            when = f.string(from: startDate)
        }
        return "\(title) · \(when)"
    }
}

public final class CalendarService: ObservableObject {
    public static let shared = CalendarService()
    @Published public var nextMeeting: UpcomingMeeting?
    @Published public var upcomingMeetings: [UpcomingMeeting] = []
    @Published public var availableCalendars: [CalendarSourceItem] = []
    @Published public var disabledCalendarIDs: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(disabledCalendarIDs), forKey: "disabledCalendars")
        }
    }
    @Published public var authorized: Bool = false
    @Published public var authState: CalendarAuthState = .notDetermined
    @Published public var lastSyncedAt: Date?

    private let store = EKEventStore()
    private var timer: Timer?
    private var storeObserver: NSObjectProtocol?

    public init() {
        let saved = UserDefaults.standard.stringArray(forKey: "disabledCalendars") ?? []
        self.disabledCalendarIDs = Set(saved)
        updateCurrentAuthStatus()
    }

    public func updateCurrentAuthStatus() {
        let st = EKEventStore.authorizationStatus(for: .event)
        switch st {
        case .notDetermined:
            authState = .notDetermined
            authorized = false
        case .denied, .restricted:
            authState = .denied
            authorized = false
        default:
            // .fullAccess или .authorized (но не writeOnly)
            if #available(macOS 14.0, *) {
                if st == .fullAccess {
                    authState = .authorized
                    authorized = true
                } else {
                    authState = .denied
                    authorized = false
                }
            } else {
                authState = .authorized
                authorized = true
            }
        }
    }

    public func enable(activateAppForPrompt: Bool = false) {
        updateCurrentAuthStatus()
        if activateAppForPrompt && authState == .notDetermined {
            NSApp.activate(ignoringOtherApps: true)
        }
        requestAccess { [weak self] granted in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.authorized = granted
                self.authState = granted ? .authorized : .denied
                if granted {
                    self.startObservingStore()
                    self.refresh()
                    self.timer?.invalidate()
                    self.timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
                }
            }
        }
    }

    public func syncNow() {
        updateCurrentAuthStatus()
        if authState == .authorized {
            store.refreshSourcesIfNecessary()
            refresh()
        } else {
            enable(activateAppForPrompt: true)
        }
    }

    public func toggleCalendar(id: String) {
        if disabledCalendarIDs.contains(id) {
            disabledCalendarIDs.remove(id)
        } else {
            disabledCalendarIDs.insert(id)
        }
        refresh()
    }

    public func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        if let obs = storeObserver {
            NotificationCenter.default.removeObserver(obs)
            storeObserver = nil
        }
        nextMeeting = nil
        upcomingMeetings = []
    }

    private func startObservingStore() {
        guard storeObserver == nil else { return }
        storeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: store,
            queue: .main
        ) { [weak self] _ in
            self?.refresh()
        }
    }

    private func requestAccess(_ completion: @escaping (Bool) -> Void) {
        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents { granted, _ in completion(granted) }
        } else {
            store.requestAccess(to: .event) { granted, _ in completion(granted) }
        }
    }

    public func refresh() {
        let allCals = store.calendars(for: .event)
        let calItems = allCals.map {
            CalendarSourceItem(id: $0.calendarIdentifier, title: $0.title, accountTitle: $0.source?.title ?? "")
        }.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }

        let activeCals = allCals.filter { !disabledCalendarIDs.contains($0.calendarIdentifier) }
        let now = Date()
        let end = now.addingTimeInterval(7 * 24 * 3600)

        let events: [EKEvent]
        if activeCals.isEmpty && !allCals.isEmpty {
            events = []
        } else {
            let pred = store.predicateForEvents(
                withStart: now.addingTimeInterval(-900),
                end: end,
                calendars: activeCals.isEmpty ? nil : activeCals
            )
            events = store.events(matching: pred)
                .filter { !$0.isAllDay && $0.endDate > now }
                .sorted { $0.startDate < $1.startDate }
        }

        let mapped = Array(events.prefix(6)).map { ev in
            UpcomingMeeting(
                title: (ev.title?.isEmpty == false ? ev.title! : "Встреча"),
                startDate: ev.startDate,
                endDate: ev.endDate,
                calendarTitle: ev.calendar?.title ?? "",
                location: ev.location ?? "",
                callURL: UpcomingMeeting.extractMeetingCallURL(from: [ev.location, ev.notes], explicitURL: ev.url)
            )
        }

        DispatchQueue.main.async {
            self.availableCalendars = calItems
            self.upcomingMeetings = mapped
            self.nextMeeting = mapped.first
            self.lastSyncedAt = now
        }
    }
}

// MARK: - Flexible Pomodoro & Downloads

public final class PomodoroService: ObservableObject {
    public static let shared = PomodoroService()
    public static let presets: [Int] = [5, 10, 15, 25, 45, 60, 90, 120]

    @Published public var running = false
    @Published public var isBreak = false
    @Published public var alertRinging = false
    @Published public var hapticStrengthRaw: String = UserDefaults.standard.string(forKey: "hapticStrength") ?? HapticStrength.light.rawValue {
        didSet {
            UserDefaults.standard.set(hapticStrengthRaw, forKey: "hapticStrength")
        }
    }
    @Published public var workMinutes: Int = max(1, min(240, UserDefaults.standard.object(forKey: "pomoWork") as? Int ?? 25)) {
        didSet {
            let clamped = max(1, min(240, workMinutes))
            if workMinutes != clamped { workMinutes = clamped; return }
            UserDefaults.standard.set(workMinutes, forKey: "pomoWork")
            if !running && !isBreak { remaining = workMinutes * 60 }
        }
    }
    @Published public var breakMinutes: Int = max(1, min(90, UserDefaults.standard.object(forKey: "pomoBreak") as? Int ?? 5)) {
        didSet {
            let clamped = max(1, min(90, breakMinutes))
            if breakMinutes != clamped { breakMinutes = clamped; return }
            UserDefaults.standard.set(breakMinutes, forKey: "pomoBreak")
            if !running && isBreak { remaining = breakMinutes * 60 }
        }
    }
    @Published public var remaining: Int = 25 * 60
    private var timer: Timer?
    private var hapticAlertTimer: Timer?
    private var hapticPulseTicksRemaining: Int = 0

    public init() {
        remaining = workMinutes * 60
    }

    public var hapticStrength: HapticStrength {
        HapticStrength(rawValue: hapticStrengthRaw) ?? .light
    }

    public var totalSeconds: Int { max(1, (isBreak ? breakMinutes : workMinutes) * 60) }
    public var progress: Double { 1.0 - min(1.0, max(0.0, Double(remaining) / Double(totalSeconds))) }

    public var formatted: String {
        let hours = remaining / 3600
        let m = (remaining % 3600) / 60
        let s = remaining % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    public func applyCustomMinutes(_ minutes: Int, startImmediately: Bool = false) {
        let clamped = max(1, min(240, minutes))
        dismissAlert()
        pause()
        isBreak = false
        workMinutes = clamped
        remaining = clamped * 60
        if startImmediately {
            start()
        }
    }

    public func adjustRemaining(deltaSeconds: Int) {
        let next = max(10, min(240 * 60, remaining + deltaSeconds))
        remaining = next
    }

    public func toggle() {
        if alertRinging {
            dismissAlert()
            return
        }
        running ? pause() : start()
    }

    public func start() {
        guard !running else { return }
        dismissAlert()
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
        dismissAlert()
        pause()
        isBreak = false
        remaining = workMinutes * 60
    }

    public func dismissAlert() {
        alertRinging = false
        hapticPulseTicksRemaining = 0
        hapticAlertTimer?.invalidate()
        hapticAlertTimer = nil
    }

    public func triggerCompletionAlert(startHapticTimer: Bool = true) {
        alertRinging = true
        guard hapticStrength != .off else { return }
        hapticStrength.performTick()
        guard startHapticTimer else { return }
        hapticPulseTicksRemaining = 16
        hapticAlertTimer?.invalidate()
        hapticAlertTimer = Timer.scheduledTimer(withTimeInterval: 0.85, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            guard self.alertRinging, self.hapticPulseTicksRemaining > 0, self.hapticStrength != .off else {
                self.hapticAlertTimer?.invalidate()
                self.hapticAlertTimer = nil
                return
            }
            self.hapticPulseTicksRemaining -= 1
            self.hapticStrength.performTick()
        }
    }

    public func step() {
        guard running else { return }
        if remaining > 1 {
            remaining -= 1
        } else {
            isBreak.toggle()
            remaining = (isBreak ? breakMinutes : workMinutes) * 60
            triggerCompletionAlert(startHapticTimer: true)
            Notifier.send(
                isBreak ? "Помодоро завершён!" : "Перерыв окончен!",
                isBreak ? "Время отдохнуть \(breakMinutes) мин." : "Начинаем фокус-сессию \(workMinutes) мин."
            )
        }
    }
}

public struct DownloadStatus: Equatable {
    public let name: String
    public let fraction: Double?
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

    private var isScanningDownloads = false

    public func pollAsync(directory: URL? = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first) {
        guard let dir = directory, !isScanningDownloads else { return }
        isScanningDownloads = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let fm = FileManager.default
            let items = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.fileSizeKey, .totalFileAllocatedSizeKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )
            let inProgress = (items ?? []).filter { url in
                let lower = url.lastPathComponent.lowercased()
                return Self.tempSuffixes.contains { lower.hasSuffix($0) }
            }
            let firstItem = inProgress.first
            let progress: (Int64, Double?)? = firstItem.map { Self.inspectProgress(of: $0) }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isScanningDownloads = false
                if let item = firstItem, let (bytes, frac) = progress {
                    let cleanName = Self.cleanDownloadName(item.lastPathComponent)
                    let text = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
                    self.lastActiveName = cleanName
                    self.finishedClearAt = nil
                    let next = DownloadStatus(name: cleanName, fraction: frac, bytesText: text, finished: false)
                    if self.active != next { self.active = next }
                } else if let prev = self.lastActiveName {
                    self.lastActiveName = nil
                    self.finishedClearAt = Date().addingTimeInterval(6)
                    self.active = DownloadStatus(name: prev, fraction: 1.0, bytesText: "Готово", finished: true)
                } else if let clearAt = self.finishedClearAt, Date() >= clearAt {
                    self.finishedClearAt = nil
                    if self.active != nil { self.active = nil }
                }
            }
        }
    }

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
    @Published public var releaseSummary: String = ""
    @Published public var downloadURL: URL?
    @Published public var updateAvailable = false
    @Published public var checking = false
    @Published public var lastCheckedAt: Date?
    @Published public var manualFeedbackVisible = false
    @Published public var statusText = ""
    @Published public var installing = false
    @Published public var dismissedVersion: String {
        didSet { defaults.set(dismissedVersion, forKey: dismissedKey) }
    }

    public static let repo = "LookForExcuses/mynotch"
    public static let cdnManifestURLString = "https://mynotch.vercel.app/version.json"
    public static let cdnZipURLString = "https://mynotch.vercel.app/downloads/MyNotch.zip"

    private let defaults: UserDefaults
    private let lastNotifiedKey = "lastNotifiedUpdateVersion"
    private let dismissedKey = "dismissedUpdateVersion"
    private var feedbackDismissWorkItem: DispatchWorkItem?
    public var onBannerVisibilityChange: (() -> Void)?

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.dismissedVersion = defaults.string(forKey: "dismissedUpdateVersion") ?? ""
    }

    public var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? AppVersion.current
    }

    /// Должна ли гореть зелёная метка обновления на свёрнутых ушках выреза (только при реальном выходе новой версии или установке).
    public var shouldShowWingBadge: Bool {
        if installing { return true }
        guard updateAvailable, let latest = latestVersion else { return false }
        return latest != dismissedVersion
    }

    /// Должна ли показываться информационная плашка внутри раскрытого острова (проверка, актуальность, новая сборка или установка).
    public var shouldShowBanner: Bool {
        if installing || checking || manualFeedbackVisible { return true }
        return shouldShowWingBadge
    }

    public func dismissBannerForCurrentLatest() {
        feedbackDismissWorkItem?.cancel()
        if manualFeedbackVisible {
            manualFeedbackVisible = false
        }
        if updateAvailable, let latest = latestVersion {
            dismissedVersion = latest
        }
        onBannerVisibilityChange?()
    }

    private func scheduleManualFeedbackAutoHide(after seconds: TimeInterval = 7.0) {
        feedbackDismissWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            if !self.installing && !self.checking && !self.updateAvailable && self.manualFeedbackVisible {
                self.manualFeedbackVisible = false
                self.onBannerVisibilityChange?()
            }
        }
        feedbackDismissWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    /// Проверяет актуальность сборки в 1 клик: если вышла новая версия, сразу запускает автоматическое скачивание,
    /// локальную переподпись (`codesign`), замену `/Applications/MyNotch.app` и перезапуск.
    public func checkAndAutoInstallIfNewer() {
        check(userInitiated: true, isQuietNow: false, autoInstallIfNewer: true)
    }

    /// Проверяет выход свежего релиза на GitHub (с автоматическим резервом через Vercel CDN `version.json` без лимитов API).
    public func check(
        userInitiated: Bool = false,
        isQuietNow: Bool = false,
        autoInstallIfNewer: Bool = false
    ) {
        guard !installing && !checking else { return }
        if userInitiated {
            feedbackDismissWorkItem?.cancel()
            checking = true
            manualFeedbackVisible = true
            statusText = "Проверяю актуальность сборки…"
            onBannerVisibilityChange?()
        }
        guard let ghURL = URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest") else {
            checking = false
            return
        }
        var req = URLRequest(url: ghURL)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.timeoutInterval = 9
        URLSession.shared.dataTask(with: req) { [weak self] data, resp, err in
            guard let self = self else { return }
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if err == nil, (200..<300).contains(code), let data = data, let parsed = Self.parseReleaseDetailedJSON(data) {
                DispatchQueue.main.async {
                    self.finishCheck(
                        parsed: parsed,
                        userInitiated: userInitiated,
                        isQuietNow: isQuietNow,
                        autoInstallIfNewer: autoInstallIfNewer
                    )
                }
            } else {
                // Резервный канал через CDN version.json (защита от лимита 60 запросов/час у публичного GitHub API)
                self.fetchCDNVersionManifestFallback(
                    primaryError: err,
                    userInitiated: userInitiated,
                    isQuietNow: isQuietNow,
                    autoInstallIfNewer: autoInstallIfNewer
                )
            }
        }.resume()
    }

    private func fetchCDNVersionManifestFallback(
        primaryError: Error?,
        userInitiated: Bool,
        isQuietNow: Bool,
        autoInstallIfNewer: Bool
    ) {
        let ts = Int(Date().timeIntervalSince1970)
        guard let cdnURL = URL(string: "\(Self.cdnManifestURLString)?t=\(ts)") else {
            DispatchQueue.main.async {
                self.checking = false
                if userInitiated {
                    self.statusText = "Ошибка проверки: \(primaryError?.localizedDescription ?? "недоступен сервер")"
                    self.scheduleManualFeedbackAutoHide(after: 6.0)
                }
                self.onBannerVisibilityChange?()
            }
            return
        }
        var req = URLRequest(url: cdnURL)
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.timeoutInterval = 9
        URLSession.shared.dataTask(with: req) { [weak self] data, resp, err in
            DispatchQueue.main.async {
                guard let self = self else { return }
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if err == nil, (200..<300).contains(code), let data = data, let parsed = Self.parseReleaseDetailedJSON(data) {
                    self.finishCheck(
                        parsed: parsed,
                        userInitiated: userInitiated,
                        isQuietNow: isQuietNow,
                        autoInstallIfNewer: autoInstallIfNewer
                    )
                } else {
                    self.checking = false
                    if userInitiated {
                        let msg = (err ?? primaryError)?.localizedDescription ?? "сервер обновлений недоступен"
                        self.statusText = "Ошибка сети: \(msg)"
                        self.scheduleManualFeedbackAutoHide(after: 6.0)
                    }
                    self.onBannerVisibilityChange?()
                }
            }
        }.resume()
    }

    private func finishCheck(
        parsed: (tag: String, assetURL: URL?, summary: String),
        userInitiated: Bool,
        isQuietNow: Bool,
        autoInstallIfNewer: Bool
    ) {
        self.checking = false
        self.lastCheckedAt = Date()
        let foundNewer = self.applyDiscoveredRelease(
            tag: parsed.tag,
            assetURL: parsed.assetURL,
            summary: parsed.summary,
            localVersion: self.currentVersion,
            userInitiated: userInitiated,
            isQuietNow: isQuietNow,
            showHUD: { ver in
                SystemHUDService.shared.presentHUD(
                    SystemHUDOverlay(kind: .updateAvailable, level: 1.0, title: "Доступен \(ver)"),
                    duration: 5.5
                )
            },
            sendPush: { ver, sum in
                Notifier.sendUpdateAvailable(version: ver, summary: sum)
            }
        )
        if foundNewer && autoInstallIfNewer {
            self.installUpdate(force: false)
        } else if !foundNewer && userInitiated {
            self.manualFeedbackVisible = true
            SystemHUDService.shared.presentHUD(
                SystemHUDOverlay(kind: .updateAvailable, level: 1.0, title: "Актуально v\(self.currentVersion)"),
                duration: 2.8
            )
            self.scheduleManualFeedbackAutoHide(after: 7.0)
        }
        self.onBannerVisibilityChange?()
    }

    @discardableResult
    public func applyDiscoveredRelease(
        tag: String,
        assetURL: URL?,
        summary: String,
        localVersion: String,
        userInitiated: Bool = false,
        isQuietNow: Bool = false,
        showHUD: (String) -> Void = { _ in },
        sendPush: (String, String) -> Void = { _, _ in }
    ) -> Bool {
        self.latestVersion = tag
        self.downloadURL = assetURL
        self.releaseSummary = summary
        self.updateAvailable = AppVersion.isNewer(remote: tag, than: localVersion)

        if self.updateAvailable {
            if userInitiated {
                // Если пользователь сам нажал «Проверить обновления», снова показываем баннер даже если он его скрывал
                if self.dismissedVersion == tag {
                    self.dismissedVersion = ""
                }
            }
            self.statusText = summary.isEmpty
                ? "Доступна версия \(tag) (сейчас v\(localVersion))"
                : "Доступна версия \(tag): \(summary)"

            let prevNotified = self.defaults.string(forKey: self.lastNotifiedKey)
            if prevNotified != tag {
                showHUD(tag)
                if !isQuietNow {
                    self.defaults.set(tag, forKey: self.lastNotifiedKey)
                    sendPush(tag, summary)
                }
            }
        } else if userInitiated {
            self.statusText = "Установлена актуальная сборка v\(localVersion)"
        }
        return self.updateAvailable
    }

    public static func extractReleaseSummary(name: String?, body: String?) -> String {
        if let rawBody = body {
            for rawLine in rawBody.split(separator: "\n") {
                var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                if line.isEmpty || line.hasPrefix("#") { continue }
                if line.hasPrefix("- ") || line.hasPrefix("* ") {
                    line = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                }
                let cleaned = line
                    .replacingOccurrences(of: "**", with: "")
                    .replacingOccurrences(of: "`", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if cleaned.count >= 6 {
                    if let colon = cleaned.firstIndex(of: ":"), cleaned.distance(from: cleaned.startIndex, to: colon) <= 58 {
                        return String(cleaned[..<colon]).trimmingCharacters(in: .whitespaces)
                    }
                    return cleaned.count > 84 ? (String(cleaned.prefix(83)) + "…") : cleaned
                }
            }
        }
        if let rawName = name?.trimmingCharacters(in: .whitespacesAndNewlines), !rawName.isEmpty {
            if let colon = rawName.firstIndex(of: ":") {
                let after = rawName[rawName.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                if !after.isEmpty { return after }
            }
            return rawName
        }
        return ""
    }

    public static func parseReleaseDetailedJSON(_ data: Data) -> (tag: String, assetURL: URL?, summary: String)? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let rawTag = (obj["tag_name"] as? String) ?? (obj["version"] as? String)
        guard let tag = rawTag?.trimmingCharacters(in: .whitespacesAndNewlines), !tag.isEmpty else { return nil }
        var zipURL: URL?
        if let directZip = obj["zip_url"] as? String, let u = URL(string: directZip) {
            zipURL = u
        } else if let assets = obj["assets"] as? [[String: Any]] {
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
        let explicitSummary = (obj["summary"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let summary = !explicitSummary.isEmpty
            ? explicitSummary
            : extractReleaseSummary(name: obj["name"] as? String, body: obj["body"] as? String)
        return (tag, zipURL, summary)
    }

    public static func parseReleaseJSON(_ data: Data) -> (tag: String, assetURL: URL?)? {
        guard let detailed = parseReleaseDetailedJSON(data) else { return nil }
        return (detailed.tag, detailed.assetURL)
    }

    /// Скачивает свежий пакет приложения, снимает карантин, локально переподписывает бандл (`codesign --force --deep --sign -`),
    /// помещает его в `/Applications/MyNotch.app` и автоматически перезапускает приложение.
    public func installUpdate(force: Bool = false) {
        guard !installing else { return }
        feedbackDismissWorkItem?.cancel()
        checking = false
        installing = true
        manualFeedbackVisible = true
        statusText = force ? "Скачиваю и пересобираю актуальный пакет…" : "Скачиваю свежую сборку…"
        onBannerVisibilityChange?()

        let ts = Int(Date().timeIntervalSince1970)
        let ghReleaseZip = URL(string: "https://github.com/\(Self.repo)/releases/latest/download/MyNotch.zip")!
        let cdnDirectZip = URL(string: "\(Self.cdnZipURLString)?t=\(ts)") ?? ghReleaseZip
        let verQuery = (latestVersion ?? currentVersion).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let srcTag = force ? "updater_rebuild" : "updater"
        let trackedURL = URL(string: "https://mynotch.vercel.app/api/download?src=\(srcTag)&v=\(verQuery)&t=\(ts)") ?? cdnDirectZip
        let candidates: [URL] = {
            var urls: [URL] = [trackedURL, cdnDirectZip]
            if let custom = downloadURL, !urls.contains(custom) {
                urls.append(custom)
            }
            if !urls.contains(ghReleaseZip) {
                urls.append(ghReleaseZip)
            }
            return urls
        }()

        downloadArchiveChain(candidates: candidates, index: 0, lastError: nil) { [weak self] tmpFile, err in
            guard let self = self else { return }
            if let err = err {
                DispatchQueue.main.async {
                    self.installing = false
                    self.statusText = "Ошибка скачивания: \(err.localizedDescription)"
                    self.scheduleManualFeedbackAutoHide(after: 7.0)
                    self.onBannerVisibilityChange?()
                }
                return
            }
            guard let tmpFile = tmpFile else {
                DispatchQueue.main.async {
                    self.installing = false
                    self.statusText = "Не удалось получить архив обновления"
                    self.scheduleManualFeedbackAutoHide(after: 7.0)
                    self.onBannerVisibilityChange?()
                }
                return
            }
            self.extractReplaceAndRelaunch(downloadedZip: tmpFile)
        }
    }

    private func downloadArchiveChain(
        candidates: [URL],
        index: Int,
        lastError: Error?,
        completion: @escaping (URL?, Error?) -> Void
    ) {
        guard index < candidates.count else {
            completion(nil, lastError)
            return
        }
        var req = URLRequest(url: candidates[index])
        req.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        req.timeoutInterval = 25
        URLSession.shared.downloadTask(with: req) { [weak self] tmpFile, resp, err in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
            if let tmpFile = tmpFile, err == nil, (200..<400).contains(code) {
                let safeTmp = FileManager.default.temporaryDirectory
                    .appendingPathComponent("mynotch-dl-\(UUID().uuidString).zip")
                do {
                    try FileManager.default.moveItem(at: tmpFile, to: safeTmp)
                    let size = (try? FileManager.default.attributesOfItem(atPath: safeTmp.path)[.size] as? Int) ?? 0
                    if size > 50_000 {
                        completion(safeTmp, nil)
                        return
                    }
                    try? FileManager.default.removeItem(at: safeTmp)
                } catch {}
            }
            self?.downloadArchiveChain(
                candidates: candidates,
                index: index + 1,
                lastError: err ?? lastError,
                completion: completion
            )
        }.resume()
    }

    private func extractReplaceAndRelaunch(downloadedZip: URL) {
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("mynotch-update-\(UUID().uuidString)")
        do {
            try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
            let zipPath = workDir.appendingPathComponent("MyNotch.zip")
            try fm.moveItem(at: downloadedZip, to: zipPath)

            let ditto = Process()
            ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            ditto.arguments = ["-x", "-k", zipPath.path, workDir.path]
            try ditto.run()
            ditto.waitUntilExit()

            let newApp = workDir.appendingPathComponent("MyNotch.app")
            let newExec = newApp.appendingPathComponent("Contents/MacOS/MyNotch")
            guard fm.fileExists(atPath: newExec.path) else {
                throw NSError(domain: "Updater", code: 2, userInfo: [NSLocalizedDescriptionKey: "В архиве не найден MyNotch.app"])
            }
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: newExec.path)

            // Если старая версия была открыта из Загрузок / .dmg / карантина AppTranslocation, сразу переносим в /Applications
            let currentBundle = Bundle.main.bundleURL
            let currentLoc = AppInstallService.classifyBundlePath(currentBundle.path)
            let destApp: URL
            if currentBundle.pathExtension == "app",
               !currentLoc.needsMoveToApplications,
               fm.isWritableFile(atPath: currentBundle.deletingLastPathComponent().path) {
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

            // Локальная ad-hoc переподпись бандла на Mac пользователя для чистого запуска без блокировок Gatekeeper
            DispatchQueue.main.async {
                self.statusText = "Переподписываю и устанавливаю сборку…"
            }
            let codesign = Process()
            codesign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
            codesign.arguments = ["--force", "--deep", "--sign", "-", newApp.path]
            try? codesign.run()
            codesign.waitUntilExit()

            if fm.fileExists(atPath: destApp.path) {
                _ = try fm.replaceItemAt(destApp, withItemAt: newApp)
            } else {
                try fm.moveItem(at: newApp, to: destApp)
            }
            try? fm.removeItem(at: workDir)

            DispatchQueue.main.async {
                self.statusText = "Перезапуск обновлённой сборки…"
                let relaunch = Process()
                relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
                let escapedPath = destApp.path.replacingOccurrences(of: "'", with: "'\\''")
                relaunch.arguments = ["-c", "sleep 0.55; open '\(escapedPath)'"]
                try? relaunch.run()
                NSApp.terminate(nil)
            }
        } catch {
            try? fm.removeItem(at: downloadedZip)
            try? fm.removeItem(at: workDir)
            DispatchQueue.main.async {
                self.installing = false
                self.statusText = "Ошибка установки: \(error.localizedDescription)"
                self.scheduleManualFeedbackAutoHide(after: 7.0)
                self.onBannerVisibilityChange?()
            }
        }
    }
}

// MARK: - Launch at Login & Reboot-Safe /Applications Self-Installer

/// Тип расположения запущенного `.app`-бандла: помогает обнаружить запуск из `.dmg`, карантина AppTranslocation или `~/Downloads`, которые пропадают после перезагрузки Mac.
public enum AppInstallLocationKind: String, Equatable {
    case applications
    case diskImage
    case translocated
    case downloadsOrTemp
    case developmentOrCustom

    public var needsMoveToApplications: Bool {
        switch self {
        case .diskImage, .translocated, .downloadsOrTemp:
            return true
        case .applications, .developmentOrCustom:
            return false
        }
    }

    public var warningBannerText: String {
        switch self {
        case .diskImage:
            return "Запущено из образа .dmg (пропадёт после перезагрузки) · Перенести в Программы"
        case .translocated:
            return "Временная папка карантина macOS · Перенести в Программы в 1 клик"
        case .downloadsOrTemp:
            return "Запущено из Загрузок · Перенести в Программы, чтобы не пропало"
        case .applications, .developmentOrCustom:
            return ""
        }
    }
}

/// Надёжный автозапуск MyNotch при входе в систему (LaunchAgent в `~/Library/LaunchAgents` + `SMAppService`), работающий даже с ad-hoc подписью без платного сертификата Apple.
public final class LaunchAtLoginService: ObservableObject {
    public static let shared = LaunchAtLoginService()
    public static let agentLabel = "io.github.lookforexcuses.mynotch"

    @Published public private(set) var enabled: Bool = false

    public let plistURL: URL
    private let defaults: UserDefaults
    private let allowSMAppService: Bool
    private let configuredKey = "launchAtLoginConfigured"
    private let enabledKey = "launchAtLoginEnabled"

    public static var defaultPlistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(agentLabel).plist")
    }

    public init(
        plistURL: URL = LaunchAtLoginService.defaultPlistURL,
        defaults: UserDefaults = .standard,
        allowSMAppService: Bool = true
    ) {
        self.plistURL = plistURL
        self.defaults = defaults
        self.allowSMAppService = allowSMAppService
        self.enabled = Self.computeIsEnabled(plistURL: plistURL, defaults: defaults, allowSMAppService: allowSMAppService)
    }

    private static func computeIsEnabled(plistURL: URL, defaults: UserDefaults, allowSMAppService: Bool) -> Bool {
        if allowSMAppService, Bundle.main.bundleURL.pathExtension == "app" {
            let st = SMAppService.mainApp.status
            if st == .enabled {
                return true
            }
        }
        if FileManager.default.fileExists(atPath: plistURL.path) {
            return true
        }
        return false
    }

    public func refreshStatus() {
        let next = Self.computeIsEnabled(plistURL: plistURL, defaults: defaults, allowSMAppService: allowSMAppService)
        if enabled != next {
            enabled = next
        }
    }

    public static func buildLaunchAgentPlistData(appBundlePath: String) throws -> Data {
        let dict: [String: Any] = [
            "Label": agentLabel,
            "ProgramArguments": ["/usr/bin/open", "-a", appBundlePath],
            "RunAtLoad": true,
            "KeepAlive": false,
            "ProcessType": "Interactive",
        ]
        return try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
    }

    public static func preferredTargetAppPath(explicitPath: String? = nil) -> String {
        if let explicitPath = explicitPath, !explicitPath.isEmpty {
            return explicitPath
        }
        let fm = FileManager.default
        if fm.fileExists(atPath: "/Applications/MyNotch.app") {
            return "/Applications/MyNotch.app"
        }
        let userApp = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications/MyNotch.app").path
        if fm.fileExists(atPath: userApp) {
            return userApp
        }
        return Bundle.main.bundleURL.path
    }

    @discardableResult
    public func setEnabled(_ on: Bool, appBundlePath: String? = nil) -> Bool {
        let fm = FileManager.default
        if on {
            let targetApp = Self.preferredTargetAppPath(explicitPath: appBundlePath)
            var succeeded = false

            // 1. Основной системный механизм macOS 13+ (SMAppService): не требует TCC-доступа к ~/Library/LaunchAgents
            if allowSMAppService,
               Bundle.main.bundleURL.pathExtension == "app",
               AppInstallService.classifyBundlePath(targetApp) == .applications {
                do {
                    if SMAppService.mainApp.status != .enabled {
                        try SMAppService.mainApp.register()
                    }
                    let st = SMAppService.mainApp.status
                    if st == .enabled || st == .requiresApproval {
                        succeeded = true
                    }
                } catch {}
            }

            // 2. Резервный LaunchAgent plist (для сред без SMAppService и модульных тестов)
            if !succeeded {
                do {
                    try fm.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                    let data = try Self.buildLaunchAgentPlistData(appBundlePath: targetApp)
                    try data.write(to: plistURL, options: .atomic)
                    succeeded = true
                } catch {}
            }

            if succeeded {
                defaults.set(true, forKey: configuredKey)
                defaults.set(true, forKey: enabledKey)
                enabled = true
                return true
            }
            refreshStatus()
            return false
        } else {
            defaults.set(true, forKey: configuredKey)
            defaults.set(false, forKey: enabledKey)
            try? fm.removeItem(at: plistURL)
            if allowSMAppService, Bundle.main.bundleURL.pathExtension == "app" {
                try? SMAppService.mainApp.unregister()
            }
            enabled = false
            return true
        }
    }

    /// Автоматически включает запуск при входе в систему при первой установке в `/Applications`, чтобы остров не пропадал после перезагрузки Mac.
    /// Если пользователь сам выключил тумблер в настройках (`launchAtLoginConfigured == true && launchAtLoginEnabled == false`), его выбор сохраняется навсегда.
    public func configureDefaultOnFirstInstallIfNeeded(bundlePath: String = Bundle.main.bundleURL.path) {
        let loc = AppInstallService.classifyBundlePath(bundlePath)
        guard loc == .applications else {
            refreshStatus()
            return
        }
        let currentlyEnabled = Self.computeIsEnabled(plistURL: plistURL, defaults: defaults, allowSMAppService: allowSMAppService)
        if defaults.object(forKey: configuredKey) == nil {
            _ = setEnabled(true, appBundlePath: bundlePath)
        } else if defaults.bool(forKey: enabledKey) && !currentlyEnabled {
            _ = setEnabled(true, appBundlePath: bundlePath)
        } else {
            refreshStatus()
        }
    }
}

/// Проверяет, откуда запущен `MyNotch.app`, и в 1 клик переносит его из `Загрузок`, `.dmg` или карантина `AppTranslocation` в `/Applications/MyNotch.app`.
public final class AppInstallService: ObservableObject {
    public static let shared = AppInstallService()

    @Published public private(set) var locationKind: AppInstallLocationKind
    @Published public var bannerDismissed: Bool = false
    @Published public var statusMessage: String = ""

    public init(bundlePath: String = Bundle.main.bundleURL.path) {
        self.locationKind = Self.classifyBundlePath(bundlePath)
    }

    public var shouldShowMoveBanner: Bool {
        locationKind.needsMoveToApplications && !bannerDismissed
    }

    public static func classifyBundlePath(
        _ rawPath: String,
        homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> AppInstallLocationKind {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix(".app") else {
            return .developmentOrCustom
        }
        let std = (trimmed as NSString).standardizingPath
        let cleanHome = (homeDirectory as NSString).standardizingPath

        if std.hasPrefix("/Applications/") || std.hasPrefix("\(cleanHome)/Applications/") {
            return .applications
        }
        if std.contains("/AppTranslocation/") || std.hasPrefix("/private/var/folders/") || std.hasPrefix("/var/folders/") {
            return .translocated
        }
        if std.hasPrefix("/Volumes/") {
            return .diskImage
        }
        if std.hasPrefix("\(cleanHome)/Downloads/") ||
            std.hasPrefix("\(cleanHome)/Desktop/") ||
            std.hasPrefix("/tmp/") ||
            std.hasPrefix("/private/tmp/") {
            return .downloadsOrTemp
        }
        return .developmentOrCustom
    }

    public static func preferredApplicationsDestination(
        isSystemApplicationsWritable: Bool = FileManager.default.isWritableFile(atPath: "/Applications"),
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        if isSystemApplicationsWritable {
            return URL(fileURLWithPath: "/Applications/MyNotch.app")
        }
        return homeDirectory.appendingPathComponent("Applications/MyNotch.app")
    }

    @discardableResult
    public func installToApplicationsAndRelaunch(sourceBundleURL: URL = Bundle.main.bundleURL) -> Bool {
        guard sourceBundleURL.pathExtension == "app" else { return false }
        let fm = FileManager.default
        let destURL = Self.preferredApplicationsDestination()
        do {
            try fm.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let stagingURL = fm.temporaryDirectory.appendingPathComponent("mynotch-install-\(UUID().uuidString).app")
            try? fm.removeItem(at: stagingURL)
            try fm.copyItem(at: sourceBundleURL, to: stagingURL)

            let xattr = Process()
            xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
            xattr.arguments = ["-dr", "com.apple.quarantine", stagingURL.path]
            try? xattr.run()
            xattr.waitUntilExit()

            let execPath = stagingURL.appendingPathComponent("Contents/MacOS/MyNotch").path
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: execPath)

            if fm.fileExists(atPath: destURL.path) {
                _ = try fm.replaceItemAt(destURL, withItemAt: stagingURL)
            } else {
                try fm.moveItem(at: stagingURL, to: destURL)
            }

            _ = LaunchAtLoginService.shared.setEnabled(true, appBundlePath: destURL.path)
            statusMessage = "Установлено в \(destURL.path). Перезапуск…"

            let relaunch = Process()
            relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
            let escaped = destURL.path.replacingOccurrences(of: "'", with: "'\\''")
            relaunch.arguments = ["-c", "sleep 0.45; open '\(escaped)'"]
            try? relaunch.run()
            NSApp.terminate(nil)
            return true
        } catch {
            statusMessage = "Не удалось перенести в Программы: \(error.localizedDescription)"
            return false
        }
    }
}

// MARK: - Fullscreen & Game Auto-Hide Detector

/// Определяет запуск игр (App Store / Steam / Wine / CrossOver / Whisky / Game Mode) и полноэкранных приложений на целевом экране,
/// чтобы автоматически прятать динамический остров во время игры или просмотра полноэкранного видео.
public final class FullscreenGameDetector: ObservableObject {
    public static let shared = FullscreenGameDetector()

    @Published public private(set) var isFullscreenOrGameActive: Bool = false
    @Published public private(set) var activeReason: String = ""

    public var onStateChanged: ((Bool) -> Void)?

    private var bundleInfoCache: [String: (category: String?, gameMode: Bool)] = [:]
    private var started = false
    private weak var targetScreenProviderObj: AnyObject?
    private var screenProvider: (() -> NSScreen?)?

    private static let ignoredSystemBundleIDs: Set<String> = [
        "io.github.lookforexcuses.mynotch",
        "com.apple.finder",
        "com.apple.dock",
        "com.apple.loginwindow",
        "com.apple.systemuiserver",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.Spotlight",
    ]

    private static let ignoredWindowOwners: Set<String> = [
        "Window Server",
        "Dock",
        "Control Center",
        "Notification Center",
        "SystemUIServer",
        "Spotlight",
        "Wallpaper",
        "MyNotch",
        "Snowtop",
        "Screenshot",
        "BetterDisplay",
    ]

    private static let knownGameBundlePrefixes: [String] = [
        "com.riotgames.",
        "com.blizzard.",
        "com.valvesoftware.dota",
        "com.valvesoftware.csgo",
        "com.larian.",
        "com.epicgames.ue",
        "com.mihoyo.",
        "com.cognosphere.",
        "org.libretro.retroarch",
        "org.openemu.",
        "net.rpcs3",
        "org.dolphin-emu.",
        "org.prismlauncher.",
        "com.mojang.minecraft",
        "com.nvidia.gfnpc",
        "com.wargaming.",
        "com.gaijinent.",
    ]

    private static let knownGameRuntimeTokens: [String] = [
        "/steamapps/common/",
        "wine64-preloader",
        "wine-preloader",
        "gameportingtoolkit",
        "/whisky/",
        "/crossover",
        "retroarch.app",
        "openemu.app",
        "ryujinx.app",
        "rpcs3.app",
        "pcsx2.app",
        "dolphin.app",
        "prismlauncher.app",
        "lunar client.app",
        "geforcenow.app",
    ]

    public init() {}

    /// Чистая детерминированная проверка: является ли активное приложение игрой (включая оконные и безрамочные игры Steam / App Store / Wine).
    public static func isRecognizedGameApp(
        bundleID: String?,
        appName: String? = nil,
        categoryType: String?,
        supportsGameMode: Bool,
        executableOrBundlePath: String?
    ) -> Bool {
        let lowerID = (bundleID ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !lowerID.isEmpty && ignoredSystemBundleIDs.contains(where: { $0.lowercased() == lowerID }) {
            return false
        }

        let lowerPath = (executableOrBundlePath ?? "").lowercased()

        // Сам магазин/клиент Steam (не запущенная игра из steamapps/common) не скрывает остров на рабочем столе
        if lowerID == "com.valvesoftware.steam" && !lowerPath.contains("/steamapps/common/") {
            return false
        }

        if supportsGameMode {
            return true
        }

        if let cat = categoryType?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           cat.hasPrefix("public.app-category.") && cat.contains("game") {
            return true
        }

        if !lowerID.isEmpty, knownGameBundlePrefixes.contains(where: { lowerID.hasPrefix($0) }) {
            return true
        }

        if !lowerPath.isEmpty, knownGameRuntimeTokens.contains(where: { lowerPath.contains($0) }) {
            return true
        }

        if let lowerName = appName?.lowercased(),
           (lowerName.contains("wine64-preloader") || lowerName == "geforce now") {
            return true
        }

        return false
    }

    /// Переводит `NSScreen.frame` (координаты AppKit снизу вверх) в глобальные координаты Quartz / `CGWindowList` (сверху вниз).
    public static func cgRectForScreen(screenFrame: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: screenFrame.origin.x,
            y: primaryScreenHeight - screenFrame.maxY,
            width: screenFrame.size.width,
            height: screenFrame.size.height
        )
    }

    /// Проверяет, перекрывает ли активное приложение весь целевой экран (безрамочная игра, полноэкранное видео или Fullscreen Space).
    /// Обычные развёрнутые окна на рабочем столе начинаются ниже строки меню (`Y >= 24..38`) и никогда не дают ложного срабатывания.
    public static func hasFullscreenWindowOnScreen(
        windowList: [[String: Any]],
        frontmostPID: Int32,
        cgScreenRect: CGRect
    ) -> Bool {
        guard frontmostPID > 0, cgScreenRect.width > 100, cgScreenRect.height > 100 else {
            return false
        }
        for w in windowList {
            let pid = (w[kCGWindowOwnerPID as String] as? Int32) ?? 0
            guard pid == frontmostPID else { continue }
            let owner = (w[kCGWindowOwnerName as String] as? String) ?? ""
            if ignoredWindowOwners.contains(owner) || owner == "Finder" { continue }
            let layer = (w[kCGWindowLayer as String] as? Int) ?? -1
            guard layer >= 0 && layer < 24 else { continue }
            let alpha = (w[kCGWindowAlpha as String] as? Double) ?? 1.0
            guard alpha > 0.05 else { continue }
            guard let b = w[kCGWindowBounds as String] as? [String: Any] else { continue }
            let bx = (b["X"] as? CGFloat) ?? CGFloat((b["X"] as? Double) ?? 0)
            let by = (b["Y"] as? CGFloat) ?? CGFloat((b["Y"] as? Double) ?? 0)
            let bw = (b["Width"] as? CGFloat) ?? CGFloat((b["Width"] as? Double) ?? 0)
            let bh = (b["Height"] as? CGFloat) ?? CGFloat((b["Height"] as? Double) ?? 0)

            let coversTop = by <= cgScreenRect.minY + 3.0
            let coversLeft = bx <= cgScreenRect.minX + 3.0
            let coversWidth = bw >= cgScreenRect.width - 4.0
            let coversHeight = bh >= cgScreenRect.height - 4.0
            if coversTop && coversLeft && coversWidth && coversHeight {
                return true
            }
        }
        return false
    }

    public static func evaluateEnvironment(
        frontmostBundleID: String?,
        frontmostName: String?,
        frontmostPID: Int32,
        categoryType: String?,
        supportsGameMode: Bool,
        executableOrBundlePath: String?,
        displayCaptured: Bool,
        windowList: [[String: Any]],
        cgScreenRect: CGRect
    ) -> (active: Bool, reason: String) {
        let label = (frontmostName?.isEmpty == false ? frontmostName! : (frontmostBundleID ?? "Приложение"))
        if isRecognizedGameApp(
            bundleID: frontmostBundleID,
            appName: frontmostName,
            categoryType: categoryType,
            supportsGameMode: supportsGameMode,
            executableOrBundlePath: executableOrBundlePath
        ) {
            return (true, "Игра: \(label)")
        }
        if displayCaptured {
            return (true, "Захват экрана: \(label)")
        }
        if hasFullscreenWindowOnScreen(windowList: windowList, frontmostPID: frontmostPID, cgScreenRect: cgScreenRect) {
            return (true, "Полный экран: \(label)")
        }
        return (false, "")
    }

    public func start(screenProvider: @escaping () -> NSScreen?) {
        self.screenProvider = screenProvider
        guard !started else {
            refreshNow()
            return
        }
        started = true
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refreshNow()
        }
        ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.refreshNow()
        }
        refreshNow()
    }

    private func cachedBundleMetadata(for app: NSRunningApplication) -> (category: String?, gameMode: Bool, path: String?) {
        let bundleURL = app.bundleURL
        let execPath = app.executableURL?.path ?? bundleURL?.path
        guard let url = bundleURL else {
            return (nil, false, execPath)
        }
        let key = url.path
        if let hit = bundleInfoCache[key] {
            return (hit.category, hit.gameMode, execPath)
        }
        let dict = Bundle(url: url)?.infoDictionary
        let cat = dict?["LSApplicationCategoryType"] as? String
        let gm = (dict?["GCSupportsGameMode"] as? Bool == true) || (dict?["LSSupportsGameMode"] as? Bool == true)
        bundleInfoCache[key] = (cat, gm)
        return (cat, gm, execPath)
    }

    public func refreshNow() {
        guard let screen = screenProvider?() ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let primaryH = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let cgScreen = Self.cgRectForScreen(screenFrame: screen.frame, primaryScreenHeight: primaryH)

        let front = NSWorkspace.shared.frontmostApplication
        let frontPID = front?.processIdentifier ?? 0
        let meta: (category: String?, gameMode: Bool, path: String?) = front.map { cachedBundleMetadata(for: $0) } ?? (nil, false, nil)
        let winList = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        let shieldLevel = Int(CGShieldingWindowLevel())
        let displayCaptured = winList.contains { w in
            let pid = (w[kCGWindowOwnerPID as String] as? Int32) ?? 0
            let layer = (w[kCGWindowLayer as String] as? Int) ?? 0
            return pid == frontPID && frontPID > 0 && layer >= shieldLevel
        }

        let result = Self.evaluateEnvironment(
            frontmostBundleID: front?.bundleIdentifier,
            frontmostName: front?.localizedName,
            frontmostPID: frontPID,
            categoryType: meta.category,
            supportsGameMode: meta.gameMode,
            executableOrBundlePath: meta.path,
            displayCaptured: displayCaptured,
            windowList: winList,
            cgScreenRect: cgScreen
        )

        if result.active != isFullscreenOrGameActive || result.reason != activeReason {
            isFullscreenOrGameActive = result.active
            activeReason = result.reason
            onStateChanged?(result.active)
        }
    }
}
