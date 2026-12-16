import SwiftUI
import AppKit
import MyNotchCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    var panel: NSPanel!
    var petPanel: NSPanel!
    var settingsWindow: NSWindow?
    let model = Model()
    var screen: NSScreen!

    var collapsedSize: NSSize {
        NSSize(width: model.collapsedWidth + 6, height: model.notchH)
    }

    var expandedPanelSize: NSSize {
        NSSize(width: model.width + 16, height: Double(model.effectiveExpandedHeight))
    }

    func rectFor(_ size: NSSize) -> NSRect {
        let f = screen.frame
        return NSRect(x: f.midX - size.width / 2, y: f.maxY - size.height, width: size.width, height: size.height)
    }

    func syncPetOverlay() {
        let islandW: CGFloat = model.expanded ? CGFloat(model.width) : model.collapsedWidth
        let islandH: CGFloat = model.expanded ? model.effectiveExpandedHeight : model.notchH
        let geom = PetPerimeterGeometry(islandWidth: islandW, islandHeight: islandH, notchHeight: model.notchH)
        let cfg = PetWorldConfig(
            selection: model.petSelection,
            foodEnabled: model.petFoodEnabled,
            foodKind: model.petFood,
            ballEnabled: model.petBallEnabled,
            propsEnabled: model.petPropsEnabled,
            pace: model.petPace,
            scale: CGFloat(model.petScale)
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
                contentRect: .init(x: 0, y: 0, width: 690, height: 640),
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

        panel = NSPanel(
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

        // Прозрачный клик-сквозной оверлей для питомцев вокруг динамического острова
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
        petPanel.ignoresMouseEvents = true
        petPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        petPanel.contentView = NSHostingView(rootView: PetOverlayView(m: model))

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
        QuotaService.shared.startPeriodicSync()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
