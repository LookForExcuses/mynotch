import Foundation
import SwiftUI
import AppKit
import IOKit.ps

public final class Model: ObservableObject {
    public static let wingWidth: CGFloat = 52
    public static let hudWingWidth: CGFloat = 76
    public static let topFillet: CGFloat = 6

    public let ud: UserDefaults
    public let subsURL: URL
    public let logURL: URL

    @Published public var expanded = false {
        didSet {
            if !expanded {
                if !activeInlineDrawer.isEmpty { activeInlineDrawer = "" }
                if !hoveredControlID.isEmpty { hoveredControlID = "" }
                NSCursor.arrow.set()
                if summonedByButton { summonedByButton = false }
                CameraMirrorService.shared.stopMirror()
            }
            if oldValue != expanded {
                onChange?()
                onVisibilityChange?()
            }
        }
    }
    @Published public var hoveredControlID: String = ""
    @Published public var hover = false { didSet { refresh() } }
    @Published public var dragHover = false {
        didSet {
            if dragHover {
                if clipboardOn && activeInlineDrawer != "tray" {
                    activeInlineDrawer = "clipboard"
                } else if fileTrayOn {
                    activeInlineDrawer = "tray"
                }
            }
            refresh()
        }
    }
    @Published public var pinned: Bool { didSet { ud.set(pinned, forKey: "pinned"); refresh() } }
    @Published public var width: Double { didSet { ud.set(width, forKey: "width"); onChange?() } }
    @Published public var height: Double { didSet { ud.set(height, forKey: "height"); onChange?() } }
    @Published public var resizing = false
    @Published public var hotkeyOpenHold = false { didSet { refresh() } }
    @Published public var activeInlineDrawer: String = "" {
        didSet {
            if oldValue == "mirror" && activeInlineDrawer != "mirror" {
                CameraMirrorService.shared.stopMirror()
            }
            if activeInlineDrawer == "mirror" {
                CameraMirrorService.shared.startMirror()
            }
            if activeInlineDrawer == "launcher" {
                QuickLauncherService.shared.prepareOnOpen()
            }
            if activeInlineDrawer == "processes" {
                ProcessMonitorService.shared.refresh()
            }
            if activeInlineDrawer == "windows" {
                _ = WindowManagerService.shared.refreshTrustStatus()
            }
            if activeInlineDrawer.isEmpty && hotkeyOpenHold {
                hotkeyOpenHold = false
            }
            if oldValue != activeInlineDrawer { onChange?() }
        }
    }
    @Published public var customPomoInput: String = "45"

    // Виджеты и оформление
    @Published public var showWings: Bool { didSet { ud.set(showWings, forKey: "showWings"); syncAudioTap(); onChange?() } }
    @Published public var autoTintWaveform: Bool { didSet { ud.set(autoTintWaveform, forKey: "autoTintWaveform") } }
    @Published public var showEQ: Bool { didSet { ud.set(showEQ, forKey: "showEQ"); syncAudioTap() } }
    @Published public var eqStyleRaw: String { didSet { ud.set(eqStyleRaw, forKey: "eqStyle") } }
    @Published public var batteryStyleRaw: String { didSet { ud.set(batteryStyleRaw, forKey: "batteryStyle"); onChange?() } }
    @Published public var topInset: Double { didSet { ud.set(topInset, forKey: "topInset"); onChange?() } }
    @Published public var uiScale: Double { didSet { ud.set(uiScale, forKey: "uiScale"); onChange?() } }
    @Published public var showQuotas: Bool { didSet { ud.set(showQuotas, forKey: "showQuotas") } }
    @Published public var showBattery: Bool { didSet { ud.set(showBattery, forKey: "showBattery") } }
    @Published public var showClock: Bool { didSet { ud.set(showClock, forKey: "showClock") } }
    @Published public var showPomodoro: Bool { didSet { ud.set(showPomodoro, forKey: "showPomodoro") } }
    @Published public var showDownloads: Bool { didSet { ud.set(showDownloads, forKey: "showDownloads") } }
    @Published public var themeRaw: String { didSet { ud.set(themeRaw, forKey: "theme"); onChange?() } }
    @Published public var accent: String { didSet { ud.set(accent, forKey: "accent"); onChange?() } }
    @Published public var settingsPreviewActive: Bool = false {
        didSet {
            if oldValue != settingsPreviewActive {
                refresh()
                onVisibilityChange?()
            }
        }
    }
    @Published public var monitor: Int { didSet { ud.set(monitor, forKey: "monitor"); onScreenChange?() } }
    @Published public var hotKeyRaw: String { didSet { ud.set(hotKeyRaw, forKey: "hotKey"); onHotKeyChange?() } }

    // Новые рабочие инструменты v0.8.0
    @Published public var hudOn: Bool { didSet { ud.set(hudOn, forKey: "hudOn"); onChange?() } }
    @Published public var lowBatteryAlertsOn: Bool { didSet { ud.set(lowBatteryAlertsOn, forKey: "lowBatteryAlertsOn") } }
    @Published public var fileTrayOn: Bool { didSet { ud.set(fileTrayOn, forKey: "fileTrayOn") } }
    @Published public var clipboardOn: Bool { didSet { ud.set(clipboardOn, forKey: "clipboardOn") } }
    @Published public var mirrorOn: Bool { didSet { ud.set(mirrorOn, forKey: "mirrorOn") } }
    @Published public var agentStatusOn: Bool { didSet { ud.set(agentStatusOn, forKey: "agentStatusOn") } }
    @Published public var localServersOn: Bool {
        didSet {
            ud.set(localServersOn, forKey: "localServersOn")
            if timersActive {
                if localServersOn { LocalServersService.shared.start() } else { LocalServersService.shared.stop() }
            }
        }
    }

    // Замена Raycast и Rectangle v0.9.0
    @Published public var launcherOn: Bool { didSet { ud.set(launcherOn, forKey: "launcherOn") } }
    @Published public var launcherHotKeyOn: Bool { didSet { ud.set(launcherHotKeyOn, forKey: "launcherHotKeyOn"); onHotKeyChange?() } }
    @Published public var clipboardHotKeyOn: Bool { didSet { ud.set(clipboardHotKeyOn, forKey: "clipboardHotKeyOn"); onHotKeyChange?() } }
    @Published public var windowManagerOn: Bool { didSet { ud.set(windowManagerOn, forKey: "windowManagerOn") } }
    @Published public var windowHotKeysOn: Bool { didSet { ud.set(windowHotKeysOn, forKey: "windowHotKeysOn"); onHotKeyChange?() } }
    @Published public var systemCommandsOn: Bool { didSet { ud.set(systemCommandsOn, forKey: "systemCommandsOn") } }
    @Published public var processManagerOn: Bool { didSet { ud.set(processManagerOn, forKey: "processManagerOn") } }

