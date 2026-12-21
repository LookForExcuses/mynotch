import Foundation
import AppKit
import ApplicationServices

public enum WindowTileLayout: String, CaseIterable, Identifiable {
    case leftHalf = "left_half"
    case rightHalf = "right_half"
    case topHalf = "top_half"
    case bottomHalf = "bottom_half"
    case maximize = "maximize"
    case center = "center"
    case topLeft = "top_left"
    case topRight = "top_right"
    case bottomLeft = "bottom_left"
    case bottomRight = "bottom_right"
    case nextDisplay = "next_display"
    case restore = "restore"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .leftHalf: return "Левая половина"
        case .rightHalf: return "Правая половина"
        case .topHalf: return "Верхняя половина"
        case .bottomHalf: return "Нижняя половина"
        case .maximize: return "Весь экран"
        case .center: return "По центру"
        case .topLeft: return "Левый верх"
        case .topRight: return "Правый верх"
        case .bottomLeft: return "Левый низ"
        case .bottomRight: return "Правый низ"
        case .nextDisplay: return "На 4K / след. экран"
        case .restore: return "Вернуть размер"
        }
    }

    public var shortTitle: String {
        switch self {
        case .leftHalf: return "Лево"
        case .rightHalf: return "Право"
        case .topHalf: return "Верх"
        case .bottomHalf: return "Низ"
        case .maximize: return "Макс"
        case .center: return "Центр"
        case .topLeft: return "↖ ¼"
        case .topRight: return "↗ ¼"
        case .bottomLeft: return "↙ ¼"
        case .bottomRight: return "↘ ¼"
        case .nextDisplay: return "Экран ⇥"
        case .restore: return "Вернуть"
        }
    }

    public var symbolName: String {
        switch self {
        case .leftHalf: return "rectangle.lefthalf.filled"
        case .rightHalf: return "rectangle.righthalf.filled"
        case .topHalf: return "rectangle.tophalf.filled"
        case .bottomHalf: return "rectangle.bottomhalf.filled"
        case .maximize: return "arrow.up.left.and.arrow.down.right.rectangle.fill"
        case .center: return "rectangle.center.inset.filled"
        case .topLeft: return "rectangle.inset.topleft.filled"
        case .topRight: return "rectangle.inset.topright.filled"
        case .bottomLeft: return "rectangle.inset.bottomleft.filled"
        case .bottomRight: return "rectangle.inset.bottomright.filled"
        case .nextDisplay: return "display.2"
        case .restore: return "arrow.uturn.backward.square"
        }
    }

    public var shortcutHint: String {
        switch self {
        case .leftHalf: return "⌃⌥←"
        case .rightHalf: return "⌃⌥→"
        case .topHalf: return "⌃⌥↑"
        case .bottomHalf: return "⌃⌥↓"
        case .maximize: return "⌃⌥↩"
        case .center: return "⌃⌥C"
        case .topLeft: return "Четверть"
        case .topRight: return "Четверть"
        case .bottomLeft: return "Четверть"
        case .bottomRight: return "Четверть"
        case .nextDisplay: return "⌃⌥⇥"
        case .restore: return "⌃⌥⌫"
        }
    }
}

/// Нативный менеджер раскладки окон на базе `AXUIElement` (полная замена Rectangle.app с поддержкой циклов 1/2-2/3-1/3 и переноса на 4K-монитор).
public final class WindowManagerService: ObservableObject {
    public static let shared = WindowManagerService()

    @Published public var isAccessibilityTrusted: Bool = AXIsProcessTrusted()
    @Published public var lastTargetAppName: String = ""
    @Published public var statusMessage: String = ""

    private var lastExternalPID: pid_t = 0
    private var savedOriginalAXFrames: [String: CGRect] = [:]
    private var lastSnapLayout: WindowTileLayout?
    private var lastSnapTime: Date = .distantPast
    private var lastCycleFraction: CGFloat = 0.5
    private var workspaceObserver: NSObjectProtocol?

