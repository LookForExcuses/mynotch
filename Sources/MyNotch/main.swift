import SwiftUI
import AppKit
import MyNotchCore

/// Панель острова: не перехватывает активацию активного приложения (.nonactivatingPanel), но принимает клики и ввод текста с первого раза.
final class IslandPanel: NSPanel {
    var allowKeyInput = false
    override var canBecomeKey: Bool { allowKeyInput }
    override var canBecomeMain: Bool { false }
}

/// NSHostingView с геометрическим пропуском кликов (click-through) за пределами видимой капсулы острова.
/// Позволяет держать NSPanel заранее выделенного размера и НЕ вызывать setFrame во время анимации раскрытия по наведению курсора.
final class IslandHostingView<Content: View>: NSHostingView<Content> {
    weak var model: Model?
    var onPointerEvent: (() -> Void)?
    private var trackingAreaRef: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = trackingAreaRef {
            removeTrackingArea(old)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        onPointerEvent?()
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        onPointerEvent?()
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onPointerEvent?()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let model = model else { return super.hitTest(point) }
        let local = convert(point, from: superview)
        let yFromTop = isFlipped ? local.y : (bounds.height - local.y)
        let activeW = model.expanded ? (model.effectiveExpandedWidth + 8) : (model.collapsedWidth + 6)
        let activeH = model.expanded ? (model.effectiveExpandedHeight + 6) : (model.notchH + 4)
        let minX = (bounds.width - activeW) * 0.5
        let maxX = minX + activeW
        guard local.x >= minX, local.x <= maxX, yFromTop >= -2, yFromTop <= activeH else {
            return nil
        }
        return super.hitTest(point)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var panel: IslandPanel!
    var petPanel: NSPanel!
    var statusItem: NSStatusItem?
    var settingsWindow: NSWindow?
    let model = Model()
    var screen: NSScreen!

    private var globalMouseMonitor: Any?
    private var globalClickMonitor: Any?
    private var localMouseMonitor: Any?
    private var localKeyMonitor: Any?
    private var lastHoverInside = false
    private var isQuickMenuOpen = false

    /// Постоянный размер буфера панели: не зависит от `model.expanded`, поэтому наведение мыши не пересоздаёт текстуру окна (0 вызовов setFrame на hover).
    var canvasPanelSize: NSSize {
        let w = max(Double(model.effectiveExpandedWidth) + 24, Double(model.collapsedWidth) + 16)
        let h = Double(model.effectiveExpandedHeight) + 12
        return NSSize(width: ceil(w), height: ceil(h))
    }

    func rectFor(_ size: NSSize) -> NSRect {
        let f = screen.frame
        return NSRect(x: round(f.midX - size.width / 2), y: round(f.maxY - size.height), width: size.width, height: size.height)
    }

    private func frameDiffers(_ a: NSRect, _ b: NSRect) -> Bool {
        abs(a.origin.x - b.origin.x) > 0.5 ||
        abs(a.origin.y - b.origin.y) > 0.5 ||
        abs(a.size.width - b.size.width) > 0.5 ||
        abs(a.size.height - b.size.height) > 0.5
    }

    func syncPetOverlay() {
        let islandW: CGFloat = model.expanded ? model.effectiveExpandedWidth : model.collapsedWidth
        let islandH: CGFloat = model.expanded ? model.effectiveExpandedHeight : model.notchH
        let maxIslandW = max(model.effectiveExpandedWidth, model.collapsedWidth)
        let fixedPetW = ceil(maxIslandW + 2 * PetPerimeterGeometry.shoulderWidth)
        let fixedPetH = ceil(model.effectiveExpandedHeight + PetPerimeterGeometry.bottomMargin)

        let geom = PetPerimeterGeometry(
            islandWidth: islandW,
            islandHeight: islandH,
            notchHeight: model.notchH,
            canvasWidthOverride: fixedPetW,
            canvasHeightOverride: fixedPetH
        )
        let cfg = PetWorldConfig(
            selection: model.petSelection,
            foodEnabled: model.petFoodEnabled,
            foodKind: model.petFood,
            ballEnabled: model.petBallEnabled,
            propsEnabled: model.petPropsEnabled,
            pace: model.petPace,
            scale: CGFloat(model.petScale),
            nightLanternOn: model.isNightLanternLit,
            musicPlaying: model.nowPlaying?.playing == true
        )
        PetWorldService.shared.syncConfiguration(geometry: geom, config: cfg)

        guard petPanel != nil else { return }
        if model.petSelection.isEnabled {
            let targetRect = rectFor(NSSize(width: geom.canvasWidth, height: geom.canvasHeight))
            if frameDiffers(petPanel.frame, targetRect) {
                petPanel.setFrame(targetRect, display: false)
            }
            if !petPanel.isVisible {
                petPanel.orderFrontRegardless()
                panel?.orderFrontRegardless()
            }
        } else if petPanel.isVisible {
            petPanel.ignoresMouseEvents = true
            petPanel.orderOut(nil)
        }
    }

    func applyFrame() {
        guard panel != nil else { return }
        let wantsKey = model.expanded && ["clipboard", "launcher", "processes"].contains(model.activeInlineDrawer)
        panel.allowKeyInput = wantsKey
        if wantsKey {
            panel.makeKey()
        }

        let targetRect = rectFor(canvasPanelSize)
        if frameDiffers(panel.frame, targetRect) {
            panel.setFrame(targetRect, display: model.resizing)
        }
        syncPetOverlay()
    }

    private func evaluateMouseHover() {
        guard let screen = screen, panel != nil else { return }
        let mouse = NSEvent.mouseLocation
        let f = screen.frame
        let activeW = model.expanded ? (model.effectiveExpandedWidth + 10) : (model.collapsedWidth + 6)
        let activeH = model.expanded ? (model.effectiveExpandedHeight + 8) : (model.notchH + 4)
        let inside = isQuickMenuOpen || (
            mouse.x >= (f.midX - activeW * 0.5)
            && mouse.x <= (f.midX + activeW * 0.5)
            && mouse.y >= (f.maxY - activeH)
            && mouse.y <= (f.maxY + 4)
        )

        if inside != lastHoverInside {
            lastHoverInside = inside
            model.setHoverDebounced(inside)
        }

        // ВАЖНО: petPanel держит ignoresMouseEvents = true 99.9% времени, чтобы WindowServer никогда не перехватывал
        // клики по острову или кнопкам закрытия окон под ним. Включаем приём мыши ТОЛЬКО прямо над питомцем или мячиком снаружи острова!
        if let petPanel = petPanel {
            var capturePetMouse = false
            if model.petSelection.isEnabled && petPanel.isVisible && !inside {
                if PetWorldService.shared.isBallGrabbed {
                    capturePetMouse = true
                } else {
                    let pf = petPanel.frame
                    if pf.contains(mouse) {
                        let petPoint = CGPoint(x: mouse.x - pf.minX, y: pf.maxY - mouse.y)
                        capturePetMouse = PetWorldService.shared.isInteractiveTarget(at: petPoint)
                    }
                }
            }
            let shouldIgnore = !capturePetMouse
            if petPanel.ignoresMouseEvents != shouldIgnore {
                petPanel.ignoresMouseEvents = shouldIgnore
            }
        }
    }

    private func startHoverMonitors() {
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            self?.evaluateMouseHover()
        }
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self = self else { return }
            self.evaluateMouseHover()
            if self.model.hotkeyOpenHold && !self.lastHoverInside && !self.model.pinned {
                self.model.activeInlineDrawer = ""
                self.model.hotkeyOpenHold = false
            }
        }
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            self?.evaluateMouseHover()
            return event
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self = self, self.model.expanded else { return event }
            if event.keyCode == 53 && !self.model.activeInlineDrawer.isEmpty { // Escape
                self.model.activeInlineDrawer = ""
                self.model.hotkeyOpenHold = false
                return nil
            }
            if self.model.activeInlineDrawer == "launcher" {
                if event.keyCode == 125 { // DownArrow
                    QuickLauncherService.shared.moveSelection(delta: 1)
                    return nil
                } else if event.keyCode == 126 { // UpArrow
                    QuickLauncherService.shared.moveSelection(delta: -1)
                    return nil
                }
            }
            return event
        }
    }

    func showSettings() {
        if settingsWindow == nil {
            let w = NSWindow(
                contentRect: .init(x: 0, y: 0, width: 700, height: 650),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            w.title = "Настройки MyNotch"
            model.loadLog()
            w.contentView = NSHostingView(rootView: SettingsView(m: model))
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        } else {
            model.loadLog()
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func pickScreen() {
        let screens = NSScreen.screens
        if model.monitor >= 0 && model.monitor < screens.count {
            screen = screens[model.monitor]
        } else {
            screen = screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? screens[0]
        }
        let notchH = max(screen.safeAreaInsets.top, 32)
        var notchW: CGFloat = 200
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            notchW = max(120, r.minX - l.maxX)
        }
        model.notchH = notchH
        model.notchW = notchW
    }

    private func focusIslandPanelForTyping() {
        guard let panel = panel else { return }
        panel.allowKeyInput = true
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func registerHotKey() {
        HotKeyService.shared.registerSuite(
            islandPreset: model.hotKeyPreset,
            onToggleIsland: { [weak self] in
                self?.model.pinned.toggle()
            },
            launcherHotKeyEnabled: model.launcherHotKeyOn,
            onToggleLauncher: { [weak self] in
                guard let self = self else { return }
                self.model.toggleDrawerViaHotKey("launcher")
                if self.model.activeInlineDrawer == "launcher" {
                    self.focusIslandPanelForTyping()
                }
            },
            clipboardHotKeyEnabled: model.clipboardHotKeyOn,
            onToggleClipboard: { [weak self] in
                guard let self = self else { return }
                self.model.toggleDrawerViaHotKey("clipboard")
                if self.model.activeInlineDrawer == "clipboard" {
                    self.focusIslandPanelForTyping()
                }
            },
            windowHotKeysEnabled: model.windowHotKeysOn,
            onWindowTile: { [weak self] layout in
                guard let self = self else { return }
                let ok = WindowManagerService.shared.apply(layout: layout)
                if self.model.hudOn {
                    let msg = ok ? layout.shortTitle : "Нужен Унив. доступ"
                    SystemHUDService.shared.presentHUD(
                        SystemHUDOverlay(kind: .agentAlert, level: 1.0, title: msg),
                        duration: 1.4
                    )
                }
            }
        )
    }

    private func setupApplicationMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu(title: "MyNotch")
        appMenu.addItem(withTitle: "Настройки MyNotch…", action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        appMenu.addItem(withTitle: "Свернуть остров", action: #selector(collapseIslandFromMenu), keyEquivalent: "w")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Выйти из MyNotch", action: #selector(quitFromMenu), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        // Стандартное меню «Правка», чтобы ⌘V, ⌘C, ⌘X, ⌘A и ⌘Z работали во всех полях ввода (лаунчер, API-ключи, заметки)
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Правка")
        editMenu.addItem(withTitle: "Отменить", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Повторить", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Вырезать", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Копировать", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Вставить", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Выбрать все", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
    }

    private func syncStatusBarItem() {
        if model.showMenuBarIcon {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                if let btn = item.button {
                    let img = NSImage(systemSymbolName: "rectangle.topthird.inset.filled", accessibilityDescription: "MyNotch")
                        ?? NSImage(systemSymbolName: "waveform", accessibilityDescription: "MyNotch")
                    img?.isTemplate = true
                    btn.image = img
                    btn.toolTip = "MyNotch: управление динамическим островом, настройки и выход"
                }
                let menu = NSMenu(title: "MyNotch")
                menu.delegate = self
                item.menu = menu
                statusItem = item
            }
        } else if let existing = statusItem {
            NSStatusBar.system.removeStatusItem(existing)
            statusItem = nil
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let ver = Updater.shared.currentVersion
        let header = NSMenuItem(title: "MyNotch v\(ver)", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        let pinTitle = model.pinned ? "Открепить и свернуть остров (\(model.hotKeyPreset.title))" : "Показать и закрепить остров (\(model.hotKeyPreset.title))"
        let pinItem = NSMenuItem(title: pinTitle, action: #selector(togglePinFromMenu), keyEquivalent: "")
        pinItem.target = self
        menu.addItem(pinItem)

        let launchItem = NSMenuItem(title: "Лаунчер и калькулятор (⌥Space)", action: #selector(openLauncherFromMenu), keyEquivalent: "")
        launchItem.target = self
        menu.addItem(launchItem)

        let clipItem = NSMenuItem(title: "Буфер обмена и сниппеты (⌥⌘V)", action: #selector(openClipboardFromMenu), keyEquivalent: "")
        clipItem.target = self
        menu.addItem(clipItem)

        let petsTitle = model.petSelection.isEnabled ? "Отключить питомцев вокруг выреза" : "Включить питомцев вокруг выреза"
        let petsItem = NSMenuItem(title: petsTitle, action: #selector(togglePetsFromMenu), keyEquivalent: "")
        petsItem.target = self
        menu.addItem(petsItem)

        menu.addItem(.separator())

        if AppInstallService.shared.locationKind.needsMoveToApplications {
            let moveItem = NSMenuItem(title: "Перенести в «Программы» (/Applications)…", action: #selector(moveToApplicationsFromMenu), keyEquivalent: "")
            moveItem.target = self
            menu.addItem(moveItem)
        }

        LaunchAtLoginService.shared.refreshStatus()
        let loginItem = NSMenuItem(title: "Запускать при входе в систему", action: #selector(toggleLaunchAtLoginFromMenu), keyEquivalent: "")
        loginItem.target = self
        loginItem.state = LaunchAtLoginService.shared.enabled ? .on : .off
        menu.addItem(loginItem)

        let settingsItem = NSMenuItem(title: "Настройки MyNotch…", action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Выйти из MyNotch", action: #selector(quitFromMenu), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func togglePinFromMenu() {
        if model.pinned || model.expanded {
            model.collapseIslandNow()
        } else {
            model.pinned = true
        }
    }

    @objc private func collapseIslandFromMenu() {
        if let sw = settingsWindow, sw.isKeyWindow {
            sw.close()
        } else {
            model.collapseIslandNow()
        }
    }

    @objc private func openLauncherFromMenu() {
        model.toggleDrawerViaHotKey("launcher")
        if model.activeInlineDrawer == "launcher" {
            focusIslandPanelForTyping()
        }
    }

    @objc private func openClipboardFromMenu() {
        model.toggleDrawerViaHotKey("clipboard")
        if model.activeInlineDrawer == "clipboard" {
            focusIslandPanelForTyping()
        }
    }

    @objc private func togglePetsFromMenu() {
        model.petModeRaw = model.petSelection.isEnabled ? PetSelection.off.rawValue : PetSelection.both.rawValue
    }

    @objc private func toggleLaunchAtLoginFromMenu() {
        let next = !LaunchAtLoginService.shared.enabled
        _ = LaunchAtLoginService.shared.setEnabled(next)
    }

    @objc private func moveToApplicationsFromMenu() {
        _ = AppInstallService.shared.installToApplicationsAndRelaunch()
    }

    @objc private func openSettingsFromMenu() {
        showSettings()
    }

    @objc private func quitFromMenu() {
        NSApp.terminate(nil)
    }

    private func showIslandQuickPowerMenu() {
        guard let panel = panel, let contentView = panel.contentView else { return }
        let menu = NSMenu(title: "MyNotch")
        menuNeedsUpdate(menu)
        isQuickMenuOpen = true
        let mouseInWindow = panel.convertPoint(fromScreen: NSEvent.mouseLocation)
        let mouseInView = contentView.convert(mouseInWindow, from: nil)
        let anchor = NSPoint(x: mouseInView.x, y: mouseInView.y + (contentView.isFlipped ? 10 : -10))
        _ = menu.popUp(positioning: nil, at: anchor, in: contentView)
        isQuickMenuOpen = false
        evaluateMouseHover()
    }

    private func promptMoveToApplicationsIfNeeded() {
        let loc = AppInstallService.shared.locationKind
        guard loc.needsMoveToApplications else { return }
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Перенести MyNotch в папку «Программы»?"
        alert.informativeText = "Сейчас MyNotch запущен из временной папки или образа диска, поэтому после перезагрузки Mac приложение может пропасть. Перенести его в /Applications и включить автозапуск?"
        alert.addButton(withTitle: "Перенести в Программы и включить автозапуск")
        alert.addButton(withTitle: "Позже")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            _ = AppInstallService.shared.installToApplicationsAndRelaunch()
        }
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupApplicationMainMenu()
        LaunchAtLoginService.shared.configureDefaultOnFirstInstallIfNeeded()
        pickScreen()

        // Слой 1 (.statusBar + 1): питомцы вокруг острова. По умолчанию ignoresMouseEvents = true, чтобы НИКОГДА не блокировать клики!
        petPanel = NSPanel(
            contentRect: rectFor(NSSize(width: 520, height: 80)),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        petPanel.level = .statusBar + 1
        petPanel.hidesOnDeactivate = false
        petPanel.backgroundColor = .clear
        petPanel.isOpaque = false
        petPanel.hasShadow = false
        petPanel.ignoresMouseEvents = true
        petPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        petPanel.contentView = PetInteractiveHostingView(rootView: PetOverlayView(m: model))

        // Слой 2 (.statusBar + 2): сам динамический остров ВСЕГДА поверх питомцев и мячика, принимает 100% кликов с первого раза
        panel = IslandPanel(
            contentRect: rectFor(canvasPanelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar + 2
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let hosting = IslandHostingView(rootView: IslandView(
            m: model,
            onOpenSettings: { [weak self] in
                self?.showSettings()
            },
            onOpenPowerMenu: { [weak self] in
                self?.showIslandQuickPowerMenu()
            }
        ))
        hosting.model = model
        hosting.onPointerEvent = { [weak self] in self?.evaluateMouseHover() }
        panel.contentView = hosting

        model.onChange = { [weak self] in self?.applyFrame() }
        model.onPetsChange = { [weak self] in self?.syncPetOverlay() }
        model.onMenuBarChange = { [weak self] in self?.syncStatusBarItem() }
        model.onScreenChange = { [weak self] in
            guard let self = self else { return }
            self.pickScreen()
            self.panel.setFrame(self.rectFor(self.canvasPanelSize), display: true)
            self.syncPetOverlay()
        }
        model.onHotKeyChange = { [weak self] in self?.registerHotKey() }

        startHoverMonitors()

        SystemHUDService.shared.onHUDVisibilityChange = { [weak self] in
            self?.applyFrame()
        }
        SystemHUDService.shared.start()

        FileTrayService.shared.onDragNearNotchChanged = { [weak self] near in
            self?.model.dragHover = near
        }
        FileTrayService.shared.startGlobalDragMonitor { [weak self] in self?.screen }

        AgentStatusService.shared.onAttentionTransition = { [weak self] st in
            guard let self = self, self.model.agentStatusOn else { return }
            if self.model.hudOn {
                SystemHUDService.shared.presentHUD(
                    SystemHUDOverlay(kind: .agentAlert, level: 1.0, title: "\(st.agentName): \(st.state.badgeTitle)"),
                    duration: 3.0
                )
            }
            if self.model.petSelection.isEnabled {
                PetWorldService.shared.celebrateAgentEvent(agentName: st.agentName)
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.model.onScreenChange?()
        }

        syncPetOverlay()
        applyFrame()
        panel.orderFrontRegardless()
        syncStatusBarItem()

        Notifier.setup()
        WindowManagerService.shared.startTrackingActiveApps()
        registerHotKey()
        if model.calendarOn { CalendarService.shared.enable() }
        if model.devicesOn { DevicesService.shared.start() }
        if model.localServersOn { LocalServersService.shared.start() }
        if model.clipboardOn { _ = ClipboardNotesService.shared.restoreLatestToSystemPasteboardIfEmpty() }
        QuotaService.shared.startPeriodicSync()

        if AppInstallService.shared.locationKind.needsMoveToApplications {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.promptMoveToApplicationsIfNeeded()
            }
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self, self.model.updatesOn else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6.0) {
                Updater.shared.check(isQuietNow: self.model.isQuietHourNow)
            }
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