    // Бюджет и уведомления
    @Published public var budget: Double { didSet { ud.set(budget, forKey: "budget") } }
    @Published public var budgetCurrency: String { didSet { ud.set(budgetCurrency, forKey: "budgetCur") } }
    @Published public var convertCurrencies: Bool { didSet { ud.set(convertCurrencies, forKey: "convertCur") } }
    @Published public var notifyEnabled: Bool { didSet { ud.set(notifyEnabled, forKey: "notifyEnabled") } }
    @Published public var quietEnabled: Bool { didSet { ud.set(quietEnabled, forKey: "quietEnabled"); onPetsChange?() } }
    @Published public var quietFrom: Int { didSet { ud.set(quietFrom, forKey: "quietFrom"); onPetsChange?() } }
    @Published public var quietTo: Int { didSet { ud.set(quietTo, forKey: "quietTo"); onPetsChange?() } }

    // Сервисы
    @Published public var calendarOn: Bool {
        didSet {
            ud.set(calendarOn, forKey: "calendarOn")
            if timersActive {
                if calendarOn { CalendarService.shared.enable(activateAppForPrompt: true) } else { CalendarService.shared.stop() }
            }
        }
    }
    @Published public var devicesOn: Bool {
        didSet {
            ud.set(devicesOn, forKey: "devicesOn")
            if timersActive {
                if devicesOn { DevicesService.shared.start() } else { DevicesService.shared.stop() }
            }
        }
    }
    @Published public var updatesOn: Bool { didSet { ud.set(updatesOn, forKey: "updatesOn") } }
    @Published public var telemetryOn: Bool { didSet { ud.set(telemetryOn, forKey: "telemetryOn") } }
    @Published public var showMenuBarIcon: Bool { didSet { ud.set(showMenuBarIcon, forKey: "showMenuBarIcon"); onMenuBarChange?() } }

    // Автоскрытие в играх/полном экране и показ острова по кнопке v0.9.2
    @Published public var autoHideInGames: Bool { didSet { ud.set(autoHideInGames, forKey: "autoHideInGames"); onVisibilityChange?() } }
    @Published public var showOnlyOnHotKey: Bool {
        didSet {
            ud.set(showOnlyOnHotKey, forKey: "showOnlyOnHotKey")
            if showOnlyOnHotKey && !pinned && !hotkeyOpenHold {
                summonedByButton = false
                hover = false
                expanded = false
            }
            onVisibilityChange?()
        }
    }
    @Published public var islandHidden: Bool {
        didSet {
            ud.set(islandHidden, forKey: "islandHidden")
            if islandHidden {
                summonedByButton = false
                activeInlineDrawer = ""
                hotkeyOpenHold = false
                pinned = false
                hover = false
                expanded = false
            } else {
                refresh()
            }
            onVisibilityChange?()
        }
    }
    @Published public var hideHotKeyRaw: String { didSet { ud.set(hideHotKeyRaw, forKey: "hideHotKey"); onHotKeyChange?() } }
    @Published public var summonedByButton: Bool = false { didSet { if oldValue != summonedByButton { onVisibilityChange?() } } }

    // Питомцы вокруг острова
    @Published public var petModeRaw: String { didSet { ud.set(petModeRaw, forKey: "petMode"); onPetsChange?() } }
    @Published public var petFoodEnabled: Bool { didSet { ud.set(petFoodEnabled, forKey: "petFoodEnabled"); onPetsChange?() } }
    @Published public var petFoodRaw: String { didSet { ud.set(petFoodRaw, forKey: "petFood"); onPetsChange?() } }
    @Published public var petBallEnabled: Bool { didSet { ud.set(petBallEnabled, forKey: "petBallEnabled"); onPetsChange?() } }
    @Published public var petPropsEnabled: Bool { didSet { ud.set(petPropsEnabled, forKey: "petPropsEnabled"); onPetsChange?() } }
    @Published public var petPaceRaw: String { didSet { ud.set(petPaceRaw, forKey: "petPace"); onPetsChange?() } }
    @Published public var petScale: Double { didSet { ud.set(petScale, forKey: "petScale"); onPetsChange?() } }
    @Published public var nightLanternRaw: String { didSet { ud.set(nightLanternRaw, forKey: "nightLantern"); onPetsChange?() } }

    // Геометрия выреза и состояние
    @Published public var notchW: CGFloat = 200
    @Published public var notchH: CGFloat = 32
    @Published public var battery = "--"
    @Published public var macBatteryPercent: Int? = nil
    @Published public var macBatteryCharging: Bool = false
    @Published public var wrappedChipsHeight: CGFloat = 32 {
        didSet {
            if abs(oldValue - wrappedChipsHeight) > 1.5 {
                onChange?()
            }
        }
    }
    @Published public var time = ""
    @Published public var nowPlaying: NowPlayingTrack? {
        didSet {
            syncAudioTap()
            if oldValue?.playing != nowPlaying?.playing {
                onPetsChange?()
            }
            if (oldValue != nil) != (nowPlaying != nil) {
                onChange?()
            }
        }
    }
    @Published public var playerRunning = false
    @Published public var log: [String] = []
    @Published public var subs: [Sub] = [] { didSet { if !loading { saveSubs() } } }

    public var onChange: (() -> Void)?
    public var onScreenChange: (() -> Void)?
    public var onHotKeyChange: (() -> Void)?
    public var onPetsChange: (() -> Void)?
    public var onMenuBarChange: (() -> Void)?
    public var onVisibilityChange: (() -> Void)?
    public var startW = 0.0, startH = 0.0, startMouse = CGPoint.zero

    private var loading = false
    private var subsMTime = Date.distantPast
    private var timer: Timer?
    private var tick = 0
    private var timersActive = false
    private var lastArtTrackKey: String?
    private var lastArtImage: NSImage?
    private var lastArtTint: RGBColor?
    private var hoverWorkItem: DispatchWorkItem?
    private var lastLanternState = false

