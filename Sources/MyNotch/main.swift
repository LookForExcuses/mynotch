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
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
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

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    var panel: IslandPanel!
    var petPanel: NSPanel!
    var statusItem: NSStatusItem?
    var statusPopover: NSPopover?
    var settingsWindow: NSWindow?
    let model = Model()
    var screen: NSScreen!

    private var globalMouseMonitor: Any?
    private var globalClickMonitor: Any?
    private var localMouseMonitor: Any?
    private var localKeyMonitor: Any?
    private var collapseShrinkWorkItem: DispatchWorkItem?
    private var lastHoverInside = false
    private var isQuickMenuOpen = false

    /// Свёрнутый размер окна острова (`height <= 60 pt`): Snowtop не вырезает снег под свёрнутым островом.
    var collapsedPanelSize: NSSize {
        Model.collapsedPanelSize(collapsedWidth: model.collapsedWidth, notchHeight: model.notchH)
    }

    /// Точный размер окна раскрытого острова без лишних прозрачных полей.
    var expandedPanelSize: NSSize {
        Model.expandedPanelSize(expandedWidth: model.effectiveExpandedWidth, expandedHeight: model.effectiveExpandedHeight)
    }

    var isIslandSurfaceVisibleNow: Bool {
        model.shouldDisplayIslandSurface(fullscreenOrGameActive: FullscreenGameDetector.shared.isFullscreenOrGameActive)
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

    private func syncWindowCollectionBehavior() {
        guard panel != nil, petPanel != nil else { return }
        let desired: NSWindow.CollectionBehavior = (model.autoHideInGames && !model.summonedByButton)
            ? [.canJoinAllSpaces, .stationary, .fullScreenNone]
            : [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        if panel.collectionBehavior != desired {
            panel.collectionBehavior = desired
        }
        if petPanel.collectionBehavior != desired {
            petPanel.collectionBehavior = desired
        }
    }

    func syncPetOverlay() {
        let islandW: CGFloat = model.expanded ? model.effectiveExpandedWidth : model.collapsedWidth
        let maxIslandW = max(model.effectiveExpandedWidth, model.collapsedWidth)
        let fixedPetW = ceil(maxIslandW + 2 * PetPerimeterGeometry.shoulderWidth)
        // ВАЖНО: высота холста питомцев всегда строго < 60 pt (54..59 pt), чтобы Snowtop никогда не вырезал снег под ним
        let snowSafePetH = PetPerimeterGeometry.snowSafeShoulderCanvasHeight(notchHeight: model.notchH)

        let geom = PetPerimeterGeometry(
            islandWidth: islandW,
            islandHeight: model.notchH,
            notchHeight: model.notchH,
            canvasWidthOverride: fixedPetW,
            canvasHeightOverride: snowSafePetH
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
        syncWindowCollectionBehavior()
        if model.petSelection.isEnabled && isIslandSurfaceVisibleNow {
            let targetRect = rectFor(NSSize(width: geom.canvasWidth, height: geom.canvasHeight))
            if frameDiffers(petPanel.frame, targetRect) {
                petPanel.setFrame(targetRect, display: false)
            }
            if !petPanel.isVisible {
                petPanel.orderFrontRegardless()
                if panel?.isVisible == true {
                    panel?.orderFrontRegardless()
                }
            }
        } else if petPanel.isVisible {
            petPanel.ignoresMouseEvents = true
            petPanel.orderOut(nil)
        }
    }

    private func scheduleCollapsedFrameShrink(delay: TimeInterval = 0.34) {
        collapseShrinkWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self, let panel = self.panel else { return }
            guard !self.model.expanded && !self.model.resizing && !self.lastHoverInside else { return }
            let targetRect = self.rectFor(self.collapsedPanelSize)
            if self.frameDiffers(panel.frame, targetRect) {
                panel.setFrame(targetRect, display: false)
            }
        }
        collapseShrinkWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    func applyFrame() {
        guard panel != nil else { return }
        syncWindowCollectionBehavior()

        guard isIslandSurfaceVisibleNow else {
            collapseShrinkWorkItem?.cancel()
            panel.allowKeyInput = false
            lastHoverInside = false
            RoundBottomCornersController.shared.hide()
            if panel.isVisible {
                panel.orderOut(nil)
            }
            if let petPanel = petPanel, petPanel.isVisible {
                petPanel.ignoresMouseEvents = true
                petPanel.orderOut(nil)
            }
            return
        }

        let wantsKey = model.expanded && (
            model.workspace == .shelf
            || model.workspace == .studio
            || ["clipboard", "launcher", "processes"].contains(model.activeInlineDrawer)
        )
        panel.allowKeyInput = wantsKey

        if model.expanded {
            collapseShrinkWorkItem?.cancel()
            let targetRect = rectFor(expandedPanelSize)
            if frameDiffers(panel.frame, targetRect) {
                // Никогда не передаём display: true на каждом пикселе перетаскивания, чтобы не блокировать ресайз
                panel.setFrame(targetRect, display: false)
            }
        } else {
            let collapsedRect = rectFor(collapsedPanelSize)
            if !panel.isVisible || panel.frame.width < collapsedRect.width || panel.frame.height < collapsedRect.height {
                collapseShrinkWorkItem?.cancel()
                panel.setFrame(collapsedRect, display: false)
            } else if frameDiffers(panel.frame, collapsedRect) {
                scheduleCollapsedFrameShrink(delay: 0.34)
            }
        }

        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
        if wantsKey && !model.resizing {
            panel.makeKey()
        }
        if !model.resizing {
            syncPetOverlay()
            RoundBottomCornersController.shared.sync(
                enabled: model.roundBottomCornersOn,
                screen: screen,
                radius: 14,
                autoHideInGames: model.autoHideInGames
            )
        }
    }

    private func evaluateMouseHover() {
        guard let screen = screen, panel != nil else { return }
        let gameOrFS = FullscreenGameDetector.shared.isFullscreenOrGameActive
        guard model.shouldAllowHoverExpansion(fullscreenOrGameActive: gameOrFS) else {
            if lastHoverInside {
                lastHoverInside = false
                model.setHoverDebounced(false)
            }
            if let petPanel = petPanel, !petPanel.ignoresMouseEvents {
                petPanel.ignoresMouseEvents = true
            }
            return
        }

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
            if inside && !model.expanded {
                // Заранее выделяем размер окна до старта 80мс пружины, чтобы анимация шла в 120fps с 0 вызовов setFrame
                collapseShrinkWorkItem?.cancel()
                let expRect = rectFor(expandedPanelSize)
                if frameDiffers(panel.frame, expRect) {
                    panel.setFrame(expRect, display: false)
                }
            } else if !inside && !model.expanded {
                scheduleCollapsedFrameShrink(delay: 0.16)
            }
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
                contentRect: .init(x: 0, y: 0, width: 780, height: 650),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            w.title = "Настройки MyNotch"
            w.delegate = self
            model.loadLog()
            w.contentView = NSHostingView(rootView: SettingsView(m: model))
            w.isReleasedWhenClosed = false
            settingsWindow = w
        } else {
            model.loadLog()
        }

        if let w = settingsWindow, let scr = screen {
            let vis = scr.visibleFrame
            let winSize = w.frame.size
            let topReserved = max(248, model.effectiveExpandedHeight) + 14
            let targetX = round(scr.frame.midX - winSize.width * 0.5)
            let targetY = max(round(vis.minY + 12), round(scr.frame.maxY - topReserved - winSize.height))
            w.setFrameOrigin(NSPoint(x: targetX, y: targetY))
        }

        model.settingsPreviewActive = true
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if let closed = notification.object as? NSWindow, closed === settingsWindow {
            model.settingsPreviewActive = false
        }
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
                guard let self = self else { return }
                self.model.handlePrimaryIslandButton(
                    fullscreenOrGameActive: FullscreenGameDetector.shared.isFullscreenOrGameActive
                )
            },
            hidePreset: model.hideHotKeyPreset,
            onToggleHideIsland: { [weak self] in
                self?.model.toggleManualIslandHidden()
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
                if self.model.hudOn && self.isIslandSurfaceVisibleNow {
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
        appMenu.addItem(withTitle: "Проверить обновления…", action: #selector(checkUpdatesFromMenu), keyEquivalent: "u")
        appMenu.addItem(withTitle: "Поддержать разработку (Крипта и Stars)…", action: #selector(openDonateFromMenu), keyEquivalent: "")
        appMenu.addItem(withTitle: "Telegram автора (@aidevsecopsbot)", action: #selector(openAuthorTelegramFromMenu), keyEquivalent: "")
        appMenu.addItem(withTitle: "Сайт и блог автора (labsnotes.xyz)", action: #selector(openAuthorBlogFromMenu), keyEquivalent: "")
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
                    btn.toolTip = "MyNotch: клик — пульт Control Center, правый клик — меню"
                    btn.target = self
                    btn.action = #selector(handleStatusItemClick(_:))
                    btn.sendAction(on: [.leftMouseUp, .rightMouseUp])
                }
                statusItem = item
            }
        } else {
            statusPopover?.performClose(nil)
            if let existing = statusItem {
                NSStatusBar.system.removeStatusItem(existing)
                statusItem = nil
            }
        }
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        let ev = NSApp.currentEvent
        let isRightClick = ev?.type == .rightMouseUp || (ev?.modifierFlags.contains(.control) == true)
        if !isRightClick && model.menuBarPopoverOn {
            toggleStatusPopover(relativeTo: sender)
        } else {
            showClassicStatusMenu()
        }
    }

    private func toggleStatusPopover(relativeTo button: NSStatusBarButton) {
        if let pop = statusPopover, pop.isShown {
            pop.performClose(nil)
            return
        }
        let pop = statusPopover ?? {
            let p = NSPopover()
            p.behavior = .transient
            p.animates = true
            statusPopover = p
            return p
        }()
        pop.contentViewController = NSHostingController(
            rootView: MenuBarPopoverView(
                m: model,
                onOpenSettings: { [weak self] in self?.showSettings() },
                onShowClassicMenu: { [weak self] in self?.showClassicStatusMenu() },
                onClosePopover: { [weak pop] in pop?.performClose(nil) }
            )
        )
        NSApp.activate(ignoringOtherApps: true)
        pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    private func showClassicStatusMenu() {
        guard let item = statusItem, let btn = item.button else { return }
        let menu = NSMenu(title: "MyNotch")
        menuNeedsUpdate(menu)
        item.menu = menu
        btn.performClick(nil)
        item.menu = nil
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let ver = Updater.shared.currentVersion
        let header = NSMenuItem(title: "MyNotch v\(ver)", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        let updTitle: String = {
            if Updater.shared.installing {
                return "Обновление устанавливается…"
            }
            if Updater.shared.checking {
                return "Проверяю актуальность сборки…"
            }
            if Updater.shared.updateAvailable, let latest = Updater.shared.latestVersion {
                return "Установить обновление \(latest) и перезапустить"
            }
            return "Проверить обновления и обновиться…"
        }()
        let updItem = NSMenuItem(title: updTitle, action: #selector(checkUpdatesFromMenu), keyEquivalent: "u")
        updItem.target = self
        updItem.isEnabled = !Updater.shared.installing && !Updater.shared.checking
        menu.addItem(updItem)

        let rebuildItem = NSMenuItem(title: "Пересобрать и переустановить актуальную сборку", action: #selector(forceRebuildFromMenu), keyEquivalent: "")
        rebuildItem.target = self
        rebuildItem.isEnabled = !Updater.shared.installing && !Updater.shared.checking
        menu.addItem(rebuildItem)

        menu.addItem(.separator())

        let pinTitle = (!isIslandSurfaceVisibleNow || (!model.pinned && !model.expanded))
            ? "Показать и закрепить остров (\(model.hotKeyPreset.title))"
            : "Открепить и свернуть остров (\(model.hotKeyPreset.title))"
        let pinItem = NSMenuItem(title: pinTitle, action: #selector(togglePinFromMenu), keyEquivalent: "")
        pinItem.target = self
        menu.addItem(pinItem)

        let hideShortcutHint = model.hideHotKeyPreset == .disabled ? "" : " (\(model.hideHotKeyPreset.title))"
        let hideTitle = model.islandHidden
            ? "Вернуть остров на экран\(hideShortcutHint)"
            : "Скрыть остров с экрана\(hideShortcutHint)"
        let hideItem = NSMenuItem(title: hideTitle, action: #selector(toggleHideIslandFromMenu), keyEquivalent: "")
        hideItem.target = self
        menu.addItem(hideItem)

        let buttonOnlyItem = NSMenuItem(title: "Показывать остров только по кнопке (\(model.hotKeyPreset.title))", action: #selector(toggleButtonOnlyModeFromMenu), keyEquivalent: "")
        buttonOnlyItem.target = self
        buttonOnlyItem.state = model.showOnlyOnHotKey ? .on : .off
        menu.addItem(buttonOnlyItem)

        let gameReason = FullscreenGameDetector.shared.isFullscreenOrGameActive && !FullscreenGameDetector.shared.activeReason.isEmpty
            ? " · \(FullscreenGameDetector.shared.activeReason)"
            : ""
        let gameItem = NSMenuItem(title: "Автоскрытие в играх и полном экране\(gameReason)", action: #selector(toggleAutoHideInGamesFromMenu), keyEquivalent: "")
        gameItem.target = self
        gameItem.state = model.autoHideInGames ? .on : .off
        menu.addItem(gameItem)

        menu.addItem(.separator())

        let launchItem = NSMenuItem(title: "Лаунчер и калькулятор (⌥Space)", action: #selector(openLauncherFromMenu), keyEquivalent: "")
        launchItem.target = self
        menu.addItem(launchItem)

        let clipItem = NSMenuItem(title: "Буфер обмена и сниппеты (⌥⌘V)", action: #selector(openClipboardFromMenu), keyEquivalent: "")
        clipItem.target = self
        menu.addItem(clipItem)

        let archiveItem = NSMenuItem(title: "Весь архив буфера обмена…", action: #selector(openClipboardArchiveFromMenu), keyEquivalent: "")
        archiveItem.target = self
        menu.addItem(archiveItem)

        let webDropItem = NSMenuItem(title: WebDropService.shared.isRunning ? "WebDrop с iPhone (QR · ON)" : "WebDrop с iPhone (QR)…", action: #selector(openWebDropFromMenu), keyEquivalent: "")
        webDropItem.target = self
        menu.addItem(webDropItem)

        let lockDeskItem = NSMenuItem(title: "Экран ожидания Lock Desk…", action: #selector(openLockDeskFromMenu), keyEquivalent: "")
        lockDeskItem.target = self
        menu.addItem(lockDeskItem)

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

        let donateItem = NSMenuItem(title: "Поддержать проект (Крипта и Stars)…", action: #selector(openDonateFromMenu), keyEquivalent: "")
        donateItem.target = self
        menu.addItem(donateItem)

        let linksParent = NSMenuItem(title: "Сайт и соцсети автора", action: nil, keyEquivalent: "")
        let linksSub = NSMenu(title: "Сайт и соцсети автора")
        let siteMyNotch = NSMenuItem(title: "Сайт MyNotch (mynotch.vercel.app)", action: #selector(openMyNotchSiteFromMenu), keyEquivalent: "")
        siteMyNotch.target = self
        linksSub.addItem(siteMyNotch)
        let siteBlog = NSMenuItem(title: "Инженерный блог (labsnotes.xyz)", action: #selector(openAuthorBlogFromMenu), keyEquivalent: "")
        siteBlog.target = self
        linksSub.addItem(siteBlog)
        let siteWorkshop = NSMenuItem(title: "Мастерская SYNAPSE (workshop.labsnotes.xyz)", action: #selector(openWorkshopFromMenu), keyEquivalent: "")
        siteWorkshop.target = self
        linksSub.addItem(siteWorkshop)
        linksSub.addItem(.separator())
        let tgItem = NSMenuItem(title: "Telegram: @aidevsecopsbot", action: #selector(openAuthorTelegramFromMenu), keyEquivalent: "")
        tgItem.target = self
        linksSub.addItem(tgItem)
        let xItem = NSMenuItem(title: "X (Twitter): @ViceBuilder", action: #selector(openAuthorXFromMenu), keyEquivalent: "")
        xItem.target = self
        linksSub.addItem(xItem)
        let ghItem = NSMenuItem(title: "GitHub: @LookForExcuses", action: #selector(openAuthorGitHubFromMenu), keyEquivalent: "")
        ghItem.target = self
        linksSub.addItem(ghItem)
        linksParent.submenu = linksSub
        menu.addItem(linksParent)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Выйти из MyNotch", action: #selector(quitFromMenu), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func togglePinFromMenu() {
        model.handlePrimaryIslandButton(
            fullscreenOrGameActive: FullscreenGameDetector.shared.isFullscreenOrGameActive
        )
    }

    @objc private func toggleHideIslandFromMenu() {
        model.toggleManualIslandHidden()
    }

    @objc private func toggleButtonOnlyModeFromMenu() {
        model.showOnlyOnHotKey.toggle()
    }

    @objc private func toggleAutoHideInGamesFromMenu() {
        model.autoHideInGames.toggle()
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
        if model.workspace == .shelf || model.activeInlineDrawer == "clipboard" {
            focusIslandPanelForTyping()
        }
    }

    @objc private func openClipboardArchiveFromMenu() {
        ClipboardArchiveWindowController.shared.present(model: model)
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

    @objc private func checkUpdatesFromMenu() {
        if Updater.shared.updateAvailable {
            Updater.shared.installUpdate()
        } else {
            Updater.shared.checkAndAutoInstallIfNewer()
        }
    }

    @objc private func forceRebuildFromMenu() {
        Updater.shared.installUpdate(force: true)
    }

    @objc private func openSettingsFromMenu() {
        showSettings()
    }

    @objc private func openDonateFromMenu() {
        SettingsFormState.shared.openSupportSection()
        showSettings()
    }

    @objc private func openMyNotchSiteFromMenu() {
        NSWorkspace.shared.open(AuthorLinks.mynotchSite)
    }

    @objc private func openAuthorBlogFromMenu() {
        NSWorkspace.shared.open(AuthorLinks.blogSite)
    }

    @objc private func openWorkshopFromMenu() {
        NSWorkspace.shared.open(AuthorLinks.workshopSite)
    }

    @objc private func openAuthorTelegramFromMenu() {
        NSWorkspace.shared.open(AuthorLinks.telegramFunnel)
    }

    @objc private func openAuthorXFromMenu() {
        NSWorkspace.shared.open(AuthorLinks.xProfile)
    }

    @objc private func openAuthorGitHubFromMenu() {
        NSWorkspace.shared.open(AuthorLinks.githubProfile)
    }

    @objc private func quitFromMenu() {
        NSApp.terminate(nil)
    }

    @objc private func openWebDropFromMenu() {
        model.selectWorkspace(.shelf)
        model.toggleDrawer("webdrop")
        model.pinned = true
        applyFrame()
    }

    @objc private func openLockDeskFromMenu() {
        LockDeskController.shared.present(model: model, screen: screen)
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

        // Слой 1 (.statusBar + 1): питомцы вокруг острова. Высота строго < 60 pt, чтобы не перекрывать снег Snowtop!
        let initialPetH = PetPerimeterGeometry.snowSafeShoulderCanvasHeight(notchHeight: model.notchH)
        petPanel = NSPanel(
            contentRect: rectFor(NSSize(width: 520, height: initialPetH)),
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
        petPanel.collectionBehavior = model.autoHideInGames
            ? [.canJoinAllSpaces, .stationary, .fullScreenNone]
            : [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        petPanel.contentView = PetInteractiveHostingView(rootView: PetOverlayView(m: model))

        // Слой 2 (.statusBar + 2): сам динамический остров (в свёрнутом виде высота = notchH + 2 <= 60 pt)
        panel = IslandPanel(
            contentRect: rectFor(model.expanded ? expandedPanelSize : collapsedPanelSize),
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
        panel.acceptsMouseMovedEvents = false
        panel.collectionBehavior = model.autoHideInGames
            ? [.canJoinAllSpaces, .stationary, .fullScreenNone]
            : [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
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
        model.onVisibilityChange = { [weak self] in self?.applyFrame() }
        model.onPetsChange = { [weak self] in self?.syncPetOverlay() }
        model.onMenuBarChange = { [weak self] in self?.syncStatusBarItem() }
        model.onScreenChange = { [weak self] in
            guard let self = self else { return }
            self.pickScreen()
            FullscreenGameDetector.shared.refreshNow()
            let targetSize = self.model.expanded ? self.expandedPanelSize : self.collapsedPanelSize
            self.panel.setFrame(self.rectFor(targetSize), display: true)
            self.applyFrame()
        }
        model.onHotKeyChange = { [weak self] in self?.registerHotKey() }

        FullscreenGameDetector.shared.onStateChanged = { [weak self] active in
            guard let self = self else { return }
            if active && self.model.autoHideInGames && !self.model.summonedByButton && self.model.expanded {
                self.model.collapseIslandNow()
            }
            self.applyFrame()
        }
        FullscreenGameDetector.shared.start { [weak self] in self?.screen }

        startHoverMonitors()

        SystemHUDService.shared.onHUDVisibilityChange = { [weak self] in
            self?.applyFrame()
        }
        Updater.shared.onBannerVisibilityChange = { [weak self] in
            self?.applyFrame()
        }
        SystemHUDService.shared.start()

        FileTrayService.shared.shakeToShelfEnabled = model.shakeToShelfOn
        FileTrayService.shared.onShakeDetected = { [weak self] in
            guard let self = self else { return }
            ClipboardNotesService.shared.showSnippetsTab = false
            ClipboardNotesService.shared.filterKind = .shelf
            self.model.selectWorkspace(.shelf)
            self.model.dragHover = true
        }
        FileTrayService.shared.onDragNearNotchChanged = { [weak self] near in
            self?.model.dragHover = near
        }
        FileTrayService.shared.startGlobalDragMonitor { [weak self] in self?.screen }

        WebDropService.shared.onFileReceived = { url in
            FileTrayService.shared.addFileURL(url)
        }
        WebDropService.shared.onTextReceived = { text in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            ClipboardNotesService.shared.forceCaptureCurrentPasteboard()
        }
        LockDeskController.shared.startIdleMonitor(model: model) { [weak self] in self?.screen }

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
        if isIslandSurfaceVisibleNow {
            panel.orderFrontRegardless()
        }
        syncStatusBarItem()

        Notifier.setup()
        QuickLauncherService.shared.onOpenDonateSettings = { [weak self] in
            self?.openDonateFromMenu()
        }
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

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if model.islandHidden {
            model.islandHidden = false
        }
        model.summonedByButton = true
        model.pinned = true
        applyFrame()
        return true
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
