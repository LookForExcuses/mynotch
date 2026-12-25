import Foundation
import SwiftUI
import AppKit
import LocalAuthentication
import CoreGraphics

// MARK: - Lock Desk Idle Evaluator (Pure & Testable)

public enum LockDeskIdleLogic {
    public static func shouldAutoEngage(
        idleSeconds: TimeInterval,
        thresholdMinutes: Int,
        enabled: Bool,
        alreadyPresented: Bool,
        blockedByGameOrStage: Bool
    ) -> Bool {
        guard enabled, thresholdMinutes > 0, !alreadyPresented, !blockedByGameOrStage else {
            return false
        }
        return idleSeconds >= TimeInterval(thresholdMinutes * 60)
    }
}

// MARK: - Lock Desk Controller (Idle / Hotkey Depth-Clock Screen with Touch ID Unlock)

public final class LockDeskController: ObservableObject {
    public static let shared = LockDeskController()

    @Published public private(set) var isPresented: Bool = false
    @Published public private(set) var isAuthenticating: Bool = false
    @Published public var authStatusMessage: String = ""

    private var lockWindow: NSPanel?
    private var keyMonitor: Any?
    private var idleCheckTimer: Timer?
    private var lastDismissedAt: Date = .distantPast

    private init() {}

    public func startIdleMonitor(
        model: Model,
        screenProvider: @escaping () -> NSScreen?
    ) {
        idleCheckTimer?.invalidate()
        idleCheckTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            guard Date().timeIntervalSince(self.lastDismissedAt) > 15 else { return }
            let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
            let blocked = FullscreenGameDetector.shared.isFullscreenOrGameActive || MusicStageController.shared.isPresented
            if LockDeskIdleLogic.shouldAutoEngage(
                idleSeconds: idle,
                thresholdMinutes: model.lockDeskIdleMinutes,
                enabled: model.lockDeskAutoOn,
                alreadyPresented: self.isPresented,
                blockedByGameOrStage: blocked
            ) {
                self.present(model: model, screen: screenProvider())
            }
        }
    }

    public func stopIdleMonitor() {
        idleCheckTimer?.invalidate()
        idleCheckTimer = nil
    }

    public func present(model: Model, screen: NSScreen?) {
        guard let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        if isPresented { return }

        authStatusMessage = ""
        let panel = NSPanel(
            contentRect: targetScreen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .screenSaver
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = NSHostingView(
            rootView: LockDeskFullScreenView(m: model) { [weak self] in
                self?.requestUnlock(requireAuth: model.lockDeskRequireAuth)
            }
        )
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            panel.animator().alphaValue = 1
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] ev in
            guard let self = self else { return ev }
            if ev.keyCode == 53 || ev.keyCode == 49 || ev.keyCode == 36 { // Esc, Space, Return
                self.requestUnlock(requireAuth: model.lockDeskRequireAuth)
                return nil
            }
            return ev
        }

        lockWindow = panel
        isPresented = true
    }

    public func requestUnlock(requireAuth: Bool) {
        guard isPresented, !isAuthenticating else { return }
        guard requireAuth else {
            dismiss()
            return
        }

        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
            dismiss()
            return
        }

        isAuthenticating = true
        authStatusMessage = "Подтвердите Touch ID или пароль Mac…"
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Разблокировать экран ожидания MyNotch") { [weak self] ok, evalErr in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isAuthenticating = false
                if ok {
                    self.dismiss()
                } else {
                    self.authStatusMessage = evalErr?.localizedDescription ?? "Не удалось подтвердить"
                }
            }
        }
    }

    public func dismiss() {
        lastDismissedAt = Date()
        if let km = keyMonitor {
            NSEvent.removeMonitor(km)
            keyMonitor = nil
        }
        isAuthenticating = false
        authStatusMessage = ""
        guard let win = lockWindow else {
            isPresented = false
            return
        }
        lockWindow = nil
        isPresented = false
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.20
            win.animator().alphaValue = 0
        }, completionHandler: {
            win.orderOut(nil)
        })
    }
}

