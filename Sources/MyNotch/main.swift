import SwiftUI
import AppKit
import MyNotchCore

/// Панель острова, умеющая временно принимать фокус клавиатуры, когда открыта панель быстрых заметок (Scratchpad).
final class IslandPanel: NSPanel {
    var allowKeyInput = false
    override var canBecomeKey: Bool { allowKeyInput }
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

final class AppDelegate: NSObject, NSApplicationDelegate {
    var panel: IslandPanel!
    var petPanel: NSPanel!
    var settingsWindow: NSWindow?
    let model = Model()
    var screen: NSScreen!

    private var globalMouseMonitor: Any?
    private var globalClickMonitor: Any?
    private var localMouseMonitor: Any?
    private var localKeyMonitor: Any?
    private var lastHoverInside = false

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
            }
        } else if petPanel.isVisible {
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
        let inside = mouse.x >= (f.midX - activeW * 0.5)
            && mouse.x <= (f.midX + activeW * 0.5)
            && mouse.y >= (f.maxY - activeH)
            && mouse.y <= (f.maxY + 4)

        if inside != lastHoverInside {
            lastHoverInside = inside
            model.setHoverDebounced(inside)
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

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.accessory)
        pickScreen()

        panel = IslandPanel(
            contentRect: rectFor(canvasPanelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar + 1
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let hosting = IslandHostingView(rootView: IslandView(m: model, onOpenSettings: { [weak self] in
            self?.showSettings()
        }))
        hosting.model = model
        hosting.onPointerEvent = { [weak self] in self?.evaluateMouseHover() }
        panel.contentView = hosting

        // Интерактивный оверлей питомцев: пропускает 99% кликов, но позволяет гладить питомцев и бросать мячик мышкой
        petPanel = NSPanel(
            contentRect: rectFor(NSSize(width: 520, height: 80)),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        petPanel.level = .statusBar + 2
        petPanel.backgroundColor = .clear
        petPanel.isOpaque = false
        petPanel.hasShadow = false
        petPanel.ignoresMouseEvents = false
        petPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        petPanel.contentView = PetInteractiveHostingView(rootView: PetOverlayView(m: model))

        model.onChange = { [weak self] in self?.applyFrame() }
        model.onPetsChange = { [weak self] in self?.syncPetOverlay() }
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

        applyFrame()
        panel.orderFrontRegardless()
        syncPetOverlay()

        Notifier.setup()
        WindowManagerService.shared.startTrackingActiveApps()
        registerHotKey()
        if model.calendarOn { CalendarService.shared.enable() }
        if model.devicesOn { DevicesService.shared.start() }
        if model.localServersOn { LocalServersService.shared.start() }
        if model.clipboardOn { _ = ClipboardNotesService.shared.restoreLatestToSystemPasteboardIfEmpty() }
        QuotaService.shared.startPeriodicSync()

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