    public init() {}

    public func startTrackingActiveApps() {
        refreshTrustStatus()
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastExternalPID = front.processIdentifier
            lastTargetAppName = front.localizedName ?? ""
        }
        if workspaceObserver == nil {
            workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] note in
                guard let self = self,
                      let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                    return
                }
                if app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                    self.lastExternalPID = app.processIdentifier
                    self.lastTargetAppName = app.localizedName ?? ""
                }
            }
        }
    }

    @discardableResult
    public func refreshTrustStatus() -> Bool {
        let trusted = AXIsProcessTrusted()
        if isAccessibilityTrusted != trusted {
            isAccessibilityTrusted = trusted
        }
        return trusted
    }

    public func requestAccessibilityPermission() {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let opts = [promptKey: true] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(opts)
        isAccessibilityTrusted = trusted
        if !trusted, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Pure Testable Window Geometry Math (AppKit <-> Quartz Accessibility Coordinates)

    /// При повторном нажатии `⌃⌥←` или `⌃⌥→` в течение 2.5 с циклически меняет ширину окна: `1/2 -> 2/3 -> 1/3 -> 1/2` (как в Rectangle).
    public static func nextHorizontalCycleFraction(
        previousLayout: WindowTileLayout?,
        requestedLayout: WindowTileLayout,
        previousFraction: CGFloat,
        elapsedSeconds: TimeInterval
    ) -> CGFloat {
        guard (requestedLayout == .leftHalf || requestedLayout == .rightHalf),
              previousLayout == requestedLayout,
              elapsedSeconds <= 2.6 else {
            return 0.5
        }
        if abs(previousFraction - 0.5) < 0.02 {
            return 2.0 / 3.0
        } else if abs(previousFraction - (2.0 / 3.0)) < 0.02 {
            return 1.0 / 3.0
        }
        return 0.5
    }

    /// Переводит `NSScreen.visibleFrame` (ось Y снизу вверх) в систему координат `AXUIElement` (ось Y сверху вниз от главного экрана `screens[0]`).
    public static func appKitVisibleFrameToAXRect(visibleFrame: CGRect, primaryScreenFullHeight: CGFloat) -> CGRect {
        let axY = primaryScreenFullHeight - visibleFrame.maxY
        return CGRect(
            x: round(visibleFrame.origin.x),
            y: round(axY),
            width: round(visibleFrame.width),
            height: round(visibleFrame.height)
        )
    }

    /// Рассчитывает целевой прямоугольник окна в координатах `AXUIElement` внутри безопасной области монитора (под вырезом/меню-баром и над Dock).
    public static func computeTargetAXFrame(
        layout: WindowTileLayout,
        screenAXVisibleRect s: CGRect,
        horizontalFraction: CGFloat = 0.5
    ) -> CGRect {
        let frac = min(0.8, max(0.25, horizontalFraction))
        let w = s.width
        let h = s.height
        let x = s.origin.x
        let y = s.origin.y

        switch layout {
        case .leftHalf:
            return CGRect(x: x, y: y, width: round(w * frac), height: h)
        case .rightHalf:
            let rw = round(w * frac)
            return CGRect(x: round(x + w - rw), y: y, width: rw, height: h)
        case .topHalf:
            return CGRect(x: x, y: y, width: w, height: round(h * 0.5))
        case .bottomHalf:
            let bh = round(h * 0.5)
            return CGRect(x: x, y: round(y + h - bh), width: w, height: bh)
        case .maximize, .nextDisplay, .restore:
            return s
        case .center:
            let cw = round(w * 0.74)
            let ch = round(h * 0.80)
            return CGRect(x: round(x + (w - cw) * 0.5), y: round(y + (h - ch) * 0.5), width: cw, height: ch)
        case .topLeft:
            return CGRect(x: x, y: y, width: round(w * 0.5), height: round(h * 0.5))
        case .topRight:
            let qw = round(w * 0.5)
            return CGRect(x: round(x + w - qw), y: y, width: qw, height: round(h * 0.5))
        case .bottomLeft:
            let qh = round(h * 0.5)
            return CGRect(x: x, y: round(y + h - qh), width: round(w * 0.5), height: qh)
        case .bottomRight:
            let qw = round(w * 0.5)
            let qh = round(h * 0.5)
            return CGRect(x: round(x + w - qw), y: round(y + h - qh), width: qw, height: qh)
        }
    }

    /// Пересчитывает окно при переносе с текущего монитора на следующий (например, с экрана MacBook на внешний 4K-монитор) с сохранением пропорций.
    public static func computeNextDisplayAXFrame(
        currentWindowAXFrame win: CGRect,
        sourceScreenAXVisible src: CGRect,
        targetScreenAXVisible dst: CGRect
    ) -> CGRect {
        guard src.width > 10, src.height > 10 else { return dst }
        let relX = min(0.9, max(0.0, (win.origin.x - src.origin.x) / src.width))
        let relY = min(0.9, max(0.0, (win.origin.y - src.origin.y) / src.height))
        let relW = min(1.0, max(0.35, win.width / src.width))
        let relH = min(1.0, max(0.35, win.height / src.height))

        let newW = round(min(dst.width, dst.width * relW))
        let newH = round(min(dst.height, dst.height * relH))
        let newX = round(min(dst.maxX - newW, dst.origin.x + dst.width * relX))
        let newY = round(min(dst.maxY - newH, dst.origin.y + dst.height * relY))
        return CGRect(x: newX, y: newY, width: newW, height: newH)
    }

    // MARK: - Live AXUIElement Window Snapping Execution

    @discardableResult
    public func apply(layout: WindowTileLayout) -> Bool {
        guard refreshTrustStatus() else {
            statusMessage = "Нужен доступ «Универсальный доступ» для управления окнами"
            requestAccessibilityPermission()
            return false
        }

        let targetPID: pid_t = {
            if let front = NSWorkspace.shared.frontmostApplication,
               front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                lastExternalPID = front.processIdentifier
                lastTargetAppName = front.localizedName ?? ""
                return front.processIdentifier
            }
            return lastExternalPID
        }()

        guard targetPID > 0 else {
            statusMessage = "Кликните по окну любого приложения, чтобы применить раскладку"
            return false
        }

        let appElem = AXUIElementCreateApplication(targetPID)
        var winRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElem, kAXFocusedWindowAttribute as CFString, &winRef) == .success,
              let rawWin = winRef else {
            statusMessage = "У активного приложения (\(lastTargetAppName)) нет фокусируемого окна"
            return false
        }
        let winElem = rawWin as! AXUIElement

        guard let curFrame = readAXWindowFrame(winElem) else {
            statusMessage = "Не удалось прочитать размер окна"
            return false
        }

        let screens = NSScreen.screens
        guard !screens.isEmpty else { return false }
        let primaryHeight = screens[0].frame.height
        let axScreens = screens.map { Self.appKitVisibleFrameToAXRect(visibleFrame: $0.visibleFrame, primaryScreenFullHeight: primaryHeight) }

        // Находим монитор, на котором находится центр окна
        let winCenter = CGPoint(x: curFrame.midX, y: curFrame.midY)
        let curScreenIdx = axScreens.enumerated().min(by: { a, b in
            hypot(winCenter.x - a.element.midX, winCenter.y - a.element.midY) <
            hypot(winCenter.x - b.element.midX, winCenter.y - b.element.midY)
        })?.offset ?? 0

        let winKey = "\(targetPID)-\( windowTitle(winElem) )"
        if savedOriginalAXFrames[winKey] == nil && layout != .restore {
            savedOriginalAXFrames[winKey] = curFrame
        }

        let targetFrame: CGRect
        let fractionLabel: String

        switch layout {
        case .restore:
            guard let orig = savedOriginalAXFrames[winKey] else {
                statusMessage = "Исходный размер для окна ещё не сохранён"
                return false
            }
            targetFrame = orig
            savedOriginalAXFrames.removeValue(forKey: winKey)
            lastSnapLayout = nil
            fractionLabel = "Исходный размер"

        case .nextDisplay:
            guard axScreens.count > 1 else {
                statusMessage = "Подключён только один экран"
                return false
            }
            let nextIdx = (curScreenIdx + 1) % axScreens.count
            targetFrame = Self.computeNextDisplayAXFrame(
                currentWindowAXFrame: curFrame,
                sourceScreenAXVisible: axScreens[curScreenIdx],
                targetScreenAXVisible: axScreens[nextIdx]
            )
            lastSnapLayout = .nextDisplay
            fractionLabel = "Экран \(nextIdx + 1)"

        default:
            let now = Date()
            let frac = Self.nextHorizontalCycleFraction(
                previousLayout: lastSnapLayout,
                requestedLayout: layout,
                previousFraction: lastCycleFraction,
                elapsedSeconds: now.timeIntervalSince(lastSnapTime)
            )
            lastSnapLayout = layout
            lastSnapTime = now
            lastCycleFraction = frac
            targetFrame = Self.computeTargetAXFrame(
                layout: layout,
                screenAXVisibleRect: axScreens[curScreenIdx],
                horizontalFraction: frac
            )
            if layout == .leftHalf || layout == .rightHalf {
                if abs(frac - (2.0 / 3.0)) < 0.02 { fractionLabel = "\(layout.title) (2/3)" }
                else if abs(frac - (1.0 / 3.0)) < 0.02 { fractionLabel = "\(layout.title) (1/3)" }
                else { fractionLabel = "\(layout.title) (1/2)" }
            } else {
                fractionLabel = layout.title
            }
        }

        let ok = writeAXWindowFrameThreeStep(winElem, target: targetFrame)
        let appLabel = lastTargetAppName.isEmpty ? "Окно" : lastTargetAppName
        statusMessage = ok ? "\(appLabel): \(fractionLabel)" : "Окно \(appLabel) не поддерживает изменение размера"
        return ok
    }

    private func windowTitle(_ elem: AXUIElement) -> String {
        var val: CFTypeRef?
        if AXUIElementCopyAttributeValue(elem, kAXTitleAttribute as CFString, &val) == .success,
           let s = val as? String {
            return String(s.prefix(32))
        }
        return "main"
    }

    private func readAXWindowFrame(_ elem: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(elem, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(elem, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef, let sizeVal = sizeRef else {
            return nil
        }
        var pt = CGPoint.zero
        var sz = CGSize.zero
        guard AXValueGetValue(posVal as! AXValue, .cgPoint, &pt),
              AXValueGetValue(sizeVal as! AXValue, .cgSize, &sz) else {
            return nil
        }
        return CGRect(origin: pt, size: sz)
    }

    /// Трёхшаговая установка `Size -> Position -> Size` (алгоритм Rectangle для точного перехода между MacBook Retina и внешним 4K-монитором).
    private func writeAXWindowFrameThreeStep(_ elem: AXUIElement, target: CGRect) -> Bool {
        var pt = target.origin
        var sz = target.size
        guard let posAX = AXValueCreate(.cgPoint, &pt),
              let sizeAX = AXValueCreate(.cgSize, &sz) else {
            return false
        }
        _ = AXUIElementSetAttributeValue(elem, kAXSizeAttribute as CFString, sizeAX)
        let rPos = AXUIElementSetAttributeValue(elem, kAXPositionAttribute as CFString, posAX)
        let rSize = AXUIElementSetAttributeValue(elem, kAXSizeAttribute as CFString, sizeAX)
        return rPos == .success || rSize == .success
    }
}