    public static let defaultSubsURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".mynotch/subscriptions.json")
    public static let defaultLogURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".mynotch/changelog.jsonl")

    public init(
        defaults: UserDefaults = .standard,
        subsURL: URL = Model.defaultSubsURL,
        logURL: URL = Model.defaultLogURL,
        startTimers: Bool = true
    ) {
        self.ud = defaults
        self.subsURL = subsURL
        self.logURL = logURL

        self.pinned = defaults.bool(forKey: "pinned")
        self.width = min(1150, max(360, defaults.object(forKey: "width") as? Double ?? 500))
        self.height = min(650, max(160, defaults.object(forKey: "height") as? Double ?? 222))
        self.showWings = defaults.object(forKey: "showWings") as? Bool ?? true
        let savedAccent = defaults.string(forKey: "accent") ?? IslandAccent.green.rawValue
        let migratedV094 = defaults.bool(forKey: "colorSettingsMigratedV094")
        let initialAutoTint: Bool = {
            if !migratedV094 {
                defaults.set(true, forKey: "colorSettingsMigratedV094")
                // Если пользователь уже выбирал свой акцентный цвет или настройка не трогалась вручную, не перекрываем акцент цветом обложки
                if savedAccent != IslandAccent.green.rawValue || defaults.object(forKey: "autoTintWaveform") == nil {
                    defaults.set(false, forKey: "autoTintWaveform")
                    return false
                }
            }
            return defaults.object(forKey: "autoTintWaveform") as? Bool ?? false
        }()
        self.autoTintWaveform = initialAutoTint
        self.showEQ = defaults.object(forKey: "showEQ") as? Bool ?? true
        self.eqStyleRaw = defaults.string(forKey: "eqStyle") ?? EqualizerStyle.bars.rawValue
        self.batteryStyleRaw = defaults.string(forKey: "batteryStyle") ?? BatteryDisplayStyle.rings.rawValue
        self.topInset = min(24, max(0, defaults.object(forKey: "topInset") as? Double ?? 7))
        self.uiScale = min(1.75, max(0.85, defaults.object(forKey: "uiScale") as? Double ?? 1.0))
        self.showQuotas = defaults.object(forKey: "showQuotas") as? Bool ?? true
        self.showBattery = defaults.object(forKey: "showBattery") as? Bool ?? true
        self.showClock = defaults.object(forKey: "showClock") as? Bool ?? true
        self.showPomodoro = defaults.object(forKey: "showPomodoro") as? Bool ?? true
        self.showDownloads = defaults.object(forKey: "showDownloads") as? Bool ?? true
        self.themeRaw = defaults.string(forKey: "theme") ?? IslandTheme.classic.rawValue
        self.accent = defaults.string(forKey: "accent") ?? "green"
        self.monitor = defaults.object(forKey: "monitor") as? Int ?? -1
        self.hotKeyRaw = defaults.string(forKey: "hotKey") ?? HotKeyPreset.optCmdN.rawValue

        self.hudOn = defaults.object(forKey: "hudOn") as? Bool ?? true
        self.lowBatteryAlertsOn = defaults.object(forKey: "lowBatteryAlertsOn") as? Bool ?? true
        self.fileTrayOn = defaults.object(forKey: "fileTrayOn") as? Bool ?? true
        self.clipboardOn = defaults.object(forKey: "clipboardOn") as? Bool ?? true
        self.mirrorOn = defaults.object(forKey: "mirrorOn") as? Bool ?? true
        self.agentStatusOn = defaults.object(forKey: "agentStatusOn") as? Bool ?? true
        self.localServersOn = defaults.object(forKey: "localServersOn") as? Bool ?? true

        self.launcherOn = defaults.object(forKey: "launcherOn") as? Bool ?? true
        self.launcherHotKeyOn = defaults.object(forKey: "launcherHotKeyOn") as? Bool ?? true
        self.clipboardHotKeyOn = defaults.object(forKey: "clipboardHotKeyOn") as? Bool ?? true
        self.windowManagerOn = defaults.object(forKey: "windowManagerOn") as? Bool ?? true
        self.windowHotKeysOn = defaults.object(forKey: "windowHotKeysOn") as? Bool ?? true
        self.systemCommandsOn = defaults.object(forKey: "systemCommandsOn") as? Bool ?? true
        self.processManagerOn = defaults.object(forKey: "processManagerOn") as? Bool ?? true

        self.budget = defaults.double(forKey: "budget")
        self.budgetCurrency = defaults.string(forKey: "budgetCur") ?? "RUB"
        self.convertCurrencies = defaults.object(forKey: "convertCur") as? Bool ?? true
        self.notifyEnabled = defaults.object(forKey: "notifyEnabled") as? Bool ?? true
        self.quietEnabled = defaults.object(forKey: "quietEnabled") as? Bool ?? true
        self.quietFrom = defaults.object(forKey: "quietFrom") as? Int ?? 22
        self.quietTo = defaults.object(forKey: "quietTo") as? Int ?? 8

        self.calendarOn = defaults.object(forKey: "calendarOn") as? Bool ?? true
        self.devicesOn = defaults.object(forKey: "devicesOn") as? Bool ?? true
        self.updatesOn = defaults.object(forKey: "updatesOn") as? Bool ?? true
        self.telemetryOn = defaults.object(forKey: "telemetryOn") as? Bool ?? true
        self.showMenuBarIcon = defaults.object(forKey: "showMenuBarIcon") as? Bool ?? true
        self.autoHideInGames = defaults.object(forKey: "autoHideInGames") as? Bool ?? true
        self.showOnlyOnHotKey = defaults.object(forKey: "showOnlyOnHotKey") as? Bool ?? false
        self.islandHidden = defaults.object(forKey: "islandHidden") as? Bool ?? false
        self.hideHotKeyRaw = defaults.string(forKey: "hideHotKey") ?? HideHotKeyPreset.ctrlOptH.rawValue

        self.petModeRaw = defaults.string(forKey: "petMode") ?? PetSelection.both.rawValue
        self.petFoodEnabled = defaults.object(forKey: "petFoodEnabled") as? Bool ?? true
        self.petFoodRaw = defaults.string(forKey: "petFood") ?? PetFoodKind.kibble.rawValue
        self.petBallEnabled = defaults.object(forKey: "petBallEnabled") as? Bool ?? true
        self.petPropsEnabled = defaults.object(forKey: "petPropsEnabled") as? Bool ?? true
        self.petPaceRaw = defaults.string(forKey: "petPace") ?? PetActivityPace.normal.rawValue
        self.petScale = min(1.45, max(0.75, defaults.object(forKey: "petScale") as? Double ?? 1.0))
        self.nightLanternRaw = defaults.string(forKey: "nightLantern") ?? NightLanternMode.autoQuiet.rawValue

        self.timersActive = startTimers
        loadSubs()
        refresh()
        if startTimers {
            update()
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.update() }
        }
    }

    public var theme: IslandTheme { IslandTheme(rawValue: themeRaw) ?? .classic }
    public var accentPreset: IslandAccent { IslandAccent(rawValue: accent) ?? .green }
    public var eqStyle: EqualizerStyle { EqualizerStyle(rawValue: eqStyleRaw) ?? .bars }
    public var batteryStyle: BatteryDisplayStyle { BatteryDisplayStyle(rawValue: batteryStyleRaw) ?? .rings }
    public var hotKeyPreset: HotKeyPreset { HotKeyPreset(rawValue: hotKeyRaw) ?? .optCmdN }
    public var hideHotKeyPreset: HideHotKeyPreset { HideHotKeyPreset(rawValue: hideHotKeyRaw) ?? .ctrlOptH }
    public var petSelection: PetSelection { PetSelection(rawValue: petModeRaw) ?? .both }
    public var petFood: PetFoodKind { PetFoodKind(rawValue: petFoodRaw) ?? .kibble }
    public var petPace: PetActivityPace { PetActivityPace(rawValue: petPaceRaw) ?? .normal }
    public var nightLanternMode: NightLanternMode { NightLanternMode(rawValue: nightLanternRaw) ?? .autoQuiet }

    public var isQuietHourNow: Bool {
        let hour = Calendar.current.component(.hour, from: Date())
        return QuietHours.isQuiet(hour: hour, enabled: quietEnabled, from: quietFrom, to: quietTo)
    }

    public var isNightLanternLit: Bool {
        switch nightLanternMode {
        case .alwaysOn: return true
        case .off: return false
        case .autoQuiet:
            let hour = Calendar.current.component(.hour, from: Date())
            return QuietHours.isQuiet(hour: hour, enabled: true, from: quietFrom, to: quietTo)
        }
    }

    public var hudWingVisible: Bool {
        hudOn && SystemHUDService.shared.activeHUD != nil
    }

    public var wingsVisible: Bool {
        (showWings && nowPlaying != nil) || hudWingVisible || Updater.shared.shouldShowWingBadge
    }

    public var activeWingWidth: CGFloat {
        let wingScale = CGFloat(min(1.4, max(1.0, uiScale)))
        return (hudWingVisible ? Model.hudWingWidth : Model.wingWidth) * wingScale
    }

    public var collapsedWidth: CGFloat {
        wingsVisible ? (notchW + 2 * activeWingWidth + 2 * Model.topFillet) : notchW
    }

    /// Итоговая ширина раскрытого острова на экране с учётом масштаба интерфейса `uiScale`.
    public var effectiveExpandedWidth: CGFloat {
        let s = CGFloat(min(1.75, max(0.85, uiScale)))
        return min(1380, max(360 * s, CGFloat(width) * s))
    }

    /// Собирает список колец заряда в стиле виджета macOS: MacBook + AirPods + Кейс AirPods + клавиатура/мышь/часы.
    public func buildBatteryRingItems(devices: [BluetoothDeviceItem]) -> [BatteryRingItem] {
        var rings: [BatteryRingItem] = []
        if showBattery, let macPct = macBatteryPercent {
            rings.append(BatteryRingItem(
                id: "mac-internal",
                title: "MacBook",
                symbolName: "laptopcomputer",
                percent: macPct,
                charging: macBatteryCharging
            ))
        }
        if devicesOn {
            for dev in devices {
                if let pct = dev.battery {
                    rings.append(BatteryRingItem(
                        id: dev.id,
                        title: dev.shortName,
                        symbolName: dev.kind.symbolName,
                        percent: pct,
                        charging: dev.charging
                    ))
                }
                // Если это AirPods с известным зарядом кейса, добавляем отдельное кольцо кейса рядом (как на виджете Mac!)
                if dev.kind == .airpods, let casePct = dev.caseBattery {
                    rings.append(BatteryRingItem(
                        id: "\(dev.id)-case",
                        title: "\(dev.shortName) (Кейс)",
                        symbolName: "airpodspro.chargingcase.wireless.fill",
                        percent: casePct,
                        charging: false
                    ))
                }
            }
        }
        return rings
    }

    public var effectiveExpandedHeight: CGFloat {
        let s = CGFloat(min(1.75, max(0.85, uiScale)))
        let userBase = CGFloat(height) * s
        let topPad = CGFloat(topInset) * s
        let headerH = max(notchH, 28 * s) + topPad
        let installBannerH: CGFloat = AppInstallService.shared.shouldShowMoveBanner ? (34 * s) : 0
        let updateBannerH: CGFloat = Updater.shared.shouldShowBanner ? (34 * s) : 0
        let musicH: CGFloat = nowPlaying != nil ? (56 * s) : 0
        let ringsVisible = batteryStyle == .rings && (showBattery || devicesOn)
        let ringsH: CGFloat = ringsVisible ? (58 * s) : 0
        let chipsH = max(28 * s, wrappedChipsHeight)
        let drawerH: CGFloat = {
            guard !activeInlineDrawer.isEmpty else { return 0 }
            switch activeInlineDrawer {
            case "launcher": return 212 * s
            case "clipboard": return 206 * s
            case "processes": return 194 * s
            case "windows": return 138 * s
            case "system": return 120 * s
            case "tray", "mirror": return 112 * s
            default: return 54 * s
            }
        }()
        let bottomBarH: CGFloat = 32 * s
        let needed = headerH + installBannerH + updateBannerH + musicH + ringsH + chipsH + drawerH + bottomBarH + (22 * s)
        return min(780, max(userBase, needed))
    }

    /// Размер окна острова в свёрнутом режиме: высота строго <= 60 pt (`notchH + 2`), чтобы Snowtop не вырезал снег под вырезом до раскрытия острова.
    public static func collapsedPanelSize(collapsedWidth: CGFloat, notchHeight: CGFloat) -> NSSize {
        NSSize(width: ceil(max(120, collapsedWidth) + 8), height: ceil(max(28, notchHeight) + 2))
    }

    /// Точный размер окна острова в раскрытом состоянии без лишних прозрачных полей вокруг капсулы.
    public static func expandedPanelSize(expandedWidth: CGFloat, expandedHeight: CGFloat) -> NSSize {
        NSSize(width: ceil(max(360, expandedWidth)), height: ceil(max(160, expandedHeight)))
    }

    /// Должен ли динамический остров присутствовать на экране прямо сейчас с учётом игр, полного экрана, ручного скрытия и режима «Только по кнопке».
    public func shouldDisplayIslandSurface(fullscreenOrGameActive: Bool) -> Bool {
        if islandHidden {
            return false
        }
        if settingsPreviewActive {
            return true
        }
        if showOnlyOnHotKey {
            return pinned || hotkeyOpenHold || summonedByButton || expanded
        }
        if autoHideInGames && fullscreenOrGameActive {
            return summonedByButton
        }
        return true
    }

    /// Разрешено ли раскрывать остров наведением курсора мыши.
    public func shouldAllowHoverExpansion(fullscreenOrGameActive: Bool) -> Bool {
        shouldDisplayIslandSurface(fullscreenOrGameActive: fullscreenOrGameActive)
    }

    /// Немедленно сворачивает раскрытый остров обратно к вырезу камеры (снимает закрепление и закрывает активную панель).
    public func collapseIslandNow() {
        hoverWorkItem?.cancel()
        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
            summonedByButton = false
            activeInlineDrawer = ""
            hotkeyOpenHold = false
            pinned = false
            hover = false
            expanded = false
        }
    }

    /// Переключает полное скрытие/показ самого острова по кнопке (`⌃⌥H`, кнопка в шапке или пункт меню).
    public func toggleManualIslandHidden() {
        hoverWorkItem?.cancel()
        if islandHidden {
            islandHidden = false
            if showOnlyOnHotKey {
                summonedByButton = true
                pinned = true
            }
        } else {
            collapseIslandNow()
            islandHidden = true
        }
    }

    /// Обработчик основной кнопки/хоткея показа острова (`⌥⌘N`): возвращает скрытый остров, открывает его в режиме «Только по кнопке» или поверх игры, либо сворачивает обратно.
    public func handlePrimaryIslandButton(fullscreenOrGameActive: Bool = false) {
        if islandHidden {
            islandHidden = false
            summonedByButton = true
            pinned = true
            return
        }
        if !shouldDisplayIslandSurface(fullscreenOrGameActive: fullscreenOrGameActive) {
            summonedByButton = true
            pinned = true
            return
        }
        if pinned || expanded {
            collapseIslandNow()
        } else {
            summonedByButton = true
            pinned = true
        }
    }

    public func toggleDrawer(_ name: String) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
            if activeInlineDrawer == name {
                activeInlineDrawer = ""
                hotkeyOpenHold = false
            } else {
                activeInlineDrawer = name
            }
        }
    }

    public func setControlHovered(_ id: String, _ hovering: Bool) {
        if hovering {
            if hoveredControlID != id { hoveredControlID = id }
            NSCursor.pointingHand.set()
        } else {
            if hoveredControlID == id {
                hoveredControlID = ""
                NSCursor.arrow.set()
            }
        }
    }

    /// Формирует дескрипторы быстрых инструментов для двухрядной панели (с проверенными системными SF Symbols и единым правилом одного акцента).
    public func buildToolDescriptors(
        accessibilityTrusted: Bool,
        trayCount: Int,
        clipboardFileCount: Int,
        caffeinateActive: Bool,
        caffeinateBadge: String
    ) -> [IslandToolDescriptor] {
        var items: [IslandToolDescriptor] = []
        if launcherOn {
            items.append(IslandToolDescriptor(
                id: "launcher",
                shortTitle: "Поиск",
                symbolName: "magnifyingglass",
                isSelected: activeInlineDrawer == "launcher",
                helpText: "Лаунчер программ, умный калькулятор, курс валют и крипты (⌥Space)"
            ))
        }
        if windowManagerOn {
            items.append(IslandToolDescriptor(
                id: "windows",
                shortTitle: "Окна",
                symbolName: "rectangle.split.2x1",
                isSelected: activeInlineDrawer == "windows",
                hasWarning: !accessibilityTrusted,
                helpText: accessibilityTrusted
                    ? "Менеджер окон (замена Rectangle): половины, четверти, циклы 1/2 → 2/3 → 1/3 и перенос на 4K-экран (⌃⌥⇥)"
                    : "Менеджер окон: требуется выдать Универсальный доступ (кликните для настройки)"
            ))
        }
        if fileTrayOn {
            items.append(IslandToolDescriptor(
                id: "tray",
                shortTitle: "Полка",
                symbolName: "tray.and.arrow.down.fill",
                badgeText: trayCount > 0 ? String(trayCount) : "",
                isSelected: activeInlineDrawer == "tray",
                helpText: "Полка файлов: перетащите сюда файлы для AirDrop или сжатия картинок"
            ))
        }
        if clipboardOn {
            items.append(IslandToolDescriptor(
                id: "clipboard",
                shortTitle: "Буфер",
                symbolName: clipboardFileCount > 0 ? "doc.on.doc.fill" : "doc.on.clipboard",
                badgeText: clipboardFileCount > 0 ? String(clipboardFileCount) : "",
                isSelected: activeInlineDrawer == "clipboard",
                hasLivePositiveState: clipboardFileCount > 0,
                helpText: clipboardFileCount > 0
                    ? "В буфере обмена файлов: \(String(clipboardFileCount)). Клик: открыть панель · Потяните прямо в Dock, чтобы передать файлы"
                    : "Буфер обмена (файлы, постоянная история и сниппеты) и быстрая заметка (⌥⌘V)"
            ))
        }
        if mirrorOn {
            items.append(IslandToolDescriptor(
                id: "mirror",
                shortTitle: "Зеркало",
                symbolName: "web.camera.fill",
                isSelected: activeInlineDrawer == "mirror",
                helpText: "Быстрое зеркало с фронтальной камеры перед созвоном"
            ))
        }
        if systemCommandsOn {
            let cleanCaf = caffeinateBadge
                .replacingOccurrences(of: "Кофеин · ", with: "")
                .replacingOccurrences(of: "Кофеин ", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            items.append(IslandToolDescriptor(
                id: "system",
                shortTitle: "Система",
                symbolName: caffeinateActive ? "cup.and.saucer.fill" : "slider.horizontal.2.square",
                badgeText: caffeinateActive ? (cleanCaf.isEmpty ? "ON" : cleanCaf) : "",
                isSelected: activeInlineDrawer == "system",
                hasLivePositiveState: caffeinateActive,
                helpText: "Системные команды в 1 клик: Кофеин (не засыпать), Корзина, иконки стола, тема macOS, диски и IP"
            ))
        }
        if processManagerOn {
            items.append(IslandToolDescriptor(
                id: "processes",
                shortTitle: "Процессы",
                symbolName: "cpu",
                isSelected: activeInlineDrawer == "processes",
                helpText: "Диспетчер процессов по памяти и CPU с мгновенным завершением зависших программ"
            ))
        }
        return items
    }

    public func toggleDrawerViaHotKey(_ name: String) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
            if !islandHidden && expanded && activeInlineDrawer == name {
                activeInlineDrawer = ""
                hotkeyOpenHold = false
                if !pinned {
                    summonedByButton = false
                }
            } else {
                if islandHidden {
                    islandHidden = false
                }
                summonedByButton = true
                activeInlineDrawer = name
                hotkeyOpenHold = true
            }
        }
    }

    private func syncAudioTap() {
        guard timersActive else { return }
        let wantTap = (showEQ || showWings || petSelection.isEnabled) && (nowPlaying?.playing == true)
        AudioBeatService.shared.setPlaying(wantTap)
    }

    public var accentColor: Color {
        accentPreset.color
    }

    /// Адаптивный акцентный цвет для светлого/тёмного системного окна Настроек macOS.
    public var settingsAccentColor: Color {
        accentPreset.settingsColor
    }

    /// Явный выбор темы поверхности пользователем (в Настройках или контекстном меню).
    public func selectTheme(_ newTheme: IslandTheme) {
        if themeRaw != newTheme.rawValue {
            themeRaw = newTheme.rawValue
        }
    }

    /// Явный выбор акцентного цвета пользователем: сохраняет пресет и отключает перехват цвета обложкой трека,
    /// чтобы эквалайзер, бейдж плеера и контур острова сразу окрасились в выбранный цвет.
    public func selectAccent(_ rawValue: String) {
        let valid = (IslandAccent(rawValue: rawValue) ?? .green).rawValue
        if accent != valid {
            accent = valid
        }
        if autoTintWaveform {
            autoTintWaveform = false
        }
    }

    public var waveformColor: Color {
        if autoTintWaveform, let tint = nowPlaying?.tint {
            return tint.color
        }
        return accentColor
    }

    public var spent: Double {
        BudgetCalculator.monthlySpent(subs: subs, targetCurrency: budgetCurrency, convertCurrencies: convertCurrencies)
    }
    public var overBudget: Bool { budget > 0 && spent > budget }
    public var budgetSymbol: String { Sub.symbol(for: budgetCurrency) }

    public var upcoming: String {
        guard let s = subs.min(by: { $0.nextCharge() < $1.nextCharge() }) else { return "" }
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: s.nextCharge()).day ?? 0
        let when = days <= 0 ? "сегодня" : days == 1 ? "завтра" : "через \(days) дн."
        return "\(s.name) · \(Int(s.price))\(s.symbol) · \(when)"
    }

    public func setHoverDebounced(_ inside: Bool) {
        hoverWorkItem?.cancel()
        if inside {
            if hover { return }
            let item = DispatchWorkItem { [weak self] in
                guard let self = self, !self.hover else { return }
                withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                    self.hover = true
                }
            }
            hoverWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: item)
        } else {
            if !hover { return }
            // Если открыта интерактивная панель с вводом текста, даём спокойно печатать без мгновенного схлопывания
            let interactive = ["clipboard", "launcher", "processes", "mirror"].contains(activeInlineDrawer)
            let delay = interactive ? 0.95 : 0.20
            let item = DispatchWorkItem { [weak self] in
                guard let self = self, self.hover else { return }
                withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                    self.hover = false
                }
            }
            hoverWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        }
    }

    public func refresh() {
        let next = hover || pinned || resizing || dragHover || hotkeyOpenHold || (settingsPreviewActive && !islandHidden)
        if expanded != next {
            if resizing || !timersActive {
                expanded = next
            } else {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.84)) {
                    expanded = next
                }
            }
        }
    }

    public func loadSubs() {
        let fm = FileManager.default
        try? fm.createDirectory(at: subsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !fm.fileExists(atPath: subsURL.path) {
            if let d = ud.data(forKey: "subs") {
                try? d.write(to: subsURL)
            } else {
                try? "[]".write(to: subsURL, atomically: true, encoding: .utf8)
            }
        }
        guard let mt = (try? fm.attributesOfItem(atPath: subsURL.path)[.modificationDate] as? Date),
              mt > subsMTime,
              let data = try? Data(contentsOf: subsURL),
              let v = try? JSONDecoder().decode([Sub].self, from: data) else { return }
        subsMTime = mt
        loading = true
        subs = v
        loading = false
        loadLog()
    }

    public func saveSubs() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let d = try? enc.encode(subs) {
            try? fmCreateParent(of: subsURL)
            try? d.write(to: subsURL, options: .atomic)
            subsMTime = (try? FileManager.default.attributesOfItem(atPath: subsURL.path)[.modificationDate] as? Date) ?? Date()
        }
    }

    private func fmCreateParent(of url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    public func loadLog() {
        guard let t = try? String(contentsOf: logURL, encoding: .utf8) else {
            if !log.isEmpty { log = [] }
            return
        }
        let nextLog: [String] = t.split(separator: "\n").suffix(30).reversed().compactMap { line in
            guard let o = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { return nil }
            let at = (o["at"] as? String ?? "").prefix(16).replacingOccurrences(of: "T", with: " ")
            return "\(at)  \(o["by"] as? String ?? "?"): \(o["action"] as? String ?? "") \(o["name"] as? String ?? "")"
        }
        if log != nextLog {
            log = nextLog
        }
    }

    public func checkNotifications(now: Date = Date(), calendar: Calendar = .current, deliver: (String, String) -> Void = Notifier.send) {
        guard notifyEnabled else { return }
        let hour = calendar.component(.hour, from: now)
        if QuietHours.isQuiet(hour: hour, enabled: quietEnabled, from: quietFrom, to: quietTo) {
            return
        }
        let today = calendar.startOfDay(for: now)
        for sub in subs {
            let nextDate = sub.nextCharge(from: now, calendar: calendar)
            let d = calendar.dateComponents([.day], from: today, to: nextDate).day ?? 99
            let key = "notified-\(sub.name)-\(dayFmt.string(from: nextDate))"
            if d == 1 && !ud.bool(forKey: key) {
                deliver("Завтра списание: \(sub.name)", "\(Int(sub.price)) \(sub.symbol)")
                ud.set(true, forKey: key)
            }
        }
        let month = String(dayFmt.string(from: now).prefix(7))
        let bKey = "budget-warned-\(month)"
        if overBudget && !ud.bool(forKey: bKey) {
            deliver("Превышен бюджет на подписки", "\(Int(spent.rounded())) из \(Int(budget.rounded())) \(budgetSymbol) в месяц")
            ud.set(true, forKey: bKey)
        }
    }

    public func exportDict() -> [String: Any] {
        let subsJSON = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(subs))) ?? []
        return [
            "version": 5,
            "subscriptions": subsJSON,
            "settings": [
                "width": width,
                "height": height,
                "pinned": pinned,
                "showWings": showWings,
                "autoTintWaveform": autoTintWaveform,
                "showEQ": showEQ,
                "eqStyle": eqStyleRaw,
                "batteryStyle": batteryStyleRaw,
                "topInset": topInset,
                "uiScale": uiScale,
                "showQuotas": showQuotas,
                "showBattery": showBattery,
                "showClock": showClock,
                "showPomodoro": showPomodoro,
                "showDownloads": showDownloads,
                "hudOn": hudOn,
                "lowBatteryAlertsOn": lowBatteryAlertsOn,
                "fileTrayOn": fileTrayOn,
                "clipboardOn": clipboardOn,
                "mirrorOn": mirrorOn,
                "agentStatusOn": agentStatusOn,
                "localServersOn": localServersOn,
                "launcherOn": launcherOn,
                "launcherHotKeyOn": launcherHotKeyOn,
                "clipboardHotKeyOn": clipboardHotKeyOn,
                "windowManagerOn": windowManagerOn,
                "windowHotKeysOn": windowHotKeysOn,
                "systemCommandsOn": systemCommandsOn,
                "processManagerOn": processManagerOn,
                "theme": themeRaw,
                "accent": accent,
                "budget": budget,
                "budgetCurrency": budgetCurrency,
                "convertCurrencies": convertCurrencies,
                "notifyEnabled": notifyEnabled,
                "quietEnabled": quietEnabled,
                "quietFrom": quietFrom,
                "quietTo": quietTo,
                "calendarOn": calendarOn,
                "devicesOn": devicesOn,
                "updatesOn": updatesOn,
                "telemetryOn": telemetryOn,
                "showMenuBarIcon": showMenuBarIcon,
                "autoHideInGames": autoHideInGames,
                "showOnlyOnHotKey": showOnlyOnHotKey,
                "islandHidden": islandHidden,
                "hideHotKey": hideHotKeyRaw,
                "monitor": monitor,
                "hotKey": hotKeyRaw,
                "petMode": petModeRaw,
                "petFoodEnabled": petFoodEnabled,
                "petFood": petFoodRaw,
                "petBallEnabled": petBallEnabled,
                "petPropsEnabled": petPropsEnabled,
                "petPace": petPaceRaw,
                "petScale": petScale,
                "nightLantern": nightLanternRaw,
            ] as [String: Any]
        ]
    }

    public func exportJSONData() throws -> Data {
        try JSONSerialization.data(withJSONObject: exportDict(), options: [.prettyPrinted, .sortedKeys])
    }

    public func apply(_ d: [String: Any]) {
        if let st = d["settings"] as? [String: Any] {
            if let v = st["width"] as? Double { width = min(1150, max(360, v)) }
            if let v = st["height"] as? Double { height = min(650, max(160, v)) }
            if let v = st["pinned"] as? Bool { pinned = v }
            if let v = st["showWings"] as? Bool { showWings = v }
            if let v = st["autoTintWaveform"] as? Bool { autoTintWaveform = v }
            if let v = st["showEQ"] as? Bool { showEQ = v }
            if let v = st["eqStyle"] as? String { eqStyleRaw = v }
            if let v = st["batteryStyle"] as? String { batteryStyleRaw = v }
            if let v = st["topInset"] as? Double { topInset = min(24, max(0, v)) }
            if let v = st["uiScale"] as? Double { uiScale = min(1.75, max(0.85, v)) }
            if let v = st["showQuotas"] as? Bool { showQuotas = v }
            if let v = st["showBattery"] as? Bool { showBattery = v }
            if let v = st["showClock"] as? Bool { showClock = v }
            if let v = st["showPomodoro"] as? Bool { showPomodoro = v }
            if let v = st["showDownloads"] as? Bool { showDownloads = v }
            if let v = st["hudOn"] as? Bool { hudOn = v }
            if let v = st["lowBatteryAlertsOn"] as? Bool { lowBatteryAlertsOn = v }
            if let v = st["fileTrayOn"] as? Bool { fileTrayOn = v }
            if let v = st["clipboardOn"] as? Bool { clipboardOn = v }
            if let v = st["mirrorOn"] as? Bool { mirrorOn = v }
            if let v = st["agentStatusOn"] as? Bool { agentStatusOn = v }
            if let v = st["localServersOn"] as? Bool { localServersOn = v }
            if let v = st["launcherOn"] as? Bool { launcherOn = v }
            if let v = st["launcherHotKeyOn"] as? Bool { launcherHotKeyOn = v }
            if let v = st["clipboardHotKeyOn"] as? Bool { clipboardHotKeyOn = v }
            if let v = st["windowManagerOn"] as? Bool { windowManagerOn = v }
            if let v = st["windowHotKeysOn"] as? Bool { windowHotKeysOn = v }
            if let v = st["systemCommandsOn"] as? Bool { systemCommandsOn = v }
            if let v = st["processManagerOn"] as? Bool { processManagerOn = v }
            if let v = st["theme"] as? String { themeRaw = v }
            if let v = st["accent"] as? String { accent = v }
            if let v = st["budget"] as? Double { budget = v }
            if let v = st["budgetCurrency"] as? String { budgetCurrency = v }
            if let v = st["convertCurrencies"] as? Bool { convertCurrencies = v }
            if let v = st["notifyEnabled"] as? Bool { notifyEnabled = v }
            if let v = st["quietEnabled"] as? Bool { quietEnabled = v }
            if let v = st["quietFrom"] as? Int { quietFrom = max(0, min(23, v)) }
            if let v = st["quietTo"] as? Int { quietTo = max(0, min(23, v)) }
            if let v = st["calendarOn"] as? Bool { calendarOn = v }
            if let v = st["devicesOn"] as? Bool { devicesOn = v }
            if let v = st["updatesOn"] as? Bool { updatesOn = v }
            if let v = st["telemetryOn"] as? Bool { telemetryOn = v }
            if let v = st["showMenuBarIcon"] as? Bool { showMenuBarIcon = v }
            if let v = st["autoHideInGames"] as? Bool { autoHideInGames = v }
            if let v = st["showOnlyOnHotKey"] as? Bool { showOnlyOnHotKey = v }
            if let v = st["islandHidden"] as? Bool { islandHidden = v }
            if let v = st["hideHotKey"] as? String { hideHotKeyRaw = v }
            if let v = st["monitor"] as? Int { monitor = v }
            if let v = st["hotKey"] as? String { hotKeyRaw = v }
            if let v = st["petMode"] as? String { petModeRaw = v }
            if let v = st["petFoodEnabled"] as? Bool { petFoodEnabled = v }
            if let v = st["petFood"] as? String { petFoodRaw = v }
            if let v = st["petBallEnabled"] as? Bool { petBallEnabled = v }
            if let v = st["petPropsEnabled"] as? Bool { petPropsEnabled = v }
            if let v = st["petPace"] as? String { petPaceRaw = v }
            if let v = st["petScale"] as? Double { petScale = min(1.45, max(0.75, v)) }
            if let v = st["nightLantern"] as? String { nightLanternRaw = v }
        }
        if let arr = d["subscriptions"],
           let data = try? JSONSerialization.data(withJSONObject: arr),
           let v = try? JSONDecoder().decode([Sub].self, from: data) {
            subs = v
        }
    }

    private static let clockFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    public func update() {
        let nextTime = Self.clockFormatter.string(from: Date())
        if (expanded && showClock) || time.isEmpty {
            if time != nextTime { time = nextTime }
        }
        updateMusic()
        loadSubs()
        if clipboardOn {
            ClipboardNotesService.shared.pollGeneralPasteboard()
        }
        if agentStatusOn && tick % 2 == 0 {
            AgentStatusService.shared.poll()
        }
        if timersActive && autoHideInGames {
            FullscreenGameDetector.shared.refreshNow()
        }
        SystemHUDService.shared.tickMicrophoneAndBatteryAlerts(
            devices: DevicesService.shared.info.connectedDevices,
            hudEnabled: hudOn,
            lowBatteryAlertsEnabled: lowBatteryAlertsOn,
            isQuietNow: isQuietHourNow
        )

        let lanternNow = isNightLanternLit
        if lanternNow != lastLanternState {
            lastLanternState = lanternNow
            onPetsChange?()
        }

        if tick % 2 == 0 {
            QuotaService.shared.reloadFromDiskIfChanged()
            loadLog()
        }
        if showDownloads { DownloadsService.shared.poll() }
        tick += 1
        if tick % 60 == 2 { checkNotifications() }
        if tick == 3 && telemetryOn { TelemetryService.shared.pingLaunchIfNeeded() }
        // Проверка новых релизов на 4-й секунде после старта и далее каждые 2 часа в фоне
        if tick % 7200 == 4 && updatesOn { Updater.shared.check(isQuietNow: isQuietHourNow) }
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
           let first = list.first,
           let d = IOPSGetPowerSourceDescription(info, first)?.takeUnretainedValue() as? [String: Any],
           let cap = d[kIOPSCurrentCapacityKey] as? Int {
            let charging = (d[kIOPSIsChargingKey] as? Bool) == true
                || ((d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue)
            if macBatteryPercent != cap { macBatteryPercent = cap }
            if macBatteryCharging != charging { macBatteryCharging = charging }
            let nextBat = "\(charging ? "⚡︎ " : "")\(cap)%"
            if battery != nextBat { battery = nextBat }
        }
    }

    public func updateMusic() {
        let running = MusicService.runningPlayers()
        if playerRunning != !running.isEmpty {
            playerRunning = !running.isEmpty
        }
        guard playerRunning else {
            if nowPlaying != nil { nowPlaying = nil }
            return
        }
        guard expanded || nowPlaying == nil || (nowPlaying?.playing == true) || (tick % 2 == 0) else { return }
        let prefID = nowPlaying?.playerID
        let prevKey = lastArtTrackKey
        let prevImg = lastArtImage
        let prevTint = lastArtTint
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let res = MusicService.queryActive(
                preferredPlayerID: prefID,
                previousTrackKey: prevKey,
                previousArt: prevImg,
                previousTint: prevTint
            )
            DispatchQueue.main.async {
                guard let self = self else { return }
                if self.nowPlaying != res {
                    self.nowPlaying = res
                }
                if let r = res {
                    self.lastArtTrackKey = "\(r.playerID):\(r.track):\(r.artist):\(r.artURL?.absoluteString ?? "")"
                    self.lastArtImage = r.artImage
                    self.lastArtTint = r.tint
                }
            }
        }
    }

    public func controlMusic(_ cmd: String) {
        guard let id = nowPlaying?.playerID ?? MusicService.runningPlayers().first?.bundleID else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            MusicService.control(cmd, bundleID: id)
            DispatchQueue.main.async { self?.updateMusic() }
        }
    }
}
