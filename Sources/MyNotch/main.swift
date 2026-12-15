import SwiftUI
import AppKit
import MyNotchCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    var panel: NSPanel!
    var settingsWindow: NSWindow?
    let model = Model()
    var screen: NSScreen!
    var small = NSSize.zero

    func rectFor(_ size: NSSize) -> NSRect {
        let f = screen.frame
        return NSRect(x: f.midX - size.width / 2, y: f.maxY - size.height, width: size.width, height: size.height)
    }

    func applyFrame() {
        guard panel != nil else { return }
        if model.expanded {
            panel.setFrame(rectFor(NSSize(width: model.width, height: model.height)), display: true)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                if !self.model.expanded {
                    self.panel.setFrame(self.rectFor(self.small), display: true)
                }
            }
        }
    }

    func showSettings() {
        if settingsWindow == nil {
            let w = NSWindow(
                contentRect: .init(x: 0, y: 0, width: 600, height: 680),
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
        small = NSSize(width: notchW + 4, height: notchH)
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
            contentRect: rectFor(small),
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

        model.onChange = { [weak self] in self?.applyFrame() }
        model.onScreenChange = { [weak self] in
            guard let self = self else { return }
            self.pickScreen()
            let target = self.model.expanded ? NSSize(width: self.model.width, height: self.model.height) : self.small
            self.panel.setFrame(self.rectFor(target), display: true)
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

        Notifier.setup()
        registerHotKey()
        if model.calendarOn { CalendarService.shared.enable() }
        if model.devicesOn { DevicesService.shared.start() }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