public struct LockDeskFullScreenView: View {
    @ObservedObject var m: Model
    @ObservedObject var depth = StageDepthMaskService.shared
    @ObservedObject var lockCtrl = LockDeskController.shared
    @ObservedObject var devices = DevicesService.shared
    @ObservedObject var agents = AgentStatusService.shared
    public let onUnlockRequested: () -> Void

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "EEEE, d MMMM"
        return f
    }()

    public init(m: Model, onUnlockRequested: @escaping () -> Void) {
        self.m = m
        self.onUnlockRequested = onUnlockRequested
    }

    public var body: some View {
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let playing = (m.nowPlaying?.playing == true)

        ZStack {
            Color(red: 0.025, green: 0.028, blue: 0.040).ignoresSafeArea()

            // Слой 1: Видео-обои или Depth-обои (или плавный градиент)
            if let videoURL = depth.motionVideoURL {
                StageVideoLoopView(
                    url: videoURL,
                    isPlaying: !reduceMotion && (playing || m.nowPlaying == nil),
                    slowWhenPaused: true
                )
                .ignoresSafeArea()
                .overlay(Color.black.opacity(0.26).ignoresSafeArea())
            } else if depth.hasDepthPair, let bg = depth.backgroundImage {
                Image(nsImage: bg)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .ignoresSafeArea()
                    .overlay(Color.black.opacity(0.20).ignoresSafeArea())
            } else if let art = m.nowPlaying?.artImage {
                Image(nsImage: art)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: 58)
                    .opacity(0.42)
                    .ignoresSafeArea()
            }

            // Слой 2: Крупные стеклянные часы + дата (позади переднего плана, если есть маска)
            VStack(spacing: 4) {
                Text(Self.dateFormatter.string(from: Date()).capitalized)
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundColor(Color.white.opacity(0.86))
                Text(verbatim: String(m.time.prefix(5)))
                    .font(.system(size: 148, weight: .bold, design: .rounded))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color.white.opacity(0.95), Color.white.opacity(0.56)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .shadow(color: .black.opacity(0.28), radius: 18, y: 6)
                Spacer()
            }
            .padding(.top, max(58, m.notchH + 30))
            .allowsHitTesting(false)

            // Слой 3: Маска переднего плана для Depth-эффекта
            if depth.motionVideoURL == nil, depth.hasDepthPair, let fgMask = depth.foregroundMaskImage {
                Image(nsImage: fgMask)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            // Нижний интерактивный блок (плеер, батарея, агенты, кнопка разблокировки)
            VStack(spacing: 14) {
                Spacer()

                HStack(spacing: 12) {
                    if let macPct = m.macBatteryPercent {
                        lockBadge(icon: m.macBatteryCharging ? "bolt.fill" : "laptopcomputer", text: "\(macPct)%")
                    }
                    if let airpods = devices.info.connectedDevices.first(where: { $0.kind == .airpods }), let pct = airpods.battery {
                        lockBadge(icon: "airpodspro", text: "\(pct)%")
                    }
                    if let topAgent = agents.activeAgents.first {
                        lockBadge(icon: "terminal.fill", text: "\(topAgent.agentName): \(topAgent.liveMetricsBadge() ?? topAgent.state.badgeTitle)")
                    }
                }

                if let np = m.nowPlaying {
                    HStack(spacing: 12) {
                        ArtworkThumb(track: np, size: 46, cornerRadius: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(np.track)
                                .font(.system(size: 13.5, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Text(np.artist)
                                .font(.system(size: 11.5))
                                .foregroundColor(.white.opacity(0.68))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: 200, alignment: .leading)

                        Button { m.controlMusic("previous track") } label: {
                            Image(systemName: "backward.fill").foregroundColor(.white)
                        }.buttonStyle(.plain)
                        Button { m.controlMusic("playpause") } label: {
                            Image(systemName: np.playing ? "pause.fill" : "play.fill")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.black)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(m.accentColor))
                        }.buttonStyle(.plain)
                        Button { m.controlMusic("next track") } label: {
                            Image(systemName: "forward.fill").foregroundColor(.white)
                        }.buttonStyle(.plain)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color(red: 0.08, green: 0.09, blue: 0.13).opacity(0.84))
                            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.white.opacity(0.20), lineWidth: 0.9))
                    )
                }

                if !lockCtrl.authStatusMessage.isEmpty {
                    Text(lockCtrl.authStatusMessage)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(IslandPalette.warningAmber)
                }

                Button(action: onUnlockRequested) {
                    HStack(spacing: 7) {
                        Image(systemName: m.lockDeskRequireAuth ? "touchid" : "lock.open.fill")
                            .font(.system(size: 13, weight: .bold))
                        Text(m.lockDeskRequireAuth ? "Войти через Touch ID / Пароль" : "Закрыть экран ожидания · Esc")
                            .font(.system(size: 12.5, weight: .bold))
                    }
                    .foregroundColor(.black)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(Color.white.opacity(0.92)))
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
                .padding(.bottom, 34)
            }
            .padding(.horizontal, 36)
        }
    }

    private func lockBadge(icon: String, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(m.accentColor)
            Text(text)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundColor(.white)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill(Color(red: 0.08, green: 0.09, blue: 0.13).opacity(0.80))
                .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.8))
        )
    }
}
