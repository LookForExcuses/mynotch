import SwiftUI
import AppKit
import MyNotchCore

/// Панель острова, умеющая временно принимать фокус клавиатуры, когда открыта панель быстрых заметок (Scratchpad).
final class IslandPanel: NSPanel {
    var allowKeyInput = false
    override var canBecomeKey: Bool { allowKeyInput }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var panel: IslandPanel!
    var petPanel: NSPanel!
    var settingsWindow: NSWindow?
    let model = Model()
    var screen: NSScreen!

    var collapsedSize: NSSize {
        NSSize(width: model.collapsedWidth + 6, height: model.notchH)
    }

    var expandedPanelSize: NSSize {
        NSSize(width: Double(model.effectiveExpandedWidth) + 16, height: Double(model.effectiveExpandedHeight))
    }

    func rectFor(_ size: NSSize) -> NSRect {
        let f = screen.frame
        return NSRect(x: f.midX - size.width / 2, y: f.maxY - size.height, width: size.width, height: size.height)
    }

    func syncPetOverlay() {
        let islandW: CGFloat = model.expanded ? model.effectiveExpandedWidth : model.collapsedWidth
        let islandH: CGFloat = model.expanded ? model.effectiveExpandedHeight : model.notchH
        let geom = PetPerimeterGeometry(islandWidth: islandW, islandHeight: islandH, notchHeight: model.notchH)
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
            petPanel.setFrame(rectFor(NSSize(width: geom.canvasWidth, height: geom.canvasHeight)), display: true)
            petPanel.orderFrontRegardless()
        } else {
            petPanel.orderOut(nil)
        }
    }

    func applyFrame() {
        guard panel != nil else { return }
        let wantsKey = model.expanded && model.activeInlineDrawer == "clipboard"
        panel.allowKeyInput = wantsKey
        if wantsKey {
            panel.makeKey()
        }

        if model.expanded {
            panel.setFrame(rectFor(expandedPanelSize), display: true)
        } else {
            let target = collapsedSize
            if panel.frame.width < target.width {
                panel.setFrame(rectFor(target), display: true)
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    if !self.model.expanded {
                        self.panel.setFrame(self.rectFor(self.collapsedSize), display: true)
                    }
                }
            }
        }
        syncPetOverlay()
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

    func registerHotKey() {
        HotKeyService.shared.register(preset: model.hotKeyPreset) { [weak self] in
            self?.model.pinned.toggle()
        }
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.accessory)
        pickScreen()

        panel = IslandPanel(
            contentRect: rectFor(collapsedSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar + 1
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = NSHostingView(rootView: IslandView(m: model, onOpenSettings: { [weak self] in
            self?.showSettings()
        }))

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
            let target = self.model.expanded ? self.expandedPanelSize : self.collapsedSize
            self.panel.setFrame(self.rectFor(target), display: true)
            self.syncPetOverlay()
        }
        model.onHotKeyChange = { [weak self] in self?.registerHotKey() }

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
        registerHotKey()
        if model.calendarOn { CalendarService.shared.enable() }
        if model.devicesOn { DevicesService.shared.start() }
        if model.localServersOn { LocalServersService.shared.start() }
        QuotaService.shared.startPeriodicSync()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
