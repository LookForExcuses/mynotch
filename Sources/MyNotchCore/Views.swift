import SwiftUI
import AppKit
import ServiceManagement
import UniformTypeIdentifiers

public struct NotchShape: Shape {
    public var topRadius: CGFloat
    public var bottomRadius: CGFloat

    public var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set {
            topRadius = newValue.first
            bottomRadius = newValue.second
        }
    }

    public init(topRadius: CGFloat = 0, bottomRadius: CGFloat) {
        self.topRadius = topRadius
        self.bottomRadius = bottomRadius
    }

    public init(r: CGFloat) {
        self.topRadius = 0
        self.bottomRadius = r
    }

    public func path(in rect: CGRect) -> Path {
        let tr = max(0, min(topRadius, rect.width / 6, rect.height / 3))
        let br = max(0, min(bottomRadius, (rect.width - 2 * tr) / 2, rect.height - tr))
        var p = Path()
        p.move(to: .zero)
        if tr > 0 {
            p.addQuadCurve(to: CGPoint(x: tr, y: tr), control: CGPoint(x: tr, y: 0))
        }
        p.addLine(to: CGPoint(x: tr, y: rect.maxY - br))
        p.addQuadCurve(to: CGPoint(x: tr + br, y: rect.maxY), control: CGPoint(x: tr, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - tr - br, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - tr, y: rect.maxY - br), control: CGPoint(x: rect.maxX - tr, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - tr, y: tr))
        if tr > 0 {
            p.addQuadCurve(to: CGPoint(x: rect.maxX, y: 0), control: CGPoint(x: rect.maxX - tr, y: 0))
        } else {
            p.addLine(to: CGPoint(x: rect.maxX, y: 0))
        }
        p.closeSubpath()
        return p
    }
}

/// Нативный AppKit-источник перетаскивания файлов (NSDraggingSource): позволяет тянуть 1 или сразу несколько файлов
/// прямо из динамического острова в иконки приложений в macOS Dock (Telegram, Finder, Mail, Cursor, Корзина и др.),
/// а обычный клик без сдвига (< 3.5 pt) обрабатывает как нажатие кнопки.
public final class DockFileDragNSView: NSView, NSDraggingSource {
    public var urls: [URL] = []
    public var onTap: (() -> Void)?
    private var downEvent: NSEvent?
    private var didStartDrag = false

    public func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .link, .generic, .move] : [.copy, .generic]
    }

    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    public override func mouseDown(with event: NSEvent) {
        downEvent = event
        didStartDrag = false
    }

    public override func mouseDragged(with event: NSEvent) {
        guard !didStartDrag, let start = downEvent else { return }
        let dx = event.locationInWindow.x - start.locationInWindow.x
        let dy = event.locationInWindow.y - start.locationInWindow.y
        guard hypot(dx, dy) >= 3.5 else { return }

        let validURLs = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !validURLs.isEmpty else { return }
        didStartDrag = true

        var dragItems: [NSDraggingItem] = []
        for (idx, fileURL) in validURLs.enumerated() {
            let item = NSDraggingItem(pasteboardWriter: fileURL as NSURL)
            let icon = NSWorkspace.shared.icon(forFile: fileURL.path)
            let iconSize = NSSize(width: 32, height: 32)
            icon.size = iconSize
            let offset = CGFloat(min(idx, 4)) * 3.0
            let dragFrame = NSRect(
                x: bounds.midX - 16 + offset,
                y: bounds.midY - 16 - offset,
                width: iconSize.width,
                height: iconSize.height
            )
            item.setDraggingFrame(dragFrame, contents: icon)
            dragItems.append(item)
        }
        let session = beginDraggingSession(with: dragItems, event: start, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    public override func mouseUp(with event: NSEvent) {
        defer {
            downEvent = nil
            didStartDrag = false
        }
        if !didStartDrag {
            onTap?()
        }
    }
}

public struct DockFileDragOverlay: NSViewRepresentable {
    public var urls: [URL]
    public var onTap: (() -> Void)?

    public init(urls: [URL], onTap: (() -> Void)? = nil) {
        self.urls = urls
        self.onTap = onTap
    }

    public func makeNSView(context: Context) -> DockFileDragNSView {
        let v = DockFileDragNSView()
        v.urls = urls
        v.onTap = onTap
        return v
    }

    public func updateNSView(_ nsView: DockFileDragNSView, context: Context) {
        nsView.urls = urls
        nsView.onTap = onTap
    }
}

public enum AppIconCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 128
        return c
    }()

    public static func icon(forPath path: String) -> NSImage {
        let key = path as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let img = NSWorkspace.shared.icon(forFile: path)
        cache.setObject(img, forKey: key)
        return img
    }
}

private struct LocalHoverRegion<Content: View>: View {
    @StateObject private var hoverBox = HoverFlagBox()
    @ViewBuilder let content: (Bool) -> Content

    var body: some View {
        content(hoverBox.hovered)
            .onHover { h in
                if hoverBox.hovered != h { hoverBox.hovered = h }
            }
    }
}

private struct IslandLiveClockText: View {
    let shortClock: Bool
    let fontSize: CGFloat

    private static let fullFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private static let shortFmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    var body: some View {
        TimelineView(.periodic(from: .now, by: shortClock ? 15.0 : 1.0)) { ctx in
            Text(verbatim: (shortClock ? Self.shortFmt : Self.fullFmt).string(from: ctx.date))
                .font(.system(size: fontSize, weight: .semibold, design: .monospaced))
                .foregroundColor(Color.white.opacity(0.90))
                .lineLimit(1)
                .fixedSize()
        }
    }
}

private final class HoverFlagBox: ObservableObject {
    @Published var hovered: Bool = false
}

/// Нативный AppKit-слой указателя мыши (`pointingHand` / `resizeLeftRight`), работающий без утечек стека курсоров
/// и без пересчёта `invalidateCursorRects` на каждом кадре пружинной анимации.
public final class PointerCursorNSView: NSView {
    public var cursor: NSCursor = .pointingHand
    private var cursorRectRefreshWork: DispatchWorkItem?

    public override func hitTest(_ point: NSPoint) -> NSView? { nil }

    public override func resetCursorRects() {
        super.resetCursorRects()
        discardCursorRects()
        addCursorRect(bounds, cursor: cursor)
    }

    public override func setFrameSize(_ newSize: NSSize) {
        let changed = abs(bounds.width - newSize.width) > 0.5 || abs(bounds.height - newSize.height) > 0.5
        super.setFrameSize(newSize)
        guard changed else { return }
        cursorRectRefreshWork?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.window?.invalidateCursorRects(for: self)
        }
        cursorRectRefreshWork = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26, execute: item)
    }
}

public struct PointerCursorArea: NSViewRepresentable {
    public var cursor: NSCursor

    public init(_ cursor: NSCursor = .pointingHand) {
        self.cursor = cursor
    }

    public func makeNSView(context: Context) -> PointerCursorNSView {
        let v = PointerCursorNSView()
        v.cursor = cursor
        return v
    }

    public func updateNSView(_ nsView: PointerCursorNSView, context: Context) {
        if nsView.cursor != cursor {
            nsView.cursor = cursor
            nsView.window?.invalidateCursorRects(for: nsView)
        }
    }
}

/// Тактильная круглая кнопка управления на острове с явным hover-откликом и курсором-указателем.
public struct TactileIconButton: View {
    let systemName: String
    var size: CGFloat = 13
    var pad: CGFloat = 6
    var tint: Color = .white
    var helpText: String = ""
    let action: () -> Void
    @StateObject private var hoverBox = HoverFlagBox()

    public init(_ systemName: String, size: CGFloat = 13, pad: CGFloat = 6, tint: Color = .white, helpText: String = "", action: @escaping () -> Void) {
        self.systemName = systemName
        self.size = size
        self.pad = pad
        self.tint = tint
        self.helpText = helpText
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size, weight: .semibold))
                .foregroundColor(hoverBox.hovered ? IslandPalette.inkPrimary : tint)
                .padding(pad)
                .background(
                    Circle()
                        .fill(Color.white.opacity(hoverBox.hovered ? 0.16 : 0.075))
                        .overlay(
                            Circle().stroke(
                                IslandPalette.rimNeutral.opacity(hoverBox.hovered ? 0.72 : 0.28),
                                lineWidth: 0.7
                            )
                        )
                )
                .background(PointerCursorArea(.pointingHand))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hoverBox.hovered != hovering { hoverBox.hovered = hovering }
        }
        .help(helpText)
    }
}

// MARK: - Beat-Reactive Equalizers (4 Styles: Bars, Circle, Wave, Dots)

/// Компактный визуализатор для правого крыла у выреза (адаптируется под выбранный стиль эквалайзера).
public struct IOSWaveformView: View {
    public let active: Bool
    public var color: Color
    public var maxHeight: CGFloat = 17
    public var style: EqualizerStyle = .bars

    private static let idleHeights: [CGFloat] = [4.0, 6.0, 5.0, 7.0, 6.0, 4.0]

    public init(active: Bool, color: Color, maxHeight: CGFloat = 17, style: EqualizerStyle = .bars) {
        self.active = active
        self.color = color
        self.maxHeight = maxHeight
        self.style = style
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !active)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let frame = AudioBeatService.shared.currentFrame(at: t, active: active)
            switch style {
            case .bars:
                let six = frame.compactSixBands
                HStack(alignment: .center, spacing: 2.2) {
                    ForEach(0..<6, id: \.self) { i in
                        let h: CGFloat = active
                            ? max(3.5, maxHeight * CGFloat(min(1.0, six[i] * (1.0 + 0.14 * frame.beatPulse))))
                            : Self.idleHeights[i]
                        Capsule()
                            .fill(color.opacity(active ? (i % 2 == 0 ? 0.90 : 1.0) : 0.55))
                            .frame(width: 2.5, height: h)
                    }
                }
                .frame(height: maxHeight, alignment: .center)

            case .circle:
                CircleBeatVisualizer(frame: frame, active: active, color: color, size: maxHeight + 2)

            case .wave:
                WaveRibbonVisualizer(frame: frame, active: active, color: color, width: 30, height: maxHeight, time: t)

            case .dots:
                DotsMatrixVisualizer(frame: frame, active: active, color: color, columns: 5, maxHeight: maxHeight)
            }
        }
    }
}

/// Основной эквалайзер в нижней строке раскрытого острова (и для живого предпросмотра в настройках).
public struct EqualizerView: View {
    public let active: Bool
    public var accent: Color = .green
    public var maxHeight: CGFloat = 20
    public var style: EqualizerStyle = .bars

    public init(active: Bool, accent: Color = .green, maxHeight: CGFloat = 20, style: EqualizerStyle = .bars) {
        self.active = active
        self.accent = accent
        self.maxHeight = maxHeight
        self.style = style
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !active)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let frame = AudioBeatService.shared.currentFrame(at: t, active: active)
            let eqScale = max(0.85, maxHeight / 20.0)
            switch style {
            case .bars:
                let nine = frame.visualNineBars
                HStack(alignment: .center, spacing: 2.8 * eqScale) {
                    ForEach(0..<9, id: \.self) { i in
                        let centerBoost: Double = (i >= 3 && i <= 5) ? 0.16 : 0.10
                        let raw = active ? nine[i] * (1.0 + centerBoost * frame.beatPulse) : 0.16
                        Capsule()
                            .fill(accent.opacity(active ? 0.96 : 0.55))
                            .frame(width: 3.0 * eqScale, height: max(3.0 * eqScale, maxHeight * CGFloat(min(1.0, raw))))
                    }
                }
                .frame(height: maxHeight, alignment: .center)

            case .circle:
                HStack(spacing: 5 * eqScale) {
                    CircleBeatVisualizer(frame: frame, active: active, color: accent, size: maxHeight + 2 * eqScale)
                }
                .frame(height: maxHeight + 2 * eqScale, alignment: .center)

            case .wave:
                WaveRibbonVisualizer(frame: frame, active: active, color: accent, width: 58 * eqScale, height: maxHeight, time: t)

            case .dots:
                DotsMatrixVisualizer(frame: frame, active: active, color: accent, columns: 7, maxHeight: maxHeight)
            }
        }
    }
}

private struct CircleBeatVisualizer: View {
    let frame: AudioBeatFrame
    let active: Bool
    let color: Color
    let size: CGFloat

    var body: some View {
        let pulse = active ? CGFloat(min(1.0, max(frame.beatPulse, frame.rms * 0.85))) : 0.12
        let midEnergy = active ? CGFloat(frame.bands[3]) : 0.15
        let outerScale = 0.62 + 0.38 * pulse
        let coreScale = 0.28 + 0.42 * max(pulse, midEnergy)

        ZStack {
            // Внешнее пульсирующее гало на удар бочки
            Circle()
                .stroke(color.opacity(active ? (0.35 + 0.55 * Double(pulse)) : 0.25), lineWidth: 1.6)
                .frame(width: size * outerScale, height: size * outerScale)

            // Второе кольцо высоких частот
            Circle()
                .stroke(color.opacity(active ? 0.28 : 0.12), style: StrokeStyle(lineWidth: 1.0, dash: [2.2, 2.0]))
                .frame(width: size * min(1.0, 0.48 + 0.50 * CGFloat(frame.bands[6])), height: size * min(1.0, 0.48 + 0.50 * CGFloat(frame.bands[6])))

            // Яркое басовое ядро
            Circle()
                .fill(color.opacity(active ? 0.95 : 0.5))
                .frame(width: max(4, size * coreScale), height: max(4, size * coreScale))
        }
        .frame(width: size + 4, height: size, alignment: .center)
    }
}

private struct WaveRibbonVisualizer: View {
    let frame: AudioBeatFrame
    let active: Bool
    let color: Color
    let width: CGFloat
    let height: CGFloat
    let time: TimeInterval

    var body: some View {
        Canvas { ctx, sz in
            let midY = sz.height / 2
            let bass = active ? frame.bands[0] : 0.08
            let mid = active ? frame.bands[4] : 0.06
            let high = active ? frame.bands[7] : 0.04
            let steps = 28

            for layer in 0..<2 {
                var path = Path()
                let phaseShift = Double(layer) * 1.35
                let ampScale = layer == 0 ? 1.0 : 0.58
                for s in 0...steps {
                    let u = Double(s) / Double(steps)
                    let x = CGFloat(u) * sz.width
                    // Оконная огибающая, чтобы края волны мягко сходились в ноль
                    let window = sin(u * .pi)
                    let yVal = (
                        sin(u * .pi * 2.5 + time * 6.5 + phaseShift) * bass * 0.55 +
                        sin(u * .pi * 5.0 - time * 9.0 + phaseShift) * mid * 0.30 +
                        sin(u * .pi * 8.0 + time * 12.0) * high * 0.15
                    ) * window * ampScale
                    let y = midY + CGFloat(yVal) * (sz.height * 0.48)
                    if s == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
                ctx.stroke(
                    path,
                    with: .color(color.opacity(layer == 0 ? (active ? 0.96 : 0.45) : (active ? 0.42 : 0.20))),
                    style: StrokeStyle(lineWidth: layer == 0 ? 2.0 : 1.2, lineCap: .round, lineJoin: .round)
                )
            }
        }
        .frame(width: width, height: height)
    }
}

private struct DotsMatrixVisualizer: View {
    let frame: AudioBeatFrame
    let active: Bool
    let color: Color
    let columns: Int
    let maxHeight: CGFloat

    var body: some View {
        let rows = 4
        let dotSize = max(2.4, min(3.4, (maxHeight - 5) / CGFloat(rows)))
        let nine = frame.visualNineBars
        HStack(spacing: 2.6) {
            ForEach(0..<columns, id: \.self) { col in
                let bandIdx = min(8, Int(round(Double(col) * 8.0 / Double(max(1, columns - 1)))))
                let level = active ? min(1.0, nine[bandIdx] * (1.0 + 0.15 * frame.beatPulse)) : 0.18
                let litRows = max(1, Int(round(level * Double(rows))))
                VStack(spacing: 1.6) {
                    ForEach((0..<rows).reversed(), id: \.self) { r in
                        Circle()
                            .fill(color.opacity(r < litRows ? (active ? 0.96 : 0.55) : 0.14))
                            .frame(width: dotSize, height: dotSize)
                    }
                }
            }
        }
        .frame(height: maxHeight, alignment: .center)
    }
}

// MARK: - Responsive Multi-Row Flow Layout & macOS Battery Rings Widget

private struct ChipsFlowHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 30
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Адаптивная многострочная раскладка: автоматически переносит чипы и кольца на новую строку под текущую ширину острова.
public struct AdaptiveFlowLayout: Layout {
    public var hSpacing: CGFloat
    public var vSpacing: CGFloat

    public init(hSpacing: CGFloat = 6, vSpacing: CGFloat = 6) {
        self.hSpacing = hSpacing
        self.vSpacing = vSpacing
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = max(120, proposal.width ?? 420)
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowH: CGFloat = 0
        var usedW: CGFloat = 0

        for sub in subviews {
            let sz = sub.sizeThatFits(ProposedViewSize(width: maxW, height: nil))
            if x > 0 && (x + sz.width) > maxW {
                x = 0
                y += rowH + vSpacing
                rowH = 0
            }
            usedW = max(usedW, min(maxW, x + sz.width))
            rowH = max(rowH, sz.height)
            x += sz.width + hSpacing
        }
        return CGSize(width: proposal.width ?? usedW, height: y + rowH)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxW = max(120, bounds.width)
        var x = bounds.minX
        var y = bounds.minY
        var rowH: CGFloat = 0

        for sub in subviews {
            let sz = sub.sizeThatFits(ProposedViewSize(width: maxW, height: nil))
            if x > bounds.minX && (x + sz.width) > bounds.maxX {
                x = bounds.minX
                y += rowH + vSpacing
                rowH = 0
            }
            sub.place(
                at: CGPoint(x: x, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: min(maxW, sz.width), height: sz.height)
            )
            rowH = max(rowH, sz.height)
            x += sz.width + hSpacing
        }
    }
}

/// Зелёное круговое кольцо заряда с иконкой внутри, молнией сверху при зарядке и процентами снизу (стиль виджета macOS).
public struct MacBatteryRingView: View {
    public let item: BatteryRingItem
    public var ringDiameter: CGFloat = 35

    private static let appleBatteryGreen = Color(red: 0.19, green: 0.84, blue: 0.29)

    public init(item: BatteryRingItem, ringDiameter: CGFloat = 35) {
        self.item = item
        self.ringDiameter = ringDiameter
    }

    public var body: some View {
        let isLow = item.percent <= 20 && !item.charging
        let ringColor: Color = isLow ? .orange : Self.appleBatteryGreen
        let strokeW: CGFloat = max(2.6, ringDiameter * 0.095)
        let rawFrac = CGFloat(item.percent) / 100.0
        // При активной зарядке оставляем аккуратный зазор сверху на 12 часах под зелёную молнию (ровно как на виджете Mac)
        let startTrim: CGFloat = item.charging ? 0.045 : 0.0
        let endTrim: CGFloat = item.charging
            ? min(0.955, startTrim + rawFrac * 0.91)
            : max(0.03, rawFrac)

        VStack(spacing: max(2.5, ringDiameter * 0.08)) {
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.18), lineWidth: strokeW)

                Circle()
                    .trim(from: startTrim, to: max(startTrim + 0.02, endTrim))
                    .stroke(
                        ringColor,
                        style: StrokeStyle(lineWidth: strokeW, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))

                Image(systemName: item.symbolName)
                    .font(.system(size: ringDiameter * 0.38, weight: .medium))
                    .foregroundColor(.white.opacity(0.95))

                if item.charging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: max(7.5, ringDiameter * 0.23), weight: .bold))
                        .foregroundColor(Self.appleBatteryGreen)
                        .offset(y: -(ringDiameter / 2))
                }
            }
            .frame(width: ringDiameter, height: ringDiameter)

            Text("\(item.percent)%")
                .font(.system(size: max(9.5, ringDiameter * 0.30), weight: .semibold, design: .rounded))
                .foregroundColor(isLow ? .orange : .white.opacity(0.92))
                .lineLimit(1)
        }
        .help("\(item.title): \(item.percent)%\(item.charging ? " (заряжается)" : "")")
    }
}

public struct MacBatteryRingsBar: View {
    @ObservedObject var m: Model
    @ObservedObject var devices = DevicesService.shared

    public init(m: Model) {
        self.m = m
    }

    public var body: some View {
        let items = m.buildBatteryRingItems(devices: devices.info.connectedDevices)
        if !items.isEmpty {
            let s = CGFloat(m.uiScale)
            let compact = m.width < 430 || items.count >= 5
            let ringSize: CGFloat = (compact ? 31 : 35) * s
            AdaptiveFlowLayout(hSpacing: (compact ? 11 : 15) * s, vSpacing: 8 * s) {
                ForEach(items.prefix(6)) { item in
                    Button {
                        devices.refresh()
                    } label: {
                        MacBatteryRingView(item: item, ringDiameter: ringSize)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18 * s)
            .padding(.top, 2 * s)
        }
    }
}

// MARK: - Dynamic Island Chips Strip (Adaptive Wrapping + Auto Label Density)

public struct ChipsRow: View {
    @ObservedObject var m: Model
    @ObservedObject var devices = DevicesService.shared
    @ObservedObject var calendar = CalendarService.shared
    @ObservedObject var pomo = PomodoroService.shared
    @ObservedObject var downloads = DownloadsService.shared
    @ObservedObject var quotas = QuotaService.shared
    @ObservedObject var hud = SystemHUDService.shared
    @ObservedObject var tray = FileTrayService.shared
    @ObservedObject var clip = ClipboardNotesService.shared
    @ObservedObject var agents = AgentStatusService.shared
    @ObservedObject var servers = LocalServersService.shared
    @ObservedObject var sysCmd = SystemCommandsService.shared
    @ObservedObject var winMgr = WindowManagerService.shared

    public var includeSubscriptionChip: Bool = false
    public var fontSize: CGFloat = 11
    public var verticalPad: CGFloat = 4

    public init(m: Model, includeSubscriptionChip: Bool = false, fontSize: CGFloat = 11, verticalPad: CGFloat = 4) {
        self.m = m
        self.includeSubscriptionChip = includeSubscriptionChip
        self.fontSize = fontSize
        self.verticalPad = verticalPad
    }

    private var s: CGFloat { CGFloat(m.uiScale) }
    private var isMediumCompact: Bool { m.width < 490 }
    private var isIconCompact: Bool { m.width < 400 }

    private var toolRows: [[IslandToolDescriptor]] {
        let descriptors = m.buildToolDescriptors(
            accessibilityTrusted: winMgr.isAccessibilityTrusted,
            trayCount: tray.items.count,
            clipboardFileCount: clip.files.count,
            caffeinateActive: sysCmd.caffeinateActive,
            caffeinateBadge: sysCmd.caffeinateChipText
        )
        let logicalW = m.effectiveExpandedWidth / max(0.85, s)
        return IslandWorkspacePlanner.twoRowToolGrid(from: descriptors, logicalWidth: logicalW)
    }

    private var hasTransientRuntimeAlerts: Bool {
        (includeSubscriptionChip && !m.subs.isEmpty)
            || hud.micInUse
            || (m.agentStatusOn && !agents.activeAgents.isEmpty)
            || (m.showDownloads && downloads.active != nil)
    }

    private var hasActiveLocalServers: Bool {
        m.localServersOn && !servers.servers.isEmpty
    }

    private var telemetryDevices: [BluetoothDeviceItem] {
        guard m.devicesOn else { return [] }
        return m.batteryStyle == .rings
            ? devices.info.connectedDevices.filter { $0.battery == nil && $0.connected }
            : devices.info.connectedDevices
    }

    private var hasTelemetryItems: Bool {
        !telemetryDevices.isEmpty
            || (m.showQuotas && !quotas.accounts.isEmpty)
            || m.calendarOn
            || m.showPomodoro
    }

    // MARK: Layer 1 - Two-Row Labeled Quick Tools Dock (R-11 squircle 10pt/7pt, 1 deliberate accent)

    @ViewBuilder
    private func toolCell(_ tool: IslandToolDescriptor) -> some View {
        LocalHoverRegion { hovered in
            let iconColor: Color = {
                if tool.isSelected || hovered { return m.accentColor }
                if tool.hasLivePositiveState { return IslandPalette.appleGreen }
                return IslandPalette.iconNeutral
            }()
            let labelColor: Color = (tool.isSelected || hovered) ? IslandPalette.inkPrimary : IslandPalette.inkSecondary
            let cellFill: Color = {
                if tool.isSelected { return m.accentColor.opacity(0.20) }
                if hovered { return m.theme.cellHoverFillColor }
                return m.theme.cellFillColor
            }()
            let borderColor: Color = {
                if tool.isSelected { return m.accentColor }
                if hovered { return m.accentColor.opacity(0.78) }
                return m.theme.rimColor.opacity(0.46)
            }()

            let inner = HStack(spacing: 5 * s) {
                Image(systemName: tool.symbolName)
                    .font(.system(size: max(9.5 * s, fontSize - 0.5 * s), weight: .semibold))
                    .foregroundColor(iconColor)

                Text(tool.shortTitle)
                    .font(.system(size: fontSize, weight: tool.isSelected ? .semibold : .medium))
                    .foregroundColor(labelColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.86)

                if tool.hasWarning {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9 * s, weight: .bold))
                        .foregroundColor(IslandPalette.warningAmber)
                } else if !tool.badgeText.isEmpty {
                    Text(verbatim: tool.badgeText)
                        .font(.system(size: max(8.5 * s, fontSize - 2 * s), weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundColor(tool.hasLivePositiveState ? IslandPalette.appleGreen : IslandPalette.inkPrimary)
                        .padding(.horizontal, 4.5 * s)
                        .padding(.vertical, 1 * s)
                        .background(
                            RoundedRectangle(cornerRadius: 4 * s, style: .continuous)
                                .fill(Color.white.opacity(0.13))
                        )
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 7.5 * s)
            .padding(.vertical, max(4.8 * s, verticalPad + 0.8 * s))
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 7 * s, style: .continuous)
                    .fill(cellFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 7 * s, style: .continuous)
                            .stroke(borderColor, lineWidth: tool.isSelected ? 1.25 : 0.75)
                    )
            )
            .background(PointerCursorArea(.pointingHand))
            .contentShape(RoundedRectangle(cornerRadius: 7 * s, style: .continuous))

            if tool.id == "clipboard" {
                inner
                    .overlay(
                        DockFileDragOverlay(urls: clip.fileURLs) {
                            m.toggleDrawer("clipboard")
                        }
                    )
                    .help(tool.helpText)
            } else {
                Button {
                    m.toggleDrawer(tool.id)
                } label: {
                    inner
                }
                .buttonStyle(.plain)
                .help(tool.helpText)
            }
        }
    }

    // MARK: Layer 2 - Technical Runtime & Localhost Ports Strip (6.5pt rectangular tiles, verbatim ports)

    @ViewBuilder
    private func serverTile(_ srv: LocalServerPort) -> some View {
        LocalHoverRegion { rowHovered in
            HStack(spacing: 5.5 * s) {
                Button {
                    servers.openInBrowser(srv)
                } label: {
                    HStack(spacing: 5.5 * s) {
                        if let appIcon = servers.icon(for: srv) {
                            Image(nsImage: appIcon)
                                .resizable()
                                .interpolation(.high)
                                .aspectRatio(contentMode: .fit)
                                .frame(width: 14.5 * s, height: 14.5 * s)
                                .clipShape(RoundedRectangle(cornerRadius: 3.5 * s, style: .continuous))
                        } else {
                            Image(systemName: "network")
                                .font(.system(size: max(9.5 * s, fontSize - 0.8 * s), weight: .medium))
                                .foregroundColor(IslandPalette.iconNeutral)
                        }

                        Text(isIconCompact ? srv.compactDisplayName : srv.displayName)
                            .font(.system(size: fontSize, weight: .medium))
                            .foregroundColor(IslandPalette.inkPrimary)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Spacer(minLength: 3 * s)

                        Text(verbatim: srv.portBadgeText)
                            .font(.system(size: max(9.2 * s, fontSize - 0.8 * s), weight: .semibold, design: .monospaced))
                            .foregroundColor(m.accentColor)
                            .padding(.horizontal, 5 * s)
                            .padding(.vertical, 1.5 * s)
                            .background(
                                RoundedRectangle(cornerRadius: 4 * s, style: .continuous)
                                    .fill(m.accentColor.opacity(rowHovered ? 0.24 : 0.14))
                            )
                            .fixedSize()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
                .help("\(srv.displayName) работает на порту \(srv.portBadgeText) (PID \(String(srv.pid))). Клик: открыть \(srv.localhostURLString)")

                Button {
                    servers.stopServer(srv)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5 * s, weight: .bold))
                        .foregroundColor(rowHovered ? IslandPalette.warningAmber : IslandPalette.inkMuted)
                        .padding(3.5 * s)
                        .background(
                            RoundedRectangle(cornerRadius: 4 * s, style: .continuous)
                                .fill(Color.white.opacity(rowHovered ? 0.14 : 0.0))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
                .help("Остановить \(srv.displayName) на порту \(srv.portBadgeText) (PID \(String(srv.pid)))")
            }
            .padding(.leading, 7.5 * s)
            .padding(.trailing, 5.5 * s)
            .padding(.vertical, max(3.6 * s, verticalPad - 0.4 * s))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6.5 * s, style: .continuous)
                    .fill(rowHovered ? m.theme.cellHoverFillColor : m.theme.cellFillColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6.5 * s, style: .continuous)
                            .stroke(
                                rowHovered ? m.accentColor.opacity(0.75) : m.theme.rimColor.opacity(0.42),
                                lineWidth: 0.75
                            )
                    )
            )
            .contextMenu {
                Button(action: { servers.openInBrowser(srv) }) {
                    Text(verbatim: "Открыть \(srv.localhostURLString) в браузере")
                }
                if srv.appBundlePath != nil {
                    Button(action: { servers.activateApplication(srv) }) {
                        Text(verbatim: "Показать приложение \(srv.displayName)")
                    }
                }
                Button(action: { servers.copyServerURL(srv) }) {
                    Text(verbatim: "Скопировать \(srv.localhostURLString)")
                }
                Divider()
                Button(action: { servers.stopServer(srv) }) {
                    Text(verbatim: "Остановить процесс (PID \(String(srv.pid)))")
                }
            }
        }
    }

    private func runtimeBadge<C: View>(warning: Bool = false, positive: Bool = false, @ViewBuilder _ content: () -> C) -> some View {
        let tint: Color = warning ? IslandPalette.warningAmber : (positive ? IslandPalette.appleGreen : m.theme.rimColor)
        return content()
            .font(.system(size: max(9.5 * s, fontSize - 0.4 * s), weight: .medium))
            .foregroundColor(IslandPalette.inkPrimary)
            .padding(.horizontal, 7.5 * s)
            .padding(.vertical, max(3.2 * s, verticalPad - 0.6 * s))
            .background(
                RoundedRectangle(cornerRadius: 6.5 * s, style: .continuous)
                    .fill((warning || positive) ? tint.opacity(0.16) : m.theme.cellFillColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6.5 * s, style: .continuous)
                            .stroke((warning || positive) ? tint.opacity(0.68) : m.theme.rimColor.opacity(0.42), lineWidth: 0.75)
                    )
            )
    }

    // MARK: Layer 3 - Quiet Telemetry & Focus Bar (borderless at rest, hover affordance, monochrome sensors)

    private func quietStatusItem<C: View>(
        id: String,
        selected: Bool = false,
        warning: Bool = false,
        @ViewBuilder _ content: @escaping () -> C
    ) -> some View {
        LocalHoverRegion { hovered in
            let fill: Color = {
                if selected { return m.accentColor.opacity(0.18) }
                if warning { return IslandPalette.warningAmber.opacity(hovered ? 0.20 : 0.12) }
                return hovered ? m.theme.cellHoverFillColor : Color.clear
            }()
            let strokeColor: Color = {
                if selected { return m.accentColor }
                if warning { return IslandPalette.warningAmber.opacity(0.68) }
                return hovered ? m.accentColor.opacity(0.68) : Color.clear
            }()
            content()
                .font(.system(size: max(9.5 * s, fontSize - 0.5 * s), weight: .medium).monospacedDigit())
                .foregroundColor(warning ? IslandPalette.warningAmber : (hovered || selected ? IslandPalette.inkPrimary : IslandPalette.inkSecondary))
                .padding(.horizontal, 5.5 * s)
                .padding(.vertical, 2.8 * s)
                .background(
                    RoundedRectangle(cornerRadius: 5.5 * s, style: .continuous)
                        .fill(fill)
                        .overlay(
                            RoundedRectangle(cornerRadius: 5.5 * s, style: .continuous)
                                .stroke(strokeColor, lineWidth: selected ? 1.1 : 0.7)
                        )
                )
                .background(PointerCursorArea(.pointingHand))
                .contentShape(RoundedRectangle(cornerRadius: 5.5 * s, style: .continuous))
        }
    }

    public var body: some View {
        let rows = toolRows
        let logicalW = m.effectiveExpandedWidth / max(0.85, s)
        let srvGrid = IslandWorkspacePlanner.serverRows(from: servers.servers, logicalWidth: logicalW)

        VStack(alignment: .leading, spacing: 7 * s) {
            // Слой 1: Сбалансированная двухрядная панель инструментов с короткими подписями
            if !rows.isEmpty {
                VStack(spacing: 4 * s) {
                    ForEach(0..<rows.count, id: \.self) { rIdx in
                        HStack(spacing: 4 * s) {
                            ForEach(rows[rIdx]) { tool in
                                toolCell(tool)
                            }
                        }
                    }
                }
                .padding(4 * s)
                .background(
                    RoundedRectangle(cornerRadius: 10 * s, style: .continuous)
                        .fill(m.theme.dockFillColor)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10 * s, style: .continuous)
                                .stroke(m.theme.rimColor.opacity(0.38), lineWidth: 0.8)
                        )
                        .overlay(alignment: .top) {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [m.accentColor.opacity(0.0), m.accentColor.opacity(0.55), m.accentColor.opacity(0.0)],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(height: 1.1)
                                .padding(.horizontal, 16 * s)
                        }
                )
            }

            // Слой 2: Живые задачи (звонок, ИИ-агенты, загрузки) и технические карточки локальных серверов
            if hasTransientRuntimeAlerts {
                AdaptiveFlowLayout(hSpacing: 5 * s, vSpacing: 5 * s) {
                    if includeSubscriptionChip && !m.subs.isEmpty {
                        runtimeBadge(warning: m.overBudget) {
                            HStack(spacing: 4 * s) {
                                Image(systemName: m.overBudget ? "exclamationmark.triangle.fill" : "creditcard")
                                    .foregroundColor(m.overBudget ? IslandPalette.warningAmber : IslandPalette.iconNeutral)
                                Text(m.upcoming).lineLimit(1)
                            }
                        }
                        .help(m.overBudget ? "Бюджет превышен: \(Int(m.spent)) из \(Int(m.budget)) \(m.budgetSymbol)/мес" : "Ближайшее списание")
                    }

                    if hud.micInUse {
                        runtimeBadge(warning: true) {
                            HStack(spacing: 4 * s) {
                                Image(systemName: "mic.fill")
                                    .foregroundColor(IslandPalette.warningAmber)
                                Text(isIconCompact ? hud.callDurationText : "Звонок \(hud.callDurationText)")
                                    .font(.system(size: max(9.5 * s, fontSize - 0.4 * s), weight: .semibold, design: .monospaced))
                            }
                        }
                        .help("Микрофон сейчас активен")
                    }

                    if m.agentStatusOn {
                        ForEach(agents.activeAgents) { ag in
                            Button {
                                agents.dismiss(id: ag.id)
                            } label: {
                                runtimeBadge(positive: ag.state.isAttentionState) {
                                    HStack(spacing: 4 * s) {
                                        Image(systemName: ag.state == .done ? "checkmark.seal.fill" : "terminal.fill")
                                            .foregroundColor(ag.state.isAttentionState ? IslandPalette.appleGreen : IslandPalette.iconNeutral)
                                        Text(isIconCompact ? ag.agentName : ag.chipLabel).lineLimit(1)
                                    }
                                }
                                .background(PointerCursorArea(.pointingHand))
                            }
                            .buttonStyle(.plain)
                            .help("Статус ИИ-агента: \(ag.chipLabel) (клик: скрыть)")
                        }
                    }

                    if m.showDownloads, let dl = downloads.active {
                        runtimeBadge(positive: dl.finished) {
                            HStack(spacing: 4 * s) {
                                Image(systemName: dl.finished ? "checkmark.circle.fill" : "arrow.down.circle.fill")
                                    .foregroundColor(dl.finished ? IslandPalette.appleGreen : IslandPalette.iconNeutral)
                                Text(dl.name).lineLimit(1).frame(maxWidth: 104 * s)
                                if let f = dl.fraction, !dl.finished {
                                    Text(verbatim: "\(Int(f * 100))%").foregroundColor(IslandPalette.inkMuted)
                                } else {
                                    Text(dl.bytesText).foregroundColor(IslandPalette.inkMuted)
                                }
                            }
                        }
                    }
                }
            }

            if hasActiveLocalServers {
                VStack(spacing: 4.5 * s) {
                    ForEach(0..<srvGrid.count, id: \.self) { rIdx in
                        HStack(spacing: 5 * s) {
                            ForEach(srvGrid[rIdx]) { srv in
                                serverTile(srv)
                            }
                        }
                    }
                }
            }

            // Слой 3: Спокойная строка устройств Bluetooth, API-квот, Календаря и таймера Помодоро
            if hasTelemetryItems {
                if !rows.isEmpty || hasTransientRuntimeAlerts || hasActiveLocalServers {
                    Rectangle()
                        .fill(Color.white.opacity(0.07))
                        .frame(height: 0.7)
                }

                AdaptiveFlowLayout(hSpacing: 6 * s, vSpacing: 3.5 * s) {
                    ForEach(telemetryDevices) { dev in
                        let devHoverID = "bt-\(dev.id)"
                        Button {
                            devices.refresh()
                        } label: {
                            quietStatusItem(id: devHoverID, warning: dev.isLowBattery) {
                                HStack(spacing: 4 * s) {
                                    if dev.isLowBattery {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .font(.system(size: 8.5 * s))
                                            .foregroundColor(IslandPalette.warningAmber)
                                    } else if dev.charging {
                                        Image(systemName: "bolt.fill")
                                            .font(.system(size: 8 * s, weight: .bold))
                                            .foregroundColor(IslandPalette.appleGreen)
                                    }
                                    Image(systemName: dev.kind.symbolName)
                                        .foregroundColor(dev.isLowBattery ? IslandPalette.warningAmber : IslandPalette.inkMuted)
                                    if m.batteryStyle == .percentOnly, dev.kind == .airpods, let b = dev.battery, let casePct = dev.caseBattery {
                                        Text(verbatim: "\(b)%")
                                        Text("·").foregroundColor(IslandPalette.inkMuted)
                                        Image(systemName: "airpodspro.chargingcase.wireless.fill")
                                            .font(.system(size: max(8.5 * s, fontSize - 1.6 * s)))
                                            .foregroundColor(IslandPalette.inkMuted)
                                        Text(verbatim: "\(casePct)%")
                                    } else {
                                        Text(verbatim: dev.chipLabel.replacingOccurrences(of: "⚡︎", with: ""))
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .help(dev.detailText)
                    }

                    if m.showQuotas {
                        ForEach(quotas.accounts) { q in
                            let qHoverID = "quota-\(q.id)"
                            Button {
                                quotas.refreshAccount(id: q.id)
                            } label: {
                                quietStatusItem(id: qHoverID, warning: q.isNearLimit) {
                                    HStack(spacing: 4.5 * s) {
                                        if let ratio = q.usageRatio {
                                            QuotaMiniGauge(ratio: ratio, tint: q.isNearLimit ? IslandPalette.warningAmber : IslandPalette.iconNeutral)
                                        } else {
                                            Image(systemName: "chart.bar.fill")
                                                .font(.system(size: 9 * s))
                                                .foregroundColor(q.isNearLimit ? IslandPalette.warningAmber : IslandPalette.inkMuted)
                                        }
                                        Text(q.chipText)
                                            .lineLimit(1)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                            .help("\(q.provider.title) · \(q.status) (клик: обновить квоту)")
                        }
                    }

                    if m.calendarOn {
                        let calHoverID = "status-calendar"
                        let calOpen = m.activeInlineDrawer == "calendar"
                        Button {
                            if calendar.authorized {
                                m.toggleDrawer("calendar")
                            } else if calendar.authState == .denied {
                                calendar.openPrivacySettings()
                            } else {
                                calendar.syncNow()
                            }
                        } label: {
                            quietStatusItem(id: calHoverID, selected: calOpen, warning: !calendar.authorized) {
                                HStack(spacing: 4 * s) {
                                    Image(systemName: calendar.authorized ? "calendar" : "calendar.badge.exclamationmark")
                                        .foregroundColor(!calendar.authorized ? IslandPalette.warningAmber : (calOpen ? m.accentColor : IslandPalette.inkMuted))
                                    if !calendar.authorized {
                                        Text(isMediumCompact ? "Календарь · доступ" : "Календарь: подключить")
                                            .lineLimit(1)
                                    } else if let ev = calendar.nextMeeting {
                                        Text(ev.badgeText())
                                            .lineLimit(1)
                                    } else {
                                        Text("Календарь")
                                            .foregroundColor(calOpen ? IslandPalette.inkPrimary : IslandPalette.inkMuted)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .help(calendar.authorized ? "Клик: показать ближайшие встречи и синхронизировать Календарь" : "Клик: подключить синхронизацию с Календарём macOS")
                    }

                    if m.showPomodoro {
                        let pomoOpen = m.activeInlineDrawer == "pomodoro"
                        let pomoActiveAccent = pomo.running || pomoOpen
                        LocalHoverRegion { pomoHovered in
                            HStack(spacing: 4.5 * s) {
                                Button { pomo.toggle() } label: {
                                    HStack(spacing: 3.5 * s) {
                                        Image(systemName: pomo.running ? "pause.circle.fill" : "timer")
                                            .foregroundColor(pomo.isBreak ? IslandPalette.warningAmber : (pomoActiveAccent ? m.accentColor : IslandPalette.inkMuted))
                                        Text(verbatim: pomo.formatted)
                                            .font(.system(size: max(9.5 * s, fontSize - 0.4 * s), weight: pomo.running ? .semibold : .medium, design: .monospaced))
                                    }
                                }
                                .buttonStyle(.plain)
                                .help(pomo.isBreak ? "Перерыв (клик: старт/пауза)" : "Помодоро \(pomo.workMinutes) мин (клик: старт/пауза)")

                                if pomo.running || pomo.remaining != pomo.workMinutes * 60 {
                                    Button { pomo.reset() } label: {
                                        Image(systemName: "arrow.counterclockwise")
                                            .font(.system(size: 8.8 * s, weight: .semibold))
                                            .foregroundColor(IslandPalette.inkMuted)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Сбросить таймер")
                                }

                                Button {
                                    m.toggleDrawer("pomodoro")
                                } label: {
                                    Image(systemName: pomoOpen ? "chevron.up" : "slider.horizontal.3")
                                        .font(.system(size: 9.2 * s, weight: .semibold))
                                        .foregroundColor(pomoOpen ? m.accentColor : IslandPalette.inkMuted)
                                }
                                .buttonStyle(.plain)
                                .help("Выбрать любое время таймера")
                            }
                            .foregroundColor(pomoActiveAccent ? IslandPalette.inkPrimary : IslandPalette.inkSecondary)
                            .padding(.horizontal, 6 * s)
                            .padding(.vertical, 2.8 * s)
                            .background(
                                RoundedRectangle(cornerRadius: 5.5 * s, style: .continuous)
                                    .fill(pomoOpen ? m.accentColor.opacity(0.14) : Color.white.opacity(pomoHovered ? 0.095 : (pomo.running ? 0.06 : 0.0)))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5.5 * s, style: .continuous)
                                            .stroke(
                                                pomoOpen ? m.accentColor : (pomo.running ? m.accentColor.opacity(0.55) : IslandPalette.rimNeutral.opacity(pomoHovered ? 0.68 : 0.0)),
                                                lineWidth: pomoOpen ? 1.1 : 0.7
                                            )
                                    )
                            )
                            .background(PointerCursorArea(.pointingHand))
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 18 * s)
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: ChipsFlowHeightKey.self, value: geo.size.height)
            }
        )
        .onPreferenceChange(ChipsFlowHeightKey.self) { newH in
            guard !m.resizing else { return }
            if newH > 10 && abs(m.wrappedChipsHeight - newH) > 2.5 {
                DispatchQueue.main.async {
                    guard !m.resizing else { return }
                    m.wrappedChipsHeight = newH
                }
            }
        }
    }
}

private struct QuotaMiniGauge: View {
    let ratio: Double
    let tint: Color

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.20), lineWidth: 2.0)
            Circle()
                .trim(from: 0, to: CGFloat(min(1.0, max(0.05, ratio))))
                .stroke(tint, style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 11, height: 11)
    }
}

// MARK: - Inline Mini-Drawers inside Dynamic Island (Pomodoro Custom Time & Calendar Sync)

private struct IslandInlineDrawer: View {
    @ObservedObject var m: Model
    @ObservedObject var pomo = PomodoroService.shared
    @ObservedObject var calendar = CalendarService.shared
    @ObservedObject var tray = FileTrayService.shared
    @ObservedObject var clip = ClipboardNotesService.shared
    @ObservedObject var snippets = SnippetsVaultService.shared
    @ObservedObject var launcher = QuickLauncherService.shared
    @ObservedObject var winMgr = WindowManagerService.shared
    @ObservedObject var sysCmd = SystemCommandsService.shared
    @ObservedObject var procMon = ProcessMonitorService.shared
    @ObservedObject var mirror = CameraMirrorService.shared
    var onOpenSettings: () -> Void

    var body: some View {
        let s = CGFloat(m.uiScale)
        if m.activeInlineDrawer == "pomodoro" {
            HStack(spacing: 5 * s) {
                ForEach([5, 15, 25, 45, 60, 90], id: \.self) { mins in
                    Button {
                        pomo.applyCustomMinutes(mins, startImmediately: true)
                    } label: {
                        Text("\(mins)м")
                            .font(.system(size: 10.5 * s, weight: pomo.workMinutes == mins ? .bold : .medium))
                            .foregroundColor(pomo.workMinutes == mins ? .black : .white)
                            .padding(.horizontal, 7 * s)
                            .padding(.vertical, 3.5 * s)
                            .background(
                                Capsule().fill(pomo.workMinutes == mins ? m.accentColor : Color.white.opacity(0.12))
                            )
                    }
                    .buttonStyle(.plain)
                }

                Divider().frame(height: 14 * s).background(Color.white.opacity(0.2))

                Button { pomo.adjustRemaining(deltaSeconds: -60) } label: {
                    Text("-1м").font(.system(size: 10 * s, weight: .semibold))
                        .padding(.horizontal, 6 * s).padding(.vertical, 3.5 * s)
                        .background(Capsule().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .help("Уменьшить оставшееся время на 1 минуту")

                Button { pomo.adjustRemaining(deltaSeconds: 60) } label: {
                    Text("+1м").font(.system(size: 10 * s, weight: .semibold))
                        .padding(.horizontal, 6 * s).padding(.vertical, 3.5 * s)
                        .background(Capsule().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .help("Добавить 1 минуту")

                Button { pomo.adjustRemaining(deltaSeconds: 300) } label: {
                    Text("+5м").font(.system(size: 10 * s, weight: .semibold))
                        .padding(.horizontal, 6 * s).padding(.vertical, 3.5 * s)
                        .background(Capsule().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .help("Добавить 5 минут")

                Spacer(minLength: 0)

                Button {
                    m.activeInlineDrawer = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12 * s))
                        .foregroundColor(.white.opacity(0.55))
                }
                .buttonStyle(.plain)
            }
            .foregroundColor(.white)
            .padding(.horizontal, 12 * s)
            .padding(.vertical, 6 * s)
            .background(
                RoundedRectangle(cornerRadius: 11 * s, style: .continuous)
                    .fill(Color.white.opacity(0.07))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11 * s, style: .continuous)
                            .stroke(Color.white.opacity(0.12), lineWidth: 0.7)
                    )
            )
            .padding(.horizontal, 18 * s)
        } else if m.activeInlineDrawer == "tray" {
            VStack(alignment: .leading, spacing: 6 * s) {
                HStack {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.system(size: 11.5 * s))
                        .foregroundColor(m.accentColor)
                    Text(tray.items.isEmpty ? "Перетащите любые файлы или картинки прямо сюда на остров" : "Полка файлов (\(tray.items.count)) · потяните карточку в нужное приложение")
                        .font(.system(size: 10.5 * s, weight: .medium))
                        .foregroundColor(.white.opacity(0.85))
                        .lineLimit(1)
                    Spacer()
                    if !tray.items.isEmpty {
                        Button("Очистить") { tray.clearAll() }
                            .buttonStyle(.plain)
                            .font(.system(size: 10 * s, weight: .semibold))
                            .foregroundColor(.white.opacity(0.65))
                    }
                    Button { m.activeInlineDrawer = "" } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 12 * s)).foregroundColor(.white.opacity(0.55))
                    }
                    .buttonStyle(.plain)
                }

                if !tray.items.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8 * s) {
                            ForEach(tray.items) { item in
                                HStack(spacing: 6 * s) {
                                    HStack(spacing: 6 * s) {
                                        Image(nsImage: NSWorkspace.shared.icon(forFile: item.path))
                                            .resizable()
                                            .frame(width: 22 * s, height: 22 * s)
                                        VStack(alignment: .leading, spacing: 1 * s) {
                                            Text(item.name)
                                                .font(.system(size: 10.5 * s, weight: .medium))
                                                .foregroundColor(.white)
                                                .lineLimit(1)
                                                .frame(maxWidth: 115 * s, alignment: .leading)
                                            Text(item.badge.isEmpty ? item.sizeText : "\(item.sizeText) · \(item.badge)")
                                                .font(.system(size: 9 * s))
                                                .foregroundColor(m.accentColor)
                                        }
                                    }
                                    .overlay(
                                        DockFileDragOverlay(urls: [item.url]) {
                                            tray.revealInFinder(item)
                                        }
                                    )
                                    .help("Потяните прямо в Dock или окно приложения · Клик: показать в Finder")

                                    Button {
                                        tray.shareViaAirDrop(item)
                                    } label: {
                                        Image(systemName: "airplayaudio")
                                            .font(.system(size: 10.5 * s))
                                            .foregroundColor(.white.opacity(0.85))
                                    }
                                    .buttonStyle(.plain)
                                    .help("Отправить по AirDrop")

                                    if item.isCompressibleImage {
                                        Button {
                                            tray.compressItem(item)
                                        } label: {
                                            Image(systemName: "arrow.down.right.and.arrow.up.left")
                                                .font(.system(size: 10 * s))
                                                .foregroundColor(m.accentColor)
                                        }
                                        .buttonStyle(.plain)
                                        .help("Сжать изображение в JPEG")
                                    }

                                    Button {
                                        tray.remove(path: item.path)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 9.5 * s))
                                            .foregroundColor(.white.opacity(0.5))
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 8 * s)
                                .padding(.vertical, 5 * s)
                                .background(
                                    RoundedRectangle(cornerRadius: 8 * s, style: .continuous)
                                        .fill(Color.white.opacity(0.09))
                                )
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 12 * s)
            .padding(.vertical, 8 * s)
            .background(
                RoundedRectangle(cornerRadius: 11 * s, style: .continuous)
                    .fill(Color.white.opacity(0.07))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11 * s, style: .continuous)
                            .stroke(tray.isDraggingNearNotch ? m.accentColor : Color.white.opacity(0.14), lineWidth: tray.isDraggingNearNotch ? 1.4 : 0.7)
                    )
            )
            .padding(.horizontal, 18 * s)
        } else if m.activeInlineDrawer == "clipboard" {
            VStack(alignment: .leading, spacing: 7 * s) {
                // Верхняя полоса: Файлы в буфере обмена со счётчиком и прямым перетаскиванием в Dock macOS
                HStack(spacing: 6 * s) {
                    Image(systemName: "folder.fill.badge.plus")
                        .font(.system(size: 11 * s))
                        .foregroundColor(m.accentColor)
                    Text("Файлы в буфере: \(clip.files.count)")
                        .font(.system(size: 10.5 * s, weight: .semibold))
                        .foregroundColor(.white)
                    if !clip.files.isEmpty {
                        HStack(spacing: 4 * s) {
                            Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                                .font(.system(size: 9 * s, weight: .bold))
                            Text("В Dock (\(clip.files.count))")
                                .font(.system(size: 9.5 * s, weight: .bold))
                        }
                        .foregroundColor(.black)
                        .padding(.horizontal, 8 * s)
                        .padding(.vertical, 2.5 * s)
                        .background(Capsule().fill(m.accentColor))
                        .overlay(
                            DockFileDragOverlay(urls: clip.fileURLs) {
                                clip.copyAllFilesToPasteboard()
                            }
                        )
                        .help("Потяните эту капсулу прямо на иконку приложения в Dock, чтобы передать сразу все файлы (\(clip.files.count))")
                    }
                    Spacer(minLength: 4)
                    Button("＋ Файл") {
                        let openPanel = NSOpenPanel()
                        openPanel.allowsMultipleSelection = true
                        openPanel.canChooseDirectories = false
                        openPanel.canChooseFiles = true
                        NSApp.activate(ignoringOtherApps: true)
                        if openPanel.runModal() == .OK {
                            _ = clip.recordFileURLs(openPanel.urls)
                            clip.copyAllFilesToPasteboard()
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5 * s, weight: .semibold))
                    .foregroundColor(m.accentColor)

                    if !clip.files.isEmpty {
                        Button("Очистить") { clip.clearFiles() }
                            .buttonStyle(.plain)
                            .font(.system(size: 9.5 * s))
                            .foregroundColor(.white.opacity(0.6))
                    }
                    Button { m.activeInlineDrawer = "" } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 12 * s)).foregroundColor(.white.opacity(0.55))
                    }
                    .buttonStyle(.plain)
                }

                if clip.files.isEmpty {
                    Text("Скопируйте файлы в Finder (⌘C) или перетащите их на остров: появится счётчик, и любой файл можно сразу перетянуть в Dock.")
                        .font(.system(size: 9.5 * s))
                        .foregroundColor(.white.opacity(0.58))
                        .lineLimit(2)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6 * s) {
                            ForEach(clip.files) { fItem in
                                HStack(spacing: 5 * s) {
                                    HStack(spacing: 5 * s) {
                                        Image(nsImage: NSWorkspace.shared.icon(forFile: fItem.path))
                                            .resizable()
                                            .frame(width: 20 * s, height: 20 * s)
                                        VStack(alignment: .leading, spacing: 0.5) {
                                            Text(fItem.name)
                                                .font(.system(size: 10 * s, weight: .medium))
                                                .foregroundColor(.white)
                                                .lineLimit(1)
                                                .frame(maxWidth: 112 * s, alignment: .leading)
                                            Text(clip.copiedFilePathFlash == fItem.path ? "Скопировано ⌘C" : fItem.sizeText)
                                                .font(.system(size: 8.5 * s))
                                                .foregroundColor(clip.copiedFilePathFlash == fItem.path ? .green : m.accentColor)
                                        }
                                    }
                                    .overlay(
                                        DockFileDragOverlay(urls: [fItem.url]) {
                                            clip.copyFileToPasteboard(fItem)
                                        }
                                    )
                                    .help("Потяните файл прямо в Dock macOS или кликните для копирования (⌘C)")

                                    Button {
                                        clip.removeFile(path: fItem.path)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 8.5 * s, weight: .bold))
                                            .foregroundColor(.white.opacity(0.5))
                                            .padding(3 * s)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Убрать из буфера файлов")
                                }
                                .padding(.horizontal, 7 * s)
                                .padding(.vertical, 4 * s)
                                .background(
                                    RoundedRectangle(cornerRadius: 7 * s, style: .continuous)
                                        .fill(Color.white.opacity(0.10))
                                )
                            }
                        }
                    }
                }

                Divider().background(Color.white.opacity(0.12))

                // Нижняя половина: Постоянная история буфера (до 200 записей после перезагрузки) / Сниппеты + Быстрая заметка
                HStack(alignment: .top, spacing: 10 * s) {
                    VStack(alignment: .leading, spacing: 4 * s) {
                        HStack(spacing: 5 * s) {
                            Button {
                                clip.showSnippetsTab = false
                            } label: {
                                Text("История (\(clip.history.count))")
                                    .font(.system(size: 9.2 * s, weight: !clip.showSnippetsTab ? .bold : .medium))
                                    .foregroundColor(!clip.showSnippetsTab ? .black : .white.opacity(0.75))
                                    .padding(.horizontal, 6.5 * s)
                                    .padding(.vertical, 2 * s)
                                    .background(Capsule().fill(!clip.showSnippetsTab ? m.accentColor : Color.white.opacity(0.10)))
                            }
                            .buttonStyle(.plain)

                            Button {
                                clip.showSnippetsTab = true
                            } label: {
                                Text("Сниппеты (\(snippets.snippets.count))")
                                    .font(.system(size: 9.2 * s, weight: clip.showSnippetsTab ? .bold : .medium))
                                    .foregroundColor(clip.showSnippetsTab ? .black : .white.opacity(0.75))
                                    .padding(.horizontal, 6.5 * s)
                                    .padding(.vertical, 2 * s)
                                    .background(Capsule().fill(clip.showSnippetsTab ? m.accentColor : Color.white.opacity(0.10)))
                            }
                            .buttonStyle(.plain)

                            Spacer(minLength: 2)
                            if !clip.showSnippetsTab && clip.history.contains(where: { !$0.pinned }) {
                                Button("Очистить") { clip.clearHistory(includePinned: false) }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 8.8 * s))
                                    .foregroundColor(.white.opacity(0.55))
                                    .help("Очистить незакреплённые записи (закреплённые булавкой сохранятся)")
                            }
                        }

                        if !clip.showSnippetsTab {
                            TextField("Поиск по истории буфера (⌥⌘V)…", text: $clip.searchQuery)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 9.5 * s))

                            if clip.filteredHistory.isEmpty {
                                Text(clip.history.isEmpty ? "Скопируйте текст или скриншот (сохраняется после перезагрузки)" : "Ничего не найдено")
                                    .font(.system(size: 9.5 * s))
                                    .foregroundColor(.white.opacity(0.45))
                                    .frame(height: 58 * s, alignment: .topLeading)
                            } else {
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 3 * s) {
                                        ForEach(clip.filteredHistory) { entry in
                                            HStack(spacing: 4 * s) {
                                                Button {
                                                    clip.copyEntry(entry)
                                                } label: {
                                                    HStack(spacing: 4 * s) {
                                                        Image(systemName: clip.copiedFlashID == entry.id ? "checkmark.circle.fill" : (entry.isURL ? "link" : "doc.on.doc"))
                                                            .font(.system(size: 9 * s))
                                                            .foregroundColor(clip.copiedFlashID == entry.id ? .green : m.accentColor)
                                                        Text(entry.previewLine)
                                                            .font(.system(size: 9.8 * s))
                                                            .foregroundColor(.white)
                                                            .lineLimit(1)
                                                    }
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                                }
                                                .buttonStyle(.plain)
                                                .help("Клик: вернуть в буфер обмена (⌘V)")

                                                Button {
                                                    clip.togglePin(id: entry.id)
                                                } label: {
                                                    Image(systemName: entry.pinned ? "pin.fill" : "pin")
                                                        .font(.system(size: 8.5 * s))
                                                        .foregroundColor(entry.pinned ? m.accentColor : .white.opacity(0.42))
                                                }
                                                .buttonStyle(.plain)
                                                .help(entry.pinned ? "Открепить" : "Закрепить навсегда")

                                                Button {
                                                    clip.removeEntry(id: entry.id)
                                                } label: {
                                                    Image(systemName: "xmark")
                                                        .font(.system(size: 8 * s, weight: .bold))
                                                        .foregroundColor(.white.opacity(0.38))
                                                }
                                                .buttonStyle(.plain)
                                                .help("Удалить запись")
                                            }
                                            .padding(.horizontal, 5.5 * s)
                                            .padding(.vertical, 2.5 * s)
                                            .background(RoundedRectangle(cornerRadius: 5.5 * s).fill(Color.white.opacity(entry.pinned ? 0.13 : 0.07)))
                                        }
                                    }
                                }
                                .frame(height: 62 * s)
                            }
                        } else {
                            HStack(spacing: 4 * s) {
                                TextField(";алиас", text: $snippets.draftKeyword)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 9 * s))
                                    .frame(width: 58 * s)
                                TextField("Текст шаблона, промпта или ссылки…", text: $snippets.draftContent)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 9 * s))
                                    .onSubmit { snippets.addFromDraft() }
                                Button("+") {
                                    snippets.addFromDraft()
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 10.5 * s, weight: .bold))
                                .foregroundColor(.black)
                                .padding(.horizontal, 6.5 * s)
                                .padding(.vertical, 2.5 * s)
                                .background(Capsule().fill(m.accentColor))
                            }

                            if snippets.snippets.isEmpty {
                                Text("Добавьте частые шаблоны, ссылки или промпты (доступны также в ⌥Space по ;алиасу)")
                                    .font(.system(size: 9.2 * s))
                                    .foregroundColor(.white.opacity(0.45))
                                    .frame(height: 58 * s, alignment: .topLeading)
                            } else {
                                ScrollView {
                                    VStack(alignment: .leading, spacing: 3 * s) {
                                        ForEach(snippets.snippets) { sn in
                                            HStack(spacing: 4 * s) {
                                                Button {
                                                    snippets.copyToPasteboard(sn)
                                                } label: {
                                                    HStack(spacing: 4 * s) {
                                                        Image(systemName: snippets.copiedID == sn.id ? "checkmark.circle.fill" : "text.quote")
                                                            .font(.system(size: 9 * s))
                                                            .foregroundColor(snippets.copiedID == sn.id ? .green : m.accentColor)
                                                        if !sn.keyword.isEmpty {
                                                            Text(sn.keyword)
                                                                .font(.system(size: 9 * s, weight: .bold, design: .monospaced))
                                                                .foregroundColor(m.accentColor)
                                                        }
                                                        Text(sn.previewLine)
                                                            .font(.system(size: 9.6 * s))
                                                            .foregroundColor(.white)
                                                            .lineLimit(1)
                                                    }
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                                }
                                                .buttonStyle(.plain)
                                                .help("Клик: скопировать сниппет в буфер (⌘V)")

                                                Button {
                                                    snippets.remove(id: sn.id)
                                                } label: {
                                                    Image(systemName: "xmark")
                                                        .font(.system(size: 8 * s, weight: .bold))
                                                        .foregroundColor(.white.opacity(0.38))
                                                }
                                                .buttonStyle(.plain)
                                            }
                                            .padding(.horizontal, 5.5 * s)
                                            .padding(.vertical, 2.5 * s)
                                            .background(RoundedRectangle(cornerRadius: 5.5 * s).fill(Color.white.opacity(0.08)))
                                        }
                                    }
                                }
                                .frame(height: 62 * s)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 3 * s) {
                        HStack {
                            Text("Быстрая заметка")
                                .font(.system(size: 9.5 * s, weight: .semibold))
                                .foregroundColor(.white.opacity(0.62))
                            Spacer()
                            if !clip.scratchpad.isEmpty {
                                Button("Копировать") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(clip.scratchpad, forType: .string)
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 9 * s, weight: .medium))
                                .foregroundColor(m.accentColor)

                                Button("Очистить") { clip.scratchpad = "" }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 9 * s))
                                    .foregroundColor(.white.opacity(0.55))
                            }
                        }
                        TextField("Напишите заметку или вставьте текст…", text: $clip.scratchpad)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 10.5 * s))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 12 * s)
            .padding(.vertical, 8 * s)
            .background(
                RoundedRectangle(cornerRadius: 11 * s, style: .continuous)
                    .fill(Color.white.opacity(0.07))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11 * s, style: .continuous)
                            .stroke(tray.isDraggingNearNotch ? m.accentColor : Color.white.opacity(0.12), lineWidth: tray.isDraggingNearNotch ? 1.4 : 0.7)
                    )
            )
            .padding(.horizontal, 18 * s)
        } else if m.activeInlineDrawer == "mirror" {
            HStack(spacing: 12 * s) {
                if mirror.permission == .denied {
                    VStack(alignment: .leading, spacing: 5 * s) {
                        Text("Доступ к камере выключен в настройках macOS.")
                            .font(.system(size: 11 * s, weight: .medium))
                            .foregroundColor(.orange)
                        Button("Открыть Настройки камеры…") {
                            mirror.openCameraPrivacySettings()
                        }
                    }
                } else if mirror.permission == .unavailable {
                    Text("Фронтальная камера не обнаружена (возможно, крышка MacBook закрыта).")
                        .font(.system(size: 11 * s))
                        .foregroundColor(.white.opacity(0.8))
                } else {
                    CameraMirrorPreviewView(session: mirror.session)
                        .frame(width: 148 * s, height: 86 * s)
                        .clipShape(RoundedRectangle(cornerRadius: 10 * s, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10 * s, style: .continuous)
                                .stroke(m.accentColor.opacity(0.6), lineWidth: 1.0)
                        )
                    VStack(alignment: .leading, spacing: 4 * s) {
                        HStack(spacing: 5 * s) {
                            Circle().fill(Color.green).frame(width: 6 * s, height: 6 * s)
                            Text("Быстрое зеркало активно")
                                .font(.system(size: 11.5 * s, weight: .semibold))
                                .foregroundColor(.white)
                        }
                        Text(mirror.cameraName.isEmpty ? "Камера отключится сразу при закрытии панели." : "\(mirror.cameraName) · автоотключение при закрытии.")
                            .font(.system(size: 10 * s))
                            .foregroundColor(.white.opacity(0.65))
                            .lineLimit(2)
                        Button("Закрыть зеркало") {
                            m.activeInlineDrawer = ""
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5 * s, weight: .semibold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 9 * s)
                        .padding(.vertical, 3.5 * s)
                        .background(Capsule().fill(m.accentColor))
                    }
                }
                Spacer()
                Button { m.activeInlineDrawer = "" } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 13 * s)).foregroundColor(.white.opacity(0.55))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12 * s)
            .padding(.vertical, 7 * s)
            .background(
                RoundedRectangle(cornerRadius: 11 * s, style: .continuous)
                    .fill(Color.white.opacity(0.07))
                    .overlay(RoundedRectangle(cornerRadius: 11 * s, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 0.7))
            )
            .padding(.horizontal, 18 * s)
        } else if m.activeInlineDrawer == "calendar" {
            HStack(spacing: 8 * s) {
                VStack(alignment: .leading, spacing: 2 * s) {
                    if calendar.upcomingMeetings.isEmpty {
                        Text("На ближайшие 7 дней встреч в выбранных календарях нет")
                            .font(.system(size: 10.5 * s))
                            .foregroundColor(.white.opacity(0.75))
                            .lineLimit(1)
                    } else {
                        ForEach(Array(calendar.upcomingMeetings.prefix(2))) { ev in
                            HStack(spacing: 5 * s) {
                                Circle().fill(m.accentColor).frame(width: 5 * s, height: 5 * s)
                                Text(ev.badgeText())
                                    .font(.system(size: 10.5 * s, weight: .medium))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                if !ev.calendarTitle.isEmpty {
                                    Text("(\(ev.calendarTitle))")
                                        .font(.system(size: 9.5 * s))
                                        .foregroundColor(.white.opacity(0.5))
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }
                Spacer(minLength: 4 * s)
                if let firstCall = calendar.upcomingMeetings.compactMap(\.callURL).first {
                    Button {
                        NSWorkspace.shared.open(firstCall)
                    } label: {
                        HStack(spacing: 3 * s) {
                            Image(systemName: "video.fill")
                            Text("В звонок")
                        }
                        .font(.system(size: 10 * s, weight: .bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 8 * s)
                        .padding(.vertical, 4 * s)
                        .background(Capsule().fill(IslandPalette.appleGreen))
                    }
                    .buttonStyle(.plain)
                    .background(PointerCursorArea(.pointingHand))
                    .help("Открыть ссылку видеозвонка из встречи")
                }
                Button {
                    calendar.syncNow()
                } label: {
                    HStack(spacing: 3 * s) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                        Text("Синхр.")
                    }
                    .font(.system(size: 10 * s, weight: .semibold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 8 * s)
                    .padding(.vertical, 4 * s)
                    .background(Capsule().fill(m.accentColor))
                }
                .buttonStyle(.plain)

                Button {
                    if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
                        NSWorkspace.shared.open(u)
                    }
                } label: {
                    Image(systemName: "arrow.up.forward.app")
                        .font(.system(size: 11 * s, weight: .semibold))
                        .foregroundColor(.white.opacity(0.8))
                        .padding(5 * s)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .help("Открыть Календарь macOS")

                Button {
                    m.activeInlineDrawer = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12 * s))
                        .foregroundColor(.white.opacity(0.55))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12 * s)
            .padding(.vertical, 6 * s)
            .background(
                RoundedRectangle(cornerRadius: 11 * s, style: .continuous)
                    .fill(Color.white.opacity(0.07))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11 * s, style: .continuous)
                            .stroke(Color.white.opacity(0.12), lineWidth: 0.7)
                    )
            )
            .padding(.horizontal, 18 * s)
        } else if m.activeInlineDrawer == "launcher" {
            VStack(alignment: .leading, spacing: 6 * s) {
                HStack(spacing: 6 * s) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11.5 * s, weight: .bold))
                        .foregroundColor(m.accentColor)
                    TextField("Программа, 1450*1.2, 4800-15%, 250 usd to rub, ;сниппет…", text: $launcher.query)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11 * s))
                        .onSubmit {
                            if launcher.executeSelected() && !m.pinned {
                                m.activeInlineDrawer = ""
                                m.hotkeyOpenHold = false
                            }
                        }
                    Text("⌥Space")
                        .font(.system(size: 9 * s, weight: .semibold, design: .monospaced))
                        .foregroundColor(.white.opacity(0.5))
                    Button {
                        m.activeInlineDrawer = ""
                        m.hotkeyOpenHold = false
                    } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 12 * s)).foregroundColor(.white.opacity(0.55))
                    }
                    .buttonStyle(.plain)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 3.5 * s) {
                        ForEach(Array(launcher.results.enumerated()), id: \.element.id) { idx, item in
                            let isSel = idx == launcher.selectedIndex
                            Button {
                                if launcher.execute(item) && !m.pinned {
                                    m.activeInlineDrawer = ""
                                    m.hotkeyOpenHold = false
                                }
                            } label: {
                                HStack(spacing: 7 * s) {
                                    if let iconImg = launcher.icon(for: item.iconFilePath) {
                                        Image(nsImage: iconImg)
                                            .resizable()
                                            .frame(width: 19 * s, height: 19 * s)
                                    } else {
                                        Image(systemName: item.symbolName)
                                            .font(.system(size: 11.5 * s, weight: .semibold))
                                            .foregroundColor(isSel ? .black : m.accentColor)
                                            .frame(width: 19 * s, height: 19 * s)
                                    }

                                    VStack(alignment: .leading, spacing: 0.5) {
                                        Text(item.title)
                                            .font(.system(size: 10.5 * s, weight: .semibold))
                                            .foregroundColor(isSel ? .black : .white)
                                            .lineLimit(1)
                                        Text(item.subtitle)
                                            .font(.system(size: 8.8 * s))
                                            .foregroundColor(isSel ? .black.opacity(0.72) : .white.opacity(0.54))
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                    Text(item.badge)
                                        .font(.system(size: 8.8 * s, weight: .bold, design: .monospaced))
                                        .foregroundColor(isSel ? .black : m.accentColor)
                                        .padding(.horizontal, 6 * s)
                                        .padding(.vertical, 2 * s)
                                        .background(Capsule().fill(isSel ? Color.black.opacity(0.14) : Color.white.opacity(0.09)))
                                }
                                .padding(.horizontal, 8 * s)
                                .padding(.vertical, 4 * s)
                                .background(
                                    RoundedRectangle(cornerRadius: 7 * s, style: .continuous)
                                        .fill(isSel ? m.accentColor : Color.white.opacity(0.06))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(height: 126 * s)

                if !launcher.lastFeedback.isEmpty {
                    Text(launcher.lastFeedback)
                        .font(.system(size: 9 * s, weight: .medium))
                        .foregroundColor(m.accentColor)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12 * s)
            .padding(.vertical, 8 * s)
            .background(
                RoundedRectangle(cornerRadius: 11 * s, style: .continuous)
                    .fill(Color.white.opacity(0.07))
                    .overlay(RoundedRectangle(cornerRadius: 11 * s, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 0.7))
            )
            .padding(.horizontal, 18 * s)
        } else if m.activeInlineDrawer == "windows" {
            VStack(alignment: .leading, spacing: 6 * s) {
                HStack(spacing: 6 * s) {
                    Image(systemName: "rectangle.split.2x1")
                        .font(.system(size: 11 * s, weight: .semibold))
                        .foregroundColor(m.accentColor)
                    Text(winMgr.lastTargetAppName.isEmpty ? "Раскладка окон (замена Rectangle)" : "Окно: \(winMgr.lastTargetAppName)")
                        .font(.system(size: 10.5 * s, weight: .semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Spacer()
                    if !winMgr.isAccessibilityTrusted {
                        Button("Выдать Универсальный доступ") {
                            winMgr.requestAccessibilityPermission()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.5 * s, weight: .bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 8 * s)
                        .padding(.vertical, 2.5 * s)
                        .background(Capsule().fill(Color.orange))
                    } else {
                        Text("Повтор ⌃⌥←/→: 1/2 → 2/3 → 1/3")
                            .font(.system(size: 8.8 * s))
                            .foregroundColor(.white.opacity(0.5))
                            .lineLimit(1)
                    }
                    Button {
                        m.activeInlineDrawer = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 12 * s)).foregroundColor(.white.opacity(0.55))
                    }
                    .buttonStyle(.plain)
                }

                let row1: [WindowTileLayout] = [.leftHalf, .rightHalf, .maximize, .center, .nextDisplay, .restore]
                HStack(spacing: 5 * s) {
                    ForEach(row1) { lay in
                        Button {
                            _ = winMgr.apply(layout: lay)
                        } label: {
                            HStack(spacing: 3.5 * s) {
                                Image(systemName: lay.symbolName)
                                    .font(.system(size: 10 * s))
                                    .foregroundColor(m.accentColor)
                                Text(lay.shortTitle)
                                    .font(.system(size: 9.8 * s, weight: .semibold))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 7 * s)
                            .padding(.vertical, 4.5 * s)
                            .frame(maxWidth: .infinity)
                            .background(RoundedRectangle(cornerRadius: 7 * s, style: .continuous).fill(Color.white.opacity(0.09)))
                        }
                        .buttonStyle(.plain)
                        .help("\(lay.title) (\(lay.shortcutHint))")
                    }
                }

                let row2: [WindowTileLayout] = [.topHalf, .bottomHalf, .topLeft, .topRight, .bottomLeft, .bottomRight]
                HStack(spacing: 5 * s) {
                    ForEach(row2) { lay in
                        Button {
                            _ = winMgr.apply(layout: lay)
                        } label: {
                            HStack(spacing: 3.5 * s) {
                                Image(systemName: lay.symbolName)
                                    .font(.system(size: 10 * s))
                                    .foregroundColor(.white.opacity(0.75))
                                Text(lay.shortTitle)
                                    .font(.system(size: 9.5 * s, weight: .medium))
                                    .foregroundColor(.white.opacity(0.9))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 6 * s)
                            .padding(.vertical, 4 * s)
                            .frame(maxWidth: .infinity)
                            .background(RoundedRectangle(cornerRadius: 7 * s, style: .continuous).fill(Color.white.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                        .help("\(lay.title) (\(lay.shortcutHint))")
                    }
                }

                if !winMgr.statusMessage.isEmpty {
                    Text(winMgr.statusMessage)
                        .font(.system(size: 9 * s, weight: .medium))
                        .foregroundColor(winMgr.isAccessibilityTrusted ? m.accentColor : .orange)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12 * s)
            .padding(.vertical, 8 * s)
            .background(
                RoundedRectangle(cornerRadius: 11 * s, style: .continuous)
                    .fill(Color.white.opacity(0.07))
                    .overlay(RoundedRectangle(cornerRadius: 11 * s, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 0.7))
            )
            .padding(.horizontal, 18 * s)
        } else if m.activeInlineDrawer == "system" {
            VStack(alignment: .leading, spacing: 6 * s) {
                HStack(spacing: 5 * s) {
                    Image(systemName: "cup.and.saucer.fill")
                        .font(.system(size: 11 * s))
                        .foregroundColor(sysCmd.caffeinateActive ? .green : m.accentColor)
                    Text("Кофеин (не спать):")
                        .font(.system(size: 10 * s, weight: .semibold))
                        .foregroundColor(.white)
                    ForEach(CaffeinateDuration.allCases) { mode in
                        let active = sysCmd.caffeinateMode == mode
                        Button {
                            sysCmd.setCaffeinate(mode)
                        } label: {
                            Text(mode.title)
                                .font(.system(size: 9.5 * s, weight: active ? .bold : .medium))
                                .foregroundColor(active ? .black : .white)
                                .padding(.horizontal, 7 * s)
                                .padding(.vertical, 3 * s)
                                .background(Capsule().fill(active ? m.accentColor : Color.white.opacity(0.10)))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    Button {
                        m.activeInlineDrawer = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 12 * s)).foregroundColor(.white.opacity(0.55))
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 5 * s) {
                    Button { _ = sysCmd.emptyTrash() } label: {
                        Label("Корзина", systemImage: "trash.fill")
                            .font(.system(size: 9.5 * s, weight: .medium))
                            .padding(.horizontal, 7 * s).padding(.vertical, 4 * s)
                            .background(Capsule().fill(Color.white.opacity(0.09)))
                    }.buttonStyle(.plain).help("Очистить Корзину macOS")

                    Button { sysCmd.toggleDesktopIcons() } label: {
                        Label("Стол", systemImage: "menubar.dock.rectangle")
                            .font(.system(size: 9.5 * s, weight: .medium))
                            .padding(.horizontal, 7 * s).padding(.vertical, 4 * s)
                            .background(Capsule().fill(Color.white.opacity(0.09)))
                    }.buttonStyle(.plain).help("Скрыть или показать иконки рабочего стола")

                    Button { sysCmd.toggleSystemAppearance() } label: {
                        Label("Тема", systemImage: "circle.lefthalf.filled")
                            .font(.system(size: 9.5 * s, weight: .medium))
                            .padding(.horizontal, 7 * s).padding(.vertical, 4 * s)
                            .background(Capsule().fill(Color.white.opacity(0.09)))
                    }.buttonStyle(.plain).help("Переключить Тёмную / Светлую тему macOS")

                    Button { sysCmd.ejectExternalDisks() } label: {
                        Label("Диски", systemImage: "eject.fill")
                            .font(.system(size: 9.5 * s, weight: .medium))
                            .padding(.horizontal, 7 * s).padding(.vertical, 4 * s)
                            .background(Capsule().fill(Color.white.opacity(0.09)))
                    }.buttonStyle(.plain).help("Безопасно извлечь внешние диски и флешки")

                    Button { _ = sysCmd.copyLocalIP() } label: {
                        Label("Мой IP", systemImage: "network")
                            .font(.system(size: 9.5 * s, weight: .medium))
                            .padding(.horizontal, 7 * s).padding(.vertical, 4 * s)
                            .background(Capsule().fill(Color.white.opacity(0.09)))
                    }.buttonStyle(.plain).help("Скопировать локальный IPv4 адрес в буфер")

                    Button { sysCmd.lockScreen() } label: {
                        Label("Блок", systemImage: "lock.fill")
                            .font(.system(size: 9.5 * s, weight: .medium))
                            .padding(.horizontal, 7 * s).padding(.vertical, 4 * s)
                            .background(Capsule().fill(Color.white.opacity(0.09)))
                    }.buttonStyle(.plain).help("Погасить и заблокировать экран")
                }
                .foregroundColor(.white)

                if !sysCmd.lastCommandFeedback.isEmpty {
                    Text(sysCmd.lastCommandFeedback)
                        .font(.system(size: 9 * s, weight: .medium))
                        .foregroundColor(m.accentColor)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12 * s)
            .padding(.vertical, 8 * s)
            .background(
                RoundedRectangle(cornerRadius: 11 * s, style: .continuous)
                    .fill(Color.white.opacity(0.07))
                    .overlay(RoundedRectangle(cornerRadius: 11 * s, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 0.7))
            )
            .padding(.horizontal, 18 * s)
        } else if m.activeInlineDrawer == "processes" {
            VStack(alignment: .leading, spacing: 6 * s) {
                HStack(spacing: 6 * s) {
                    Image(systemName: "cpu")
                        .font(.system(size: 11 * s))
                        .foregroundColor(m.accentColor)
                    TextField("Фильтр процесса или PID…", text: $procMon.filterQuery)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 10 * s))
                    Button(procMon.sortByCPU ? "По CPU %" : "По памяти") {
                        procMon.sortByCPU.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5 * s, weight: .bold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 7.5 * s)
                    .padding(.vertical, 3 * s)
                    .background(Capsule().fill(m.accentColor))

                    Button {
                        procMon.refresh()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10.5 * s, weight: .semibold))
                            .foregroundColor(.white.opacity(0.8))
                    }
                    .buttonStyle(.plain)
                    .help("Обновить список процессов")

                    Button {
                        m.activeInlineDrawer = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 12 * s)).foregroundColor(.white.opacity(0.55))
                    }
                    .buttonStyle(.plain)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 3 * s) {
                        ForEach(procMon.filteredProcesses) { proc in
                            HStack(spacing: 6 * s) {
                                if let ic = procMon.icon(for: proc) {
                                    Image(nsImage: ic)
                                        .resizable()
                                        .frame(width: 16 * s, height: 16 * s)
                                } else {
                                    Image(systemName: "gearshape.2.fill")
                                        .font(.system(size: 10 * s))
                                        .foregroundColor(m.accentColor)
                                        .frame(width: 16 * s, height: 16 * s)
                                }

                                Text(proc.displayName)
                                    .font(.system(size: 10 * s, weight: .medium))
                                    .foregroundColor(.white)
                                    .lineLimit(1)

                                Spacer(minLength: 4)

                                Text("\(proc.memoryMB) МБ")
                                    .font(.system(size: 9.2 * s, weight: .semibold, design: .monospaced))
                                    .foregroundColor(.white.opacity(0.8))

                                Text(String(format: "%.1f%%", proc.cpuPercent))
                                    .font(.system(size: 9.2 * s, design: .monospaced))
                                    .foregroundColor(proc.cpuPercent > 40 ? .orange : .white.opacity(0.62))
                                    .frame(width: 44 * s, alignment: .trailing)

                                Button("Стоп") {
                                    procMon.terminate(proc, force: false)
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 8.8 * s, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 5.5 * s)
                                .padding(.vertical, 2 * s)
                                .background(Capsule().fill(Color.white.opacity(0.14)))
                                .help("Мягко завершить процесс (SIGTERM, PID \(proc.pid))")

                                Button("Kill") {
                                    procMon.terminate(proc, force: true)
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 8.8 * s, weight: .bold))
                                .foregroundColor(.orange)
                                .padding(.horizontal, 5.5 * s)
                                .padding(.vertical, 2 * s)
                                .background(Capsule().fill(Color.orange.opacity(0.16)))
                                .help("Принудительно убить зависший процесс (SIGKILL -9, PID \(proc.pid))")
                            }
                            .padding(.horizontal, 7 * s)
                            .padding(.vertical, 3 * s)
                            .background(RoundedRectangle(cornerRadius: 6 * s, style: .continuous).fill(Color.white.opacity(0.06)))
                        }
                    }
                }
                .frame(height: 112 * s)

                if !procMon.statusText.isEmpty {
                    Text(procMon.statusText)
                        .font(.system(size: 9 * s, weight: .medium))
                        .foregroundColor(m.accentColor)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12 * s)
            .padding(.vertical, 8 * s)
            .background(
                RoundedRectangle(cornerRadius: 11 * s, style: .continuous)
                    .fill(Color.white.opacity(0.07))
                    .overlay(RoundedRectangle(cornerRadius: 11 * s, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 0.7))
            )
            .padding(.horizontal, 18 * s)
        } else if m.activeInlineDrawer == "audio" {
            AudioMixerDrawerView(m: m, scale: s)
        } else if m.activeInlineDrawer == "webdrop" {
            WebDropQRDrawerView(m: m, scale: s)
        }
    }
}

public struct ArtworkThumb: View {
    let track: NowPlayingTrack
    var size: CGFloat = 50
    var cornerRadius: CGFloat = 8

    public init(track: NowPlayingTrack, size: CGFloat = 50, cornerRadius: CGFloat = 8) {
        self.track = track
        self.size = size
        self.cornerRadius = cornerRadius
    }

    public var body: some View {
        Group {
            if let img = track.artImage {
                Image(nsImage: img).resizable().scaledToFill()
            } else if let url = track.artURL {
                AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { placeholder }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 0.7)
        )
    }

    private var placeholder: some View {
        ZStack {
            Color.white.opacity(0.14)
            Image(systemName: "music.note")
                .font(.system(size: max(10, size * 0.42)))
                .foregroundColor(.white.opacity(0.75))
        }
    }
}

/// Нативное преломляющее стекло macOS (`NSVisualEffectView` `.hudWindow`) для темы «Жидкое стекло».
public struct LiquidGlassBackdropView: NSViewRepresentable {
    public init() {}

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .darkAqua)
        return v
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = .hudWindow
        nsView.state = .active
    }
}

/// Интерактивные тактильные ползунки Громкости и Яркости в пространстве «Пульт» (`Home`).
public struct TactileSystemSlidersRow: View {
    @ObservedObject var m: Model
    @ObservedObject var hud = SystemHUDService.shared

    public init(m: Model) {
        self.m = m
    }

    public var body: some View {
        let s = CGFloat(m.uiScale)
        HStack(spacing: 7 * s) {
            pillSlider(
                icon: (hud.isMuted || hud.currentVolume <= 0.005) ? "speaker.slash.fill" : "speaker.wave.2.fill",
                value: hud.isMuted ? 0 : hud.currentVolume,
                label: hud.isMuted ? "Mute" : "\(Int((hud.currentVolume * 100).rounded()))%",
                tint: m.accentColor,
                scale: s,
                onIconTap: { hud.toggleMute() },
                onChange: { hud.setSystemVolume($0) }
            )

            pillSlider(
                icon: "sun.max.fill",
                value: hud.currentBrightness,
                label: "\(Int((hud.currentBrightness * 100).rounded()))%",
                tint: m.accentColor,
                scale: s,
                onIconTap: nil,
                onChange: { hud.setBuiltInBrightness($0) }
            )
        }
        .padding(.horizontal, 18 * s)
    }

    private func pillSlider(
        icon: String,
        value: Double,
        label: String,
        tint: Color,
        scale s: CGFloat,
        onIconTap: (() -> Void)?,
        onChange: @escaping (Double) -> Void
    ) -> some View {
        HStack(spacing: 6 * s) {
            if let onIconTap = onIconTap {
                Button(action: onIconTap) {
                    Image(systemName: icon)
                        .font(.system(size: 10.2 * s, weight: .semibold))
                        .foregroundColor(IslandPalette.inkPrimary)
                        .frame(width: 15 * s)
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
            } else {
                Image(systemName: icon)
                    .font(.system(size: 10.2 * s, weight: .semibold))
                    .foregroundColor(IslandPalette.inkPrimary)
                    .frame(width: 15 * s)
            }

            GeometryReader { geo in
                let w = max(1, geo.size.width)
                let fillW = max(5 * s, w * CGFloat(min(1.0, max(0.0, value))))
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.12))
                        .frame(height: 6.5 * s)
                    Capsule()
                        .fill(tint.opacity(0.88))
                        .frame(width: min(w, fillW), height: 6.5 * s)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            let ratio = min(1.0, max(0.0, Double(drag.location.x / w)))
                            onChange(ratio)
                        }
                )
            }
            .frame(height: 14 * s)
            .background(PointerCursorArea(.pointingHand))

            Text(verbatim: label)
                .font(.system(size: 8.8 * s, weight: .semibold, design: .monospaced))
                .foregroundColor(IslandPalette.inkMuted)
                .frame(width: 31 * s, alignment: .trailing)
        }
        .padding(.horizontal, 9 * s)
        .padding(.vertical, 5 * s)
        .background(
            RoundedRectangle(cornerRadius: 8 * s, style: .continuous)
                .fill(m.theme.cellFillColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 8 * s, style: .continuous)
                        .stroke(m.theme.rimColor.opacity(0.42), lineWidth: 0.75)
                )
        )
    }
}

/// Капсульная панель переключения 4 пространств (`Пульт`, `Буфер`, `Студия`, `Агенты`) + быстрый `Поиск ⌥Space`.
/// Поддерживает два режима: парящая капсула в `6 pt` под островом (как в роликах Notch+) и встроенная панель внутри острова.
public struct QuickLaunchDockRow: View {
    @ObservedObject public var m: Model
    @ObservedObject private var quickLaunch = QuickLaunchService.shared

    public init(m: Model) {
        self.m = m
    }

    public var body: some View {
        let s = CGFloat(min(1.75, max(0.85, m.uiScale)))
        HStack(spacing: 6 * s) {
            Text("Быстрый пуск")
                .font(.system(size: 9.0 * s, weight: .semibold))
                .foregroundColor(IslandPalette.inkMuted)
                .lineLimit(1)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5 * s) {
                    ForEach(quickLaunch.apps) { app in
                        let icon = AppIconCache.icon(forPath: app.path)
                        LocalHoverRegion { isHovered in
                            Button {
                                quickLaunch.launch(app)
                            } label: {
                                Image(nsImage: icon)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 21 * s, height: 21 * s)
                                    .padding(3.2 * s)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6.5 * s, style: .continuous)
                                            .fill(isHovered ? m.theme.cellHoverFillColor : m.theme.cellFillColor)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 6.5 * s, style: .continuous)
                                                    .stroke(isHovered ? m.accentColor.opacity(0.75) : m.theme.rimColor.opacity(0.38), lineWidth: 0.75)
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                            .background(PointerCursorArea(.pointingHand))
                            .help("\(app.name) (клик: открыть, правый клик: убрать)")
                            .contextMenu {
                                Button("Открыть \(app.name)") { quickLaunch.launch(app) }
                                Button("Показать в Finder") {
                                    NSWorkspace.shared.activateFileViewerSelecting([app.url])
                                }
                                Divider()
                                Button("Убрать из мини-дока") { quickLaunch.removeApp(path: app.path) }
                            }
                        }
                    }

                    Button {
                        quickLaunch.pickAppInteractively()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 9.5 * s, weight: .bold))
                            .foregroundColor(IslandPalette.inkSecondary)
                            .frame(width: 25 * s, height: 25 * s)
                            .background(
                                RoundedRectangle(cornerRadius: 6.5 * s, style: .continuous)
                                    .fill(m.theme.cellFillColor)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6.5 * s, style: .continuous)
                                            .stroke(m.theme.rimColor.opacity(0.42), lineWidth: 0.75)
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                    .background(PointerCursorArea(.pointingHand))
                    .help("Закрепить приложение из папки «Программы»")
                }
            }
        }
        .padding(.horizontal, 18 * s)
    }
}

public struct IslandModeCapsuleBar: View {
    @ObservedObject var m: Model
    @ObservedObject var clip = ClipboardNotesService.shared
    @ObservedObject var tray = FileTrayService.shared
    @ObservedObject var agents = AgentStatusService.shared
    @ObservedObject var prompter = TeleprompterService.shared
    public let detachedFloating: Bool

    public init(m: Model, detachedFloating: Bool) {
        self.m = m
        self.detachedFloating = detachedFloating
    }

    public var body: some View {
        let s = CGFloat(m.uiScale)
        let compactBar = (m.effectiveExpandedWidth / max(0.85, s)) < 435
        let shelfCount = clip.files.count + tray.items.count
        let hasLiveAgent = !agents.activeAgents.isEmpty

        HStack(spacing: (compactBar ? 3 : 5) * s) {
            ForEach(IslandWorkspace.allCases) { ws in
                let selected = m.workspace == ws && m.activeInlineDrawer != "launcher"
                let badge: String = {
                    if ws == .shelf && shelfCount > 0 { return String(shelfCount) }
                    return ""
                }()
                let liveDot = (ws == .dev && hasLiveAgent) || (ws == .studio && prompter.isScrolling)

                Button {
                    if m.activeInlineDrawer == "launcher" {
                        m.activeInlineDrawer = ""
                    }
                    m.selectWorkspace(ws)
                } label: {
                    HStack(spacing: (compactBar ? 3 : 4.5) * s) {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: ws.symbolName)
                                .font(.system(size: (compactBar ? 9.8 : 10.5) * s, weight: selected ? .bold : .semibold))
                            if liveDot && !selected {
                                Circle()
                                    .fill(IslandPalette.appleGreen)
                                    .frame(width: 4.5 * s, height: 4.5 * s)
                                    .offset(x: 2.5 * s, y: -2 * s)
                            }
                        }
                        if selected {
                            Text(ws.title)
                                .font(.system(size: (compactBar ? 9.2 : 10.0) * s, weight: .bold))
                                .lineLimit(1)
                        }
                        if !badge.isEmpty && !compactBar {
                            Text(verbatim: badge)
                                .font(.system(size: 8.4 * s, weight: .bold, design: .monospaced))
                                .foregroundColor(selected ? .black : m.accentColor)
                                .padding(.horizontal, 4.2 * s)
                                .padding(.vertical, 1 * s)
                                .background(
                                    Capsule().fill(selected ? Color.black.opacity(0.16) : m.accentColor.opacity(0.18))
                                )
                        }
                    }
                    .foregroundColor(selected ? .black : IslandPalette.iconNeutral)
                    .padding(.horizontal, selected ? (compactBar ? 8 : 11) * s : (compactBar ? 6.5 : 8.5) * s)
                    .padding(.vertical, (compactBar ? 4.4 : 5.2) * s)
                    .background(
                        Capsule()
                            .fill(selected ? m.accentColor : Color.white.opacity(0.05))
                    )
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
                .help(ws.helpText)
            }

            if m.launcherOn {
                Divider().frame(height: 14 * s).background(Color.white.opacity(0.16))
                let launcherOpen = m.activeInlineDrawer == "launcher"
                Button {
                    m.toggleDrawer("launcher")
                } label: {
                    HStack(spacing: 3.5 * s) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10 * s, weight: .bold))
                        if launcherOpen {
                            Text("Поиск")
                                .font(.system(size: 9.8 * s, weight: .bold))
                        }
                    }
                    .foregroundColor(launcherOpen ? .black : IslandPalette.iconNeutral)
                    .padding(.horizontal, launcherOpen ? 9.5 * s : 7.5 * s)
                    .padding(.vertical, 5.2 * s)
                    .background(
                        Capsule().fill(launcherOpen ? m.accentColor : Color.white.opacity(0.05))
                    )
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
                .help("Быстрый поиск программ, калькулятор и валюты (⌥Space)")
            }
        }
        .padding(.horizontal, 7 * s)
        .padding(.vertical, 4 * s)
        .background {
            if detachedFloating {
                ZStack {
                    if m.theme.isTranslucentGlass {
                        LiquidGlassBackdropView()
                    }
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    m.theme == .classic ? Color(red: 0.06, green: 0.065, blue: 0.08) : m.theme.topFillColor,
                                    m.theme == .classic ? Color(red: 0.03, green: 0.035, blue: 0.045) : m.theme.fillColor
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(m.theme == .classic ? Color.white.opacity(0.20) : m.theme.borderColor, lineWidth: 0.95)
                )
            } else {
                Capsule()
                    .fill(m.theme.dockFillColor)
                    .overlay(Capsule().stroke(m.theme.rimColor.opacity(0.38), lineWidth: 0.75))
            }
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: m.workspaceRaw)
    }
}

public struct IslandView: View {
    @ObservedObject var m: Model
    @ObservedObject var updater = Updater.shared
    @ObservedObject var installer = AppInstallService.shared
    @ObservedObject var loginService = LaunchAtLoginService.shared
    @ObservedObject var hud = SystemHUDService.shared
    @ObservedObject var tickers = MarketTickerService.shared
    @ObservedObject var pomo = PomodoroService.shared
    @ObservedObject var agents = AgentStatusService.shared
    @ObservedObject var webDrop = WebDropService.shared
    public var onOpenSettings: () -> Void
    public var onOpenPowerMenu: (() -> Void)?

    public init(m: Model, onOpenSettings: @escaping () -> Void, onOpenPowerMenu: (() -> Void)? = nil) {
        self.m = m
        self.onOpenSettings = onOpenSettings
        self.onOpenPowerMenu = onOpenPowerMenu
    }

    var notchW: CGFloat { m.notchW }
    var notchH: CGFloat { m.notchH }

    public var body: some View {
        let s = CGFloat(m.uiScale)
        let wings = !m.expanded && m.wingsVisible
        let expW = m.effectiveExpandedWidth
        let shellH = m.effectiveShellHeight
        let totalExpH = m.effectiveExpandedHeight
        let W: CGFloat = m.expanded ? expW : m.collapsedWidth
        let H: CGFloat = m.expanded ? shellH : notchH
        let topR: CGFloat = m.expanded ? 8 : (wings ? Model.topFillet : 0)
        let botR: CGFloat = m.expanded ? min(32, 22 * s) : (wings ? min(14, notchH * 0.44) : 10)
        let shape = NotchShape(topRadius: topR, bottomRadius: botR)
        let showCollapsedEdgeGlow = !m.expanded && m.edgeGlowOn && m.hasLiveBackgroundActivity

        let bottomStrokeColor: Color = m.expanded
            ? (m.theme == .classic ? m.accentColor.opacity(0.42) : m.theme.borderColor)
            : (showCollapsedEdgeGlow
                ? m.accentColor.opacity(0.82)
                : (wings ? (m.theme == .classic ? Color.white.opacity(0.12) : m.theme.borderColor) : Color.clear))
        let rimGradient = LinearGradient(
            colors: [Color.white.opacity(0.0), bottomStrokeColor],
            startPoint: .top,
            endPoint: .bottom
        )
        let ambientTint: Color = (m.nowPlaying != nil) ? m.waveformColor : m.accentColor

        VStack(spacing: m.expanded && m.modeBarStyle == .floating ? (6 * s) : 0) {
        ZStack(alignment: .top) {
            ZStack(alignment: .topLeading) {
                if m.expanded {
                    if m.theme.isTranslucentGlass {
                        LiquidGlassBackdropView()
                        LinearGradient(
                            colors: [.black, Color.black.opacity(0.92), m.theme.fillColor],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    } else {
                        shape.fill(
                            LinearGradient(
                                colors: [m.theme.topFillColor, m.theme.fillColor],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                    }
                } else if wings {
                    shape.fill(
                        LinearGradient(
                            colors: [.black, m.theme.wingBottomColor],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                } else {
                    shape.fill(Color.black)
                }

                if m.expanded {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    ambientTint.opacity(m.nowPlaying != nil ? 0.24 : 0.17),
                                    ambientTint.opacity(0.0)
                                ],
                                center: .center,
                                startRadius: 4,
                                endRadius: 96 * s
                            )
                        )
                        .frame(width: 192 * s, height: 192 * s)
                        .offset(x: (m.nowPlaying != nil) ? (-10 * s) : (expW * 0.5 - 96 * s), y: notchH - 34 * s)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: W, height: H)
            .overlay(shape.stroke(rimGradient, lineWidth: showCollapsedEdgeGlow ? 1.45 : 1.05))
            .overlay(alignment: .bottom) {
                if m.expanded || showCollapsedEdgeGlow {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [m.accentColor.opacity(0.0), m.accentColor.opacity(showCollapsedEdgeGlow ? 0.85 : 0.50), m.accentColor.opacity(0.0)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: showCollapsedEdgeGlow ? min(W * 0.72, 160) : min(expW * 0.52, 240 * s), height: showCollapsedEdgeGlow ? 1.6 : 1.15)
                        .allowsHitTesting(false)
                }
            }

            // Свёрнутый режим: системный HUD (громкость, яркость, разряд <=15%, статус агента) ИЛИ музыка по бокам выреза
            if wings {
                if m.hudOn, let activeHUD = hud.activeHUD {
                    let hudColor: Color = activeHUD.kind == .lowBattery ? .orange : (activeHUD.kind == .brightness ? .yellow : m.accentColor)
                    HStack(spacing: 0) {
                        HStack(spacing: 5) {
                            Image(systemName: activeHUD.kind.symbolName)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundColor(hudColor)
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, 12)
                        .frame(width: m.activeWingWidth, height: notchH)

                        Color.clear.frame(width: notchW, height: notchH)

                        HStack(spacing: 5) {
                            Spacer(minLength: 0)
                            if activeHUD.kind == .volume || activeHUD.kind == .brightness {
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(Color.white.opacity(0.18))
                                        Capsule()
                                            .fill(hudColor)
                                            .frame(width: max(3, geo.size.width * CGFloat(activeHUD.level)))
                                    }
                                }
                                .frame(width: 28, height: 4.5)
                            }
                            Text(activeHUD.title)
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundColor(.white)
                                .lineLimit(1)
                        }
                        .padding(.trailing, 10)
                        .frame(width: m.activeWingWidth, height: notchH)
                    }
                    .padding(.horizontal, Model.topFillet)
                    .frame(width: W, height: notchH)
                    .transition(.opacity)
                } else if let np = m.nowPlaying {
                    let thumbSize = min(max(notchH - 10, 18), 23)
                    HStack(spacing: 0) {
                        HStack(spacing: 4) {
                            ArtworkThumb(track: np, size: thumbSize, cornerRadius: 5.5)
                                .gesture(
                                    DragGesture(minimumDistance: 12)
                                        .onEnded { val in
                                            if val.translation.width < -14 {
                                                m.controlMusic("next track")
                                            } else if val.translation.width > 14 {
                                                m.controlMusic("previous track")
                                            }
                                        }
                                )
                                .help("Свайп по обложке влево/вправо: переключить трек")
                            if updater.shouldShowWingBadge {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundColor(Color(red: 0.19, green: 0.84, blue: 0.29))
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, 10)
                        .frame(width: m.activeWingWidth, height: notchH)

                        Color.clear.frame(width: notchW, height: notchH)

                        HStack(spacing: 4 * s) {
                            if m.sideBySideLiveWingsOn && m.showPomodoro && (pomo.running || pomo.alertRinging) {
                                PomodoroRingBadge(
                                    progress: pomo.alertRinging ? 1.0 : pomo.progress,
                                    tint: pomo.alertRinging ? IslandPalette.appleGreen : m.accentColor,
                                    size: 13
                                )
                            } else if m.sideBySideLiveWingsOn && m.agentStatusOn, let topAg = agents.activeAgents.first {
                                Image(systemName: topAg.state.isAttentionState ? "bell.badge.fill" : "terminal.fill")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundColor(topAg.state.isAttentionState ? IslandPalette.appleGreen : m.accentColor)
                            }
                            Spacer(minLength: 0)
                            IOSWaveformView(
                                active: np.playing,
                                color: m.waveformColor,
                                maxHeight: min(notchH - 13, 17),
                                style: m.eqStyle
                            )
                        }
                        .padding(.trailing, 10)
                        .frame(width: m.activeWingWidth, height: notchH)
                    }
                    .padding(.horizontal, Model.topFillet)
                    .frame(width: m.collapsedWidth, height: notchH)
                    .transition(.opacity)
                } else if m.pomodoroWingVisible && m.sideBySideLiveWingsOn && m.agentWingVisible, let topAgent = agents.activeAgents.first {
                    let ringTint = pomo.alertRinging ? IslandPalette.appleGreen : (pomo.isBreak ? IslandPalette.warningAmber : m.accentColor)
                    let attn = topAgent.state.isAttentionState
                    let badgeText = topAgent.liveMetricsBadge() ?? topAgent.state.badgeTitle
                    HStack(spacing: 0) {
                        HStack(spacing: 4) {
                            PomodoroRingBadge(progress: pomo.alertRinging ? 1.0 : pomo.progress, tint: ringTint, size: 14)
                            Text(verbatim: pomo.alertRinging ? "Готово" : pomo.formatted)
                                .font(.system(size: 9.6, weight: .bold, design: .monospaced))
                                .foregroundColor(pomo.alertRinging ? IslandPalette.appleGreen : IslandPalette.inkPrimary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, 10)
                        .frame(width: m.activeWingWidth, height: notchH)

                        Color.clear.frame(width: notchW, height: notchH)

                        HStack(spacing: 3) {
                            Spacer(minLength: 0)
                            Image(systemName: attn ? "bell.badge.fill" : "terminal.fill")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundColor(attn ? IslandPalette.appleGreen : m.accentColor)
                            Text(verbatim: badgeText)
                                .font(.system(size: 9.2, weight: .bold, design: .monospaced))
                                .foregroundColor(attn ? IslandPalette.appleGreen : IslandPalette.inkPrimary)
                                .lineLimit(1)
                        }
                        .padding(.trailing, 10)
                        .frame(width: m.activeWingWidth, height: notchH)
                    }
                    .padding(.horizontal, Model.topFillet)
                    .frame(width: m.collapsedWidth, height: notchH)
                    .transition(.opacity)
                } else if m.pomodoroWingVisible {
                    let ringTint = pomo.alertRinging ? IslandPalette.appleGreen : (pomo.isBreak ? IslandPalette.warningAmber : m.accentColor)
                    HStack(spacing: 0) {
                        HStack(spacing: 4) {
                            PomodoroRingBadge(progress: pomo.alertRinging ? 1.0 : pomo.progress, tint: ringTint, size: 15)
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, 11)
                        .frame(width: m.activeWingWidth, height: notchH)

                        Color.clear.frame(width: notchW, height: notchH)

                        HStack(spacing: 4) {
                            Spacer(minLength: 0)
                            Text(verbatim: pomo.alertRinging ? "Готово!" : pomo.formatted)
                                .font(.system(size: 10.2, weight: .bold, design: .monospaced))
                                .foregroundColor(pomo.alertRinging ? IslandPalette.appleGreen : IslandPalette.inkPrimary)
                                .lineLimit(1)
                        }
                        .padding(.trailing, 10)
                        .frame(width: m.activeWingWidth, height: notchH)
                    }
                    .padding(.horizontal, Model.topFillet)
                    .frame(width: m.collapsedWidth, height: notchH)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if pomo.alertRinging {
                            pomo.dismissAlert()
                        } else {
                            pomo.toggle()
                        }
                    }
                    .transition(.opacity)
                } else if m.agentWingVisible, let topAgent = agents.activeAgents.first {
                    let attn = topAgent.state.isAttentionState
                    let badgeText = topAgent.liveMetricsBadge() ?? topAgent.state.badgeTitle
                    HStack(spacing: 0) {
                        HStack(spacing: 4) {
                            Image(systemName: attn ? "bell.badge.fill" : "terminal.fill")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(attn ? IslandPalette.appleGreen : m.accentColor)
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, 11)
                        .frame(width: m.activeWingWidth, height: notchH)

                        Color.clear.frame(width: notchW, height: notchH)

                        HStack(spacing: 0) {
                            Spacer(minLength: 0)
                            Text(verbatim: badgeText)
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundColor(attn ? IslandPalette.appleGreen : IslandPalette.inkPrimary)
                                .lineLimit(1)
                        }
                        .padding(.trailing, 10)
                        .frame(width: m.activeWingWidth, height: notchH)
                    }
                    .padding(.horizontal, Model.topFillet)
                    .frame(width: m.collapsedWidth, height: notchH)
                    .transition(.opacity)
                } else if m.webDropWingVisible {
                    HStack(spacing: 0) {
                        HStack(spacing: 4) {
                            Image(systemName: "qrcode")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(m.accentColor)
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, 11)
                        .frame(width: m.activeWingWidth, height: notchH)

                        Color.clear.frame(width: notchW, height: notchH)

                        HStack(spacing: 0) {
                            Spacer(minLength: 0)
                            Text(webDrop.receivedCount > 0 ? "+\(webDrop.receivedCount)" : "Wi-Fi")
                                .font(.system(size: 9.8, weight: .bold, design: .monospaced))
                                .foregroundColor(IslandPalette.appleGreen)
                                .lineLimit(1)
                        }
                        .padding(.trailing, 10)
                        .frame(width: m.activeWingWidth, height: notchH)
                    }
                    .padding(.horizontal, Model.topFillet)
                    .frame(width: m.collapsedWidth, height: notchH)
                    .transition(.opacity)
                } else if updater.shouldShowWingBadge {
                    HStack(spacing: 0) {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundColor(Color(red: 0.19, green: 0.84, blue: 0.29))
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, 11)
                        .frame(width: m.activeWingWidth, height: notchH)

                        Color.clear.frame(width: notchW, height: notchH)

                        HStack(spacing: 0) {
                            Spacer(minLength: 0)
                            Text(updater.installing ? "…" : (updater.latestVersion ?? "Update"))
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundColor(Color(red: 0.19, green: 0.84, blue: 0.29))
                                .lineLimit(1)
                        }
                        .padding(.trailing, 10)
                        .frame(width: m.activeWingWidth, height: notchH)
                    }
                    .padding(.horizontal, Model.topFillet)
                    .frame(width: m.collapsedWidth, height: notchH)
                    .transition(.opacity)
                } else if let wingQuote = m.activeWingTicker {
                    let trendTint = wingQuote.isPositive ? IslandPalette.appleGreen : IslandPalette.warningAmber
                    HStack(spacing: 0) {
                        HStack(spacing: 4) {
                            Text(wingQuote.symbol)
                                .font(.system(size: 9.8, weight: .bold, design: .monospaced))
                                .foregroundColor(m.accentColor)
                            SparklineShape(points: wingQuote.sparkline)
                                .stroke(trendTint, style: StrokeStyle(lineWidth: 1.25, lineCap: .round))
                                .frame(width: 24, height: 11)
                            Spacer(minLength: 0)
                        }
                        .padding(.leading, 10)
                        .frame(width: m.activeWingWidth, height: notchH)

                        Color.clear.frame(width: notchW, height: notchH)

                        HStack(spacing: 0) {
                            Spacer(minLength: 0)
                            Text(verbatim: wingQuote.priceText)
                                .font(.system(size: 9.8, weight: .bold, design: .monospaced))
                                .foregroundColor(IslandPalette.inkPrimary)
                                .lineLimit(1)
                        }
                        .padding(.trailing, 10)
                        .frame(width: m.activeWingWidth, height: notchH)
                    }
                    .padding(.horizontal, Model.topFillet)
                    .frame(width: m.collapsedWidth, height: notchH)
                    .transition(.opacity)
                }
            }

            if m.expanded {
                // ВАЖНО: внутренний контент всегда верстается под финальную ширину expW и высоту shellH,
                // чтобы AdaptiveFlowLayout (чипы и кольца) не пересчитывал перенос строк на каждом кадре пружины!
                let lay = IslandLayoutMetrics(width: expW, height: shellH, notchW: notchW, notchH: notchH, topRadius: 8, scale: s)
                let headerContentH = max(notchH, 28 * s)
                let topPad = CGFloat(m.topInset) * s

                ZStack(alignment: .bottomTrailing) {
                    VStack(spacing: lay.rowSpacing) {
                        // Отступ от верхней кромки экрана, чтобы шестерёнка, булавка и текст не прилипали к верхушке
                        HStack(spacing: 0) {
                            HStack(spacing: 0) {
                                if lay.showSubInHeader && !m.subs.isEmpty {
                                    Text((m.overBudget ? "⚠︎ " : "") + m.upcoming)
                                        .font(.system(size: 11 * s, weight: .medium))
                                        .foregroundColor(m.overBudget ? .orange : Color.white.opacity(0.62))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                        .help(m.overBudget ? "Бюджет превышен: \(Int(m.spent)) из \(Int(m.budget)) \(m.budgetSymbol)/мес" : "Ближайшее списание")
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.leading, 14 * s)
                            .padding(.trailing, 6 * s)
                            .frame(width: lay.sideSlotWidth, height: headerContentH)

                            Color.clear.frame(width: notchW, height: headerContentH)

                            HStack(spacing: (lay.isCompactWidth ? 3.5 : 4.5) * s) {
                                Spacer(minLength: 0)
                                let showUpdateBtn = updater.updateAvailable || updater.checking || updater.installing || lay.sideSlotWidth >= 92 * s
                                if showUpdateBtn {
                                    let updIcon: String = updater.updateAvailable
                                        ? "arrow.down.circle.fill"
                                        : ((updater.checking || updater.installing) ? "arrow.triangle.2.circlepath.circle.fill" : "arrow.triangle.2.circlepath")
                                    let updTint: Color = updater.updateAvailable
                                        ? IslandPalette.appleGreen
                                        : ((updater.checking || updater.installing) ? m.accentColor : Color.white.opacity(0.72))
                                    let updHelp: String = updater.updateAvailable
                                        ? "Доступна сборка \(updater.latestVersion ?? "") · Клик: скачать, пересобрать и перезапустить"
                                        : ((updater.checking || updater.installing)
                                            ? updater.statusText
                                            : "Проверить актуальность сборки и обновиться (сейчас v\(updater.currentVersion))")
                                    TactileIconButton(
                                        updIcon,
                                        size: 10.2 * s,
                                        pad: (lay.isCompactWidth ? 3.5 : 4.2) * s,
                                        tint: updTint,
                                        helpText: updHelp
                                    ) {
                                        if updater.updateAvailable {
                                            updater.installUpdate()
                                        } else {
                                            updater.checkAndAutoInstallIfNewer()
                                        }
                                    }
                                }
                                TactileIconButton("gearshape.fill", size: 10.2 * s, pad: (lay.isCompactWidth ? 3.5 : 4.2) * s, tint: Color.white.opacity(0.72), helpText: "Настройки MyNotch") {
                                    onOpenSettings()
                                }
                                if lay.sideSlotWidth >= 122 * s {
                                    TactileIconButton("eye.slash", size: 9.8 * s, pad: 4.0 * s, tint: Color.white.opacity(0.72), helpText: "Скрыть остров с экрана (\(m.hideHotKeyPreset.title))") {
                                        m.toggleManualIslandHidden()
                                    }
                                }
                                TactileIconButton(m.pinned ? "pin.fill" : "pin", size: 10.2 * s, pad: (lay.isCompactWidth ? 3.5 : 4.2) * s, tint: m.pinned ? m.accentColor : Color.white.opacity(0.72), helpText: m.pinned ? "Открепить (\(m.hotKeyPreset.title))" : "Закрепить (\(m.hotKeyPreset.title))") {
                                    m.pinned.toggle()
                                }
                                TactileIconButton("power", size: 9.8 * s, pad: (lay.isCompactWidth ? 3.5 : 4.2) * s, tint: Color.white.opacity(0.72), helpText: "Меню MyNotch: обновления, автозапуск, скрытие и выход") {
                                    if let onOpenPowerMenu = onOpenPowerMenu {
                                        onOpenPowerMenu()
                                    } else {
                                        m.collapseIslandNow()
                                    }
                                }
                            }
                            .padding(.leading, 4 * s)
                            .padding(.trailing, 10 * s)
                            .frame(width: lay.sideSlotWidth, height: headerContentH)
                        }
                        .padding(.top, topPad)
                        .frame(width: lay.innerWidth, height: headerContentH + topPad)

                        // Предупреждение, если пользователь запустил MyNotch из Загрузок / .dmg / временного карантина (иначе пропадёт после ребута!)
                        if installer.shouldShowMoveBanner {
                            HStack(spacing: 8 * s) {
                                Button {
                                    _ = installer.installToApplicationsAndRelaunch()
                                } label: {
                                    HStack(spacing: 6 * s) {
                                        Image(systemName: "folder.fill.badge.gearshape")
                                            .font(.system(size: 12 * s, weight: .bold))
                                            .foregroundColor(.orange)
                                        Text(installer.locationKind.warningBannerText)
                                            .font(.system(size: 10.5 * s, weight: .semibold))
                                            .foregroundColor(.white)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                                .help("Скопировать MyNotch.app в /Applications, включить автозапуск после перезагрузки и перезапустить")

                                Button {
                                    installer.bannerDismissed = true
                                    m.onChange?()
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9.5 * s, weight: .bold))
                                        .foregroundColor(.white.opacity(0.6))
                                        .padding(3 * s)
                                }
                                .buttonStyle(.plain)
                                .help("Скрыть подсказку")
                            }
                            .padding(.horizontal, 11 * s)
                            .padding(.vertical, 5.5 * s)
                            .background(
                                Capsule()
                                    .fill(Color.orange.opacity(0.20))
                                    .overlay(
                                        Capsule().stroke(Color.orange.opacity(0.62), lineWidth: 1.0)
                                    )
                            )
                            .padding(.horizontal, 16 * s)
                        }

                        // Плашка проверки актуальности, автообновления и пересборки прямо внутри острова
                        if updater.shouldShowBanner {
                            let isError = updater.statusText.hasPrefix("Ошибка") || updater.statusText.hasPrefix("Не удалось")
                            let bannerTint: Color = isError
                                ? IslandPalette.warningAmber
                                : ((updater.updateAvailable || !updater.checking) ? IslandPalette.appleGreen : m.accentColor)
                            let bannerIcon: String = {
                                if updater.installing || updater.checking { return "arrow.triangle.2.circlepath.circle.fill" }
                                if isError { return "exclamationmark.triangle.fill" }
                                if updater.updateAvailable { return "arrow.down.circle.fill" }
                                return "checkmark.circle.fill"
                            }()
                            let bannerText: String = {
                                if updater.installing || updater.checking {
                                    return updater.statusText.isEmpty ? "Проверяю и обновляю сборку…" : updater.statusText
                                }
                                if updater.updateAvailable {
                                    return "Вышло обновление \(updater.latestVersion ?? "") · Обновить в 1 клик"
                                }
                                return updater.statusText.isEmpty
                                    ? "Установлена актуальная сборка v\(updater.currentVersion)"
                                    : updater.statusText
                            }()

                            HStack(spacing: 8 * s) {
                                Button {
                                    if updater.updateAvailable {
                                        updater.installUpdate()
                                    } else if !updater.installing && !updater.checking {
                                        updater.checkAndAutoInstallIfNewer()
                                    }
                                } label: {
                                    HStack(spacing: 6 * s) {
                                        Image(systemName: bannerIcon)
                                            .font(.system(size: 12 * s, weight: .bold))
                                            .foregroundColor(bannerTint)
                                        Text(bannerText)
                                            .font(.system(size: 10.5 * s, weight: .semibold))
                                            .foregroundColor(IslandPalette.inkPrimary)
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                                .background(PointerCursorArea(.pointingHand))
                                .disabled(updater.installing || updater.checking)
                                .help(updater.releaseSummary.isEmpty ? "Проверить или скачать свежую сборку, переподписать и перезапустить MyNotch" : updater.releaseSummary)

                                if !updater.installing && !updater.checking && !updater.updateAvailable {
                                    Button {
                                        updater.installUpdate(force: true)
                                    } label: {
                                        Text("Пересобрать")
                                            .font(.system(size: 9.5 * s, weight: .semibold))
                                            .foregroundColor(IslandPalette.inkPrimary)
                                            .padding(.horizontal, 7 * s)
                                            .padding(.vertical, 2.5 * s)
                                            .background(
                                                RoundedRectangle(cornerRadius: 5 * s, style: .continuous)
                                                    .fill(Color.white.opacity(0.14))
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .background(PointerCursorArea(.pointingHand))
                                    .help("Скачать актуальный пакет заново, снять карантин, переподписать через codesign и перезапустить")
                                }

                                if !updater.installing {
                                    Button {
                                        updater.dismissBannerForCurrentLatest()
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 9.5 * s, weight: .bold))
                                            .foregroundColor(.white.opacity(0.6))
                                            .padding(3 * s)
                                    }
                                    .buttonStyle(.plain)
                                    .background(PointerCursorArea(.pointingHand))
                                    .help("Скрыть плашку")
                                }
                            }
                            .padding(.horizontal, 11 * s)
                            .padding(.vertical, 5 * s)
                            .background(
                                RoundedRectangle(cornerRadius: 9 * s, style: .continuous)
                                    .fill(bannerTint.opacity(0.16))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9 * s, style: .continuous)
                                            .stroke(bannerTint.opacity(0.58), lineWidth: 0.95)
                                    )
                            )
                            .padding(.horizontal, 16 * s)
                        }

                        if pomo.alertRinging {
                            HStack(spacing: 8 * s) {
                                Image(systemName: "timer")
                                    .font(.system(size: 12 * s, weight: .bold))
                                    .foregroundColor(IslandPalette.appleGreen)
                                Text("Таймер Помодоро завершён")
                                    .font(.system(size: 10.5 * s, weight: .semibold))
                                    .foregroundColor(IslandPalette.inkPrimary)
                                Spacer()
                                Button {
                                    pomo.dismissAlert()
                                } label: {
                                    Text("Сбросить")
                                        .font(.system(size: 9.8 * s, weight: .bold))
                                        .foregroundColor(.black)
                                        .padding(.horizontal, 9 * s)
                                        .padding(.vertical, 3 * s)
                                        .background(Capsule().fill(IslandPalette.appleGreen))
                                }
                                .buttonStyle(.plain)
                                .background(PointerCursorArea(.pointingHand))
                            }
                            .padding(.horizontal, 11 * s)
                            .padding(.vertical, 5 * s)
                            .background(
                                RoundedRectangle(cornerRadius: 9 * s, style: .continuous)
                                    .fill(IslandPalette.appleGreen.opacity(0.16))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9 * s, style: .continuous)
                                            .stroke(IslandPalette.appleGreen.opacity(0.65), lineWidth: 0.95)
                                    )
                            )
                            .padding(.horizontal, 16 * s)
                        }

                        if !m.onboardingCompleted {
                            NotchOnboardingBanner(m: m, scale: s)
                                .padding(.horizontal, 16 * s)
                        }

                        if m.workspace == .home {
                            if let np = m.nowPlaying {
                                VStack(spacing: 5.5 * s) {
                                    HStack(spacing: (lay.isCompactWidth ? 10 : 12) * s) {
                                        ArtworkThumb(track: np, size: lay.artworkSize, cornerRadius: (lay.isCompactHeight ? 7 : 10) * s)
                                        VStack(alignment: .leading, spacing: 2 * s) {
                                            Text(np.track)
                                                .font(.system(size: (lay.isCompactHeight ? 12.5 : 13.5) * s, weight: .semibold))
                                                .lineLimit(1)
                                                .truncationMode(.tail)
                                            HStack(spacing: 6 * s) {
                                                Text(np.artist)
                                                    .font(.system(size: (lay.isCompactHeight ? 10.5 : 11.5) * s))
                                                    .foregroundColor(Color.white.opacity(0.62))
                                                    .lineLimit(1)
                                                    .truncationMode(.tail)
                                                if lay.showPlayerBadge {
                                                    Text(np.playerName)
                                                        .font(.system(size: 9 * s, weight: .semibold))
                                                        .foregroundColor(m.waveformColor)
                                                        .padding(.horizontal, 6 * s)
                                                        .padding(.vertical, 1.5 * s)
                                                        .background(Capsule().fill(m.waveformColor.opacity(0.18)))
                                                        .fixedSize()
                                                }
                                            }
                                        }
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                        HStack(spacing: (lay.isCompactWidth ? 5 : 6.5) * s) {
                                            TactileIconButton("backward.fill", size: (lay.isCompactHeight ? 11.5 : 12.5) * s, pad: (lay.isCompactHeight ? 5.5 : 6.5) * s, helpText: "Предыдущий трек") {
                                                m.controlMusic("previous track")
                                            }
                                            TactileIconButton(np.playing ? "pause.fill" : "play.fill", size: (lay.isCompactHeight ? 12.5 : 14) * s, pad: (lay.isCompactHeight ? 6.5 : 7.5) * s, helpText: np.playing ? "Пауза" : "Воспроизвести") {
                                                m.controlMusic("playpause")
                                            }
                                            TactileIconButton("forward.fill", size: (lay.isCompactHeight ? 11.5 : 12.5) * s, pad: (lay.isCompactHeight ? 5.5 : 6.5) * s, helpText: "Следующий трек") {
                                                m.controlMusic("next track")
                                            }
                                            if !m.lyricsOn {
                                                TactileIconButton("sparkles.tv", size: (lay.isCompactHeight ? 11 : 12) * s, pad: (lay.isCompactHeight ? 5.5 : 6.2) * s, tint: m.waveformColor, helpText: "Открыть полноэкранную сцену Stage Mode (Esc для выхода)") {
                                                    MusicStageController.shared.present(model: m, screen: NSScreen.main)
                                                }
                                            }
                                        }
                                        .fixedSize()
                                    }

                                    if np.durationSeconds > 0 {
                                        TrackScrubBarView(track: np, accent: m.waveformColor, scale: s) { targetSec in
                                            m.seekMusic(to: targetSec)
                                        }
                                    }

                                    if m.lyricsOn {
                                        InlineLyricsPreviewView(m: m, track: np) {
                                            MusicStageController.shared.present(model: m, screen: NSScreen.main)
                                        }
                                    }
                                }
                                .padding(.horizontal, 18 * s)
                            }

                            if m.volumeBrightnessSlidersOn {
                                TactileSystemSlidersRow(m: m)
                            }

                            if m.quickLaunchDockOn {
                                QuickLaunchDockRow(m: m)
                            }

                            // Зелёные кольца заряда как в виджете macOS (MacBook + AirPods + Кейс AirPods + Клавиатура и гаджеты)
                            if m.batteryStyle == .rings && (m.showBattery || m.devicesOn) {
                                MacBatteryRingsBar(m: m)
                            }

                            ChipsRow(
                                m: m,
                                includeSubscriptionChip: !lay.showSubInHeader,
                                fontSize: lay.chipFontSize,
                                verticalPad: lay.chipVerticalPad
                            )

                            if !m.activeInlineDrawer.isEmpty {
                                IslandInlineDrawer(m: m, onOpenSettings: onOpenSettings)
                            }
                        } else if m.workspace == .shelf {
                            SpatialShelfWorkspaceView(m: m)
                            if m.activeInlineDrawer == "launcher" || m.activeInlineDrawer == "webdrop" {
                                IslandInlineDrawer(m: m, onOpenSettings: onOpenSettings)
                            }
                        } else if m.workspace == .studio {
                            StudioWorkspaceView(m: m)
                            if m.activeInlineDrawer == "launcher" {
                                IslandInlineDrawer(m: m, onOpenSettings: onOpenSettings)
                            }
                        } else if m.workspace == .dev {
                            DevMarketsWorkspaceView(m: m)
                            if !m.activeInlineDrawer.isEmpty {
                                IslandInlineDrawer(m: m, onOpenSettings: onOpenSettings)
                            }
                        }

                        Spacer(minLength: 0)

                        if m.modeBarStyle == .integrated {
                            IslandModeCapsuleBar(m: m, detachedFloating: false)
                                .padding(.horizontal, 14 * s)
                        }

                        HStack(spacing: 8 * s) {
                            if m.showBattery {
                                Button {
                                    // Клик переключает между зелёными кольцами Mac и компактным текстом 100%
                                    m.batteryStyleRaw = (m.batteryStyle == .rings)
                                        ? BatteryDisplayStyle.percentOnly.rawValue
                                        : BatteryDisplayStyle.rings.rawValue
                                } label: {
                                    HStack(spacing: 5 * s) {
                                        if m.macBatteryCharging {
                                            Circle()
                                                .fill(Color(red: 0.19, green: 0.84, blue: 0.29))
                                                .frame(width: 7 * s, height: 7 * s)
                                        }
                                        if m.batteryStyle == .percentOnly {
                                            Text("\(m.macBatteryPercent ?? 100)%")
                                                .font(.system(size: (lay.isCompactHeight ? 11.5 : 12.5) * s, weight: .semibold, design: .rounded))
                                                .foregroundColor(Color.white.opacity(0.92))
                                        } else {
                                            Image(systemName: "circle.dashed.inset.filled")
                                                .font(.system(size: 11 * s))
                                                .foregroundColor(Color(red: 0.19, green: 0.84, blue: 0.29))
                                            Text("Кольца")
                                                .font(.system(size: 10.5 * s, weight: .medium))
                                                .foregroundColor(.white.opacity(0.65))
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                                .help("Клик: переключить стиль индикации заряда (Зелёные кольца Mac / Просто 100%)")
                                .fixedSize()
                            }
                            Spacer(minLength: 4 * s)
                            if m.showEQ {
                                Button {
                                    let all = EqualizerStyle.allCases
                                    if let idx = all.firstIndex(of: m.eqStyle) {
                                        m.eqStyleRaw = all[(idx + 1) % all.count].rawValue
                                    }
                                } label: {
                                    EqualizerView(
                                        active: m.nowPlaying?.playing == true,
                                        accent: m.waveformColor,
                                        maxHeight: lay.eqMaxHeight,
                                        style: m.eqStyle
                                    )
                                }
                                .buttonStyle(.plain)
                                .background(PointerCursorArea(.pointingHand))
                                .help("Эквалайзер: \(m.eqStyle.title) · цвет \(m.accentPreset.title) (клик: сменить стиль)")
                                .fixedSize()
                            }
                            Spacer(minLength: 4 * s)
                            if m.showClock {
                                IslandLiveClockText(
                                    shortClock: lay.useShortClock,
                                    fontSize: (lay.isCompactHeight ? 12.5 : 14) * s
                                )
                            }
                        }
                        .padding(.leading, 18 * s)
                        .padding(.trailing, lay.bottomTrailingForHandle)
                        .padding(.bottom, lay.bottomPadding)
                    }
                    .frame(width: lay.innerWidth, height: shellH, alignment: .top)

                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10 * s, weight: .bold))
                        .foregroundColor(.white.opacity(0.65))
                        .padding(8 * s)
                        .contentShape(Rectangle())
                        .padding(.trailing, 3)
                        .padding(.bottom, max(4, lay.bottomPadding - 4))
                        .gesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .global)
                                .onChanged { _ in
                                    let mouse = NSEvent.mouseLocation
                                    if !m.resizing {
                                        m.resizing = true
                                        m.startW = m.width
                                        m.startH = m.height
                                        m.startMouse = mouse
                                    }
                                    let scaleDiv = max(0.85, m.uiScale)
                                    let targetW = m.startW + 2 * (mouse.x - m.startMouse.x) / scaleDiv
                                    let targetH = m.startH + (m.startMouse.y - mouse.y) / scaleDiv
                                    m.updateSize(width: targetW, height: targetH)
                                }
                                .onEnded { _ in
                                    m.resizing = false
                                    m.commitSize()
                                }
                        )
                }
                .padding(.horizontal, 8)
                .frame(width: expW, height: shellH, alignment: .top)
                .transition(.opacity)
            }
        }
        .frame(width: W, height: H, alignment: .top)
        .clipShape(shape)

        if m.expanded && m.modeBarStyle == .floating {
            IslandModeCapsuleBar(m: m, detachedFloating: true)
                .transition(.opacity)
        }
        }
        .frame(width: m.expanded ? expW : W, height: m.expanded ? totalExpH : H, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onDrop(of: [.fileURL, .plainText], isTargeted: nil) { providers in
            var handled = false
            for p in providers {
                if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                    handled = true
                    p.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                        var resolved: URL?
                        if let data = item as? Data {
                            resolved = URL(dataRepresentation: data, relativeTo: nil)
                        } else if let u = item as? URL {
                            resolved = u
                        }
                        if let url = resolved {
                            DispatchQueue.main.async {
                                if m.clipboardOn {
                                    _ = ClipboardNotesService.shared.addDroppedFile(url)
                                }
                                if m.fileTrayOn {
                                    FileTrayService.shared.addFileURL(url)
                                }
                                ClipboardNotesService.shared.showSnippetsTab = false
                                ClipboardNotesService.shared.filterKind = .shelf
                                m.selectWorkspace(.shelf)
                            }
                        }
                    }
                } else if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    handled = true
                    p.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { item, _ in
                        let str = (item as? String) ?? ((item as? Data).flatMap { String(data: $0, encoding: .utf8) })
                        if let s = str {
                            DispatchQueue.main.async {
                                _ = FileTrayService.shared.addDroppedText(s)
                                ClipboardNotesService.shared.showSnippetsTab = false
                                ClipboardNotesService.shared.filterKind = .shelf
                                m.selectWorkspace(.shelf)
                            }
                        }
                    }
                }
            }
            return handled
        }
        .contextMenu {
            Button(m.pinned ? "Открепить (\(m.hotKeyPreset.title))" : "Закрепить (\(m.hotKeyPreset.title))") { m.pinned.toggle() }
            Button("Скрыть остров с экрана (\(m.hideHotKeyPreset.title))") { m.toggleManualIslandHidden() }
            Toggle("Показывать остров только по кнопке (\(m.hotKeyPreset.title))", isOn: $m.showOnlyOnHotKey)
            Toggle("Автоскрытие в играх и полном экране", isOn: $m.autoHideInGames)
            Divider()
            Menu("Рабочее пространство (\(m.workspace.title))") {
                ForEach(IslandWorkspace.allCases) { ws in
                    Button((m.workspace == ws ? "✓ " : "") + ws.title) {
                        m.selectWorkspace(ws)
                    }
                }
            }
            Menu("Панель пространств (\(m.modeBarStyle.shortTitle))") {
                ForEach(ModeBarStyle.allCases) { st in
                    Button((m.modeBarStyle == st ? "✓ " : "") + st.title) {
                        m.modeBarStyleRaw = st.rawValue
                    }
                }
            }
            if m.nowPlaying != nil {
                Button("Открыть полноэкранный Stage Mode") {
                    MusicStageController.shared.present(model: m, screen: NSScreen.main)
                }
            }
            Button("Лаунчер и калькулятор (⌥Space)") { m.toggleDrawerViaHotKey("launcher") }
            Button("Буфер обмена и сниппеты (⌥⌘V)") { m.toggleDrawerViaHotKey("clipboard") }
            Button("Раскладка окон (замена Rectangle)") { m.toggleDrawerViaHotKey("windows") }
            Button(SystemCommandsService.shared.caffeinateActive ? "Выключить Кофеин" : "Включить Кофеин (не спать)") {
                SystemCommandsService.shared.toggleCaffeinateQuick()
            }
            Divider()
            Menu("Тема поверхности (\(m.theme.shortTitle))") {
                ForEach(IslandTheme.allCases) { t in
                    Button((m.theme == t ? "✓ " : "") + t.title) {
                        m.selectTheme(t)
                    }
                }
            }
            Menu("Акцентный цвет (\(m.accentPreset.title))") {
                ForEach(IslandAccent.allCases) { acc in
                    Button((m.accentPreset == acc ? "✓ " : "") + acc.title) {
                        m.selectAccent(acc.rawValue)
                    }
                }
            }
            Menu("Масштаб интерфейса (\(Int((m.uiScale * 100).rounded()))%)") {
                ForEach([0.9, 1.0, 1.15, 1.30, 1.45, 1.60, 1.75], id: \.self) { sc in
                    let pct = Int((sc * 100).rounded())
                    let current = abs(m.uiScale - sc) < 0.03
                    Button((current ? "✓ " : "") + "\(pct)%") {
                        m.uiScale = sc
                    }
                }
            }
            Menu("Питомцы вокруг острова") {
                ForEach(PetSelection.allCases) { sel in
                    Button((m.petSelection == sel ? "✓ " : "") + sel.title) {
                        m.petModeRaw = sel.rawValue
                    }
                }
                if m.petSelection.isEnabled {
                    Divider()
                    if m.petBallEnabled {
                        Button("Бросить мячик сейчас") { PetWorldService.shared.tossBallNow() }
                    }
                    if m.petFoodEnabled {
                        Button("Насыпать полные миски и покормить") { PetWorldService.shared.refillBowlsAndCallToEat() }
                    }
                    if m.petPropsEnabled {
                        Button("Позвать к будке / когтеточке") { PetWorldService.shared.sendPetsHome() }
                    }
                    Divider()
                    Toggle("Миски с едой", isOn: $m.petFoodEnabled)
                    Toggle("Игра с мячиком", isOn: $m.petBallEnabled)
                    Toggle("Будка и когтеточка", isOn: $m.petPropsEnabled)
                }
            }
            Menu("Стиль индикации заряда") {
                ForEach(BatteryDisplayStyle.allCases) { bs in
                    Button((m.batteryStyle == bs ? "✓ " : "") + bs.title) {
                        m.batteryStyleRaw = bs.rawValue
                    }
                }
            }
            Menu("Стиль эквалайзера") {
                ForEach(EqualizerStyle.allCases) { st in
                    Button(st.title) { m.eqStyleRaw = st.rawValue }
                }
            }
            Menu("Таймер Помодоро") {
                Button(PomodoroService.shared.running ? "Пауза" : "Старт") { PomodoroService.shared.toggle() }
                Divider()
                ForEach(PomodoroService.presets, id: \.self) { mins in
                    Button("Запустить на \(mins) мин") { PomodoroService.shared.applyCustomMinutes(mins, startImmediately: true) }
                }
            }
            Button("Синхронизировать Календарь") { CalendarService.shared.syncNow() }
            Button("Обновить Bluetooth и API-квоты") {
                DevicesService.shared.refresh()
                QuotaService.shared.refreshAll()
            }
            Divider()
            Button(
                updater.updateAvailable
                    ? "Установить обновление \(updater.latestVersion ?? "") и перезапустить"
                    : "Проверить обновления и актуальность (v\(updater.currentVersion))"
            ) {
                if updater.updateAvailable {
                    updater.installUpdate()
                } else {
                    updater.checkAndAutoInstallIfNewer()
                }
            }
            Button("Пересобрать и переустановить актуальную сборку") {
                updater.installUpdate(force: true)
            }
            Button("Настройки…") { onOpenSettings() }
            Button("Выйти") { NSApp.terminate(nil) }
        }
    }
}

// MARK: - Settings Window (Anti-Slop Native macOS Sidebar Preferences)

public enum SettingsTab: String, CaseIterable, Identifiable {
    case appearance = "Остров и вид"
    case modes = "Режимы"
    case pets = "Питомцы"
    case widgets = "Устройства и дела"
    case subscriptions = "Подписки и ИИ-квоты"
    case system = "Система"
    public var id: String { rawValue }

    public var symbolName: String {
        switch self {
        case .appearance: return "paintbrush.pointed.fill"
        case .modes: return "square.grid.2x2.fill"
        case .pets: return "pawprint.fill"
        case .widgets: return "cpu"
        case .subscriptions: return "creditcard.fill"
        case .system: return "gearshape.2.fill"
        }
    }

    public var groupTitle: String {
        switch self {
        case .appearance, .modes: return "Интерфейс"
        case .pets, .widgets: return "Окружение"
        case .subscriptions, .system: return "Сервисы"
        }
    }
}

public final class SettingsFormState: ObservableObject {
    public static let shared = SettingsFormState()

    @Published public var tab: SettingsTab = .appearance

    public func openSupportSection() {
        tab = .system
        DonationService.shared.refreshIfNeeded(force: false)
    }

    // Подписки
    @Published public var name = ""
    @Published public var price = ""
    @Published public var currency = "USD"
    @Published public var date = Date()
    @Published public var cycle = "month"
    @Published public var note = ""
    @Published public var subValidationError = ""

    // Квоты по API
    @Published public var quotaProvider: QuotaProviderKind = .openrouter
    @Published public var quotaTitle = ""
    @Published public var quotaKey = ""
    @Published public var quotaLimit = ""
    @Published public var quotaInitialUsed = ""

    // Гибкий Помодоро и часы
    @Published public var customWorkText = ""
    @Published public var customBreakText = ""
    @Published public var watchManual = ""
    @Published public var backupMessage = ""

    public init() {}
}

public struct Card<Content: View>: View {
    let title: String
    let content: Content
    public init(_ title: String, @ViewBuilder _ content: () -> Content) {
        self.title = title
        self.content = content()
    }
    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 13, weight: .semibold))
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color.primary.opacity(0.11), lineWidth: 0.9)
                )
        )
    }
}

public struct SettingsView: View {
    @ObservedObject var m: Model
    @ObservedObject var d = SettingsFormState.shared
    @ObservedObject var devices = DevicesService.shared
    @ObservedObject var calendar = CalendarService.shared
    @ObservedObject var pomo = PomodoroService.shared
    @ObservedObject var quotas = QuotaService.shared
    @ObservedObject var audioBeat = AudioBeatService.shared
    @ObservedObject var petWorld = PetWorldService.shared
    @ObservedObject var updater = Updater.shared
    @ObservedObject var installer = AppInstallService.shared
    @ObservedObject var loginService = LaunchAtLoginService.shared
    @ObservedObject var winMgr = WindowManagerService.shared
    @ObservedObject var gameDetector = FullscreenGameDetector.shared
    @ObservedObject var depth = StageDepthMaskService.shared
    @ObservedObject var donations = DonationService.shared

    public init(m: Model) { self.m = m }

    var agentSubs: Int { m.subs.filter { $0.source != "вручную" }.count }

    public var body: some View {
        HStack(spacing: 0) {
            settingsSidebar
            Divider()
            VStack(spacing: 0) {
                detailHeader
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        switch d.tab {
                        case .appearance:
                            appearanceTab
                        case .modes:
                            modesTab
                        case .pets:
                            petsTab
                        case .widgets:
                            widgetsTab
                        case .subscriptions:
                            subscriptionsTab
                        case .system:
                            systemTab
                        }
                    }
                    .padding(18)
                }
            }
        }
        .frame(width: 780, height: 650)
        .onAppear {
            m.settingsPreviewActive = (d.tab == .appearance || d.tab == .modes)
        }
        .onChange(of: d.tab) { nextTab in
            m.settingsPreviewActive = (nextTab == .appearance || nextTab == .modes)
        }
    }

    private var settingsSidebar: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [m.theme.topFillColor, m.theme.fillColor],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 34, height: 34)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(m.theme == .classic ? Color.white.opacity(0.22) : m.theme.borderColor, lineWidth: 1.0)
                        )
                    IOSWaveformView(active: m.nowPlaying?.playing == true, color: m.accentColor, maxHeight: 13, style: m.eqStyle)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("MyNotch")
                        .font(.system(size: 13.5, weight: .bold))
                    Text("v\(updater.currentVersion)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 14)

            VStack(alignment: .leading, spacing: 12) {
                sidebarGroup(title: "Интерфейс", tabs: [.appearance, .modes])
                sidebarGroup(title: "Окружение", tabs: [.pets, .widgets])
                sidebarGroup(title: "Сервисы", tabs: [.subscriptions, .system])
            }
            .padding(.horizontal, 10)

            Spacer()

            VStack(alignment: .leading, spacing: 6) {
                Divider()
                HStack(spacing: 6) {
                    Button {
                        m.handlePrimaryIslandButton(fullscreenOrGameActive: gameDetector.isFullscreenOrGameActive)
                    } label: {
                        Text(m.islandHidden ? "Показать остров" : (m.pinned ? "Открепить" : "Закрепить"))
                            .font(.system(size: 11.5, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .background(PointerCursorArea(.pointingHand))

                    Button {
                        NSApp.terminate(nil)
                    } label: {
                        Text("Выйти")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .background(PointerCursorArea(.pointingHand))
                    .help("Закрыть MyNotch (⌘Q)")
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 12)
        }
        .frame(width: 196)
        .frame(maxHeight: .infinity)
        .background(Color.primary.opacity(0.025))
    }

    private func sidebarGroup(title: String, tabs: [SettingsTab]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(.secondary)
                .padding(.horizontal, 8)
                .padding(.bottom, 2)

            ForEach(tabs) { tab in
                let selected = d.tab == tab
                LocalHoverRegion { hovered in
                    Button {
                        d.tab = tab
                    } label: {
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(selected ? m.settingsAccentColor : Color.clear)
                                .frame(width: 3, height: 15)
                            Image(systemName: tab.symbolName)
                                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                                .foregroundColor(selected ? m.settingsAccentColor : .secondary)
                                .frame(width: 16)
                            Text(tab.rawValue)
                                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                                .foregroundColor(selected ? .primary : .secondary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 6.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(selected ? m.settingsAccentColor.opacity(0.14) : (hovered ? Color.primary.opacity(0.06) : Color.clear))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .stroke(selected ? m.settingsAccentColor.opacity(0.45) : (hovered ? Color.primary.opacity(0.14) : Color.clear), lineWidth: 0.9)
                                )
                        )
                        .contentShape(Rectangle())
                        .background(PointerCursorArea(.pointingHand))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var detailHeader: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(d.tab.rawValue)
                    .font(.system(size: 15, weight: .bold))
                Text(
                    !updater.statusText.isEmpty
                        ? updater.statusText
                        : "Режим: \(m.workspace.title) · Панель: \(m.modeBarStyle.shortTitle) · Хоткей: \(m.hotKeyPreset.title)"
                )
                .font(.system(size: 11.5))
                .foregroundColor(updater.updateAvailable ? .green : .secondary)
                .lineLimit(1)
            }
            Spacer()
            Button(
                updater.installing
                    ? "Обновляю…"
                    : (updater.checking
                        ? "Проверяю…"
                        : (updater.updateAvailable ? "Обновить \(updater.latestVersion ?? "")" : "Проверить обновления"))
            ) {
                if updater.updateAvailable {
                    updater.installUpdate()
                } else {
                    updater.checkAndAutoInstallIfNewer()
                }
            }
            .disabled(updater.installing || updater.checking)
            .background(PointerCursorArea(.pointingHand))

            Button {
                d.openSupportSection()
            } label: {
                Label("Поддержать", systemImage: "heart.fill")
            }
            .background(PointerCursorArea(.pointingHand))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    // MARK: Tab 2 - Pets Around Dynamic Island (Dog, Cat, Doghouse, Scratching Post, Bowls & Ball)

    private var petsTab: some View {
        Group {
            Card("Живые питомцы вокруг динамического острова") {
                PetSettingsPreviewView(m: m)

                let allSelections = PetSelection.allCases
                let rows = [Array(allSelections.prefix(4)), Array(allSelections.dropFirst(4))]
                VStack(spacing: 6) {
                    ForEach(0..<rows.count, id: \.self) { rIdx in
                        HStack(spacing: 8) {
                            ForEach(rows[rIdx]) { sel in
                                let active = m.petSelection == sel
                                let icon: String = {
                                    switch sel {
                                    case .off: return "nosign"
                                    case .dog: return "pawprint.fill"
                                    case .cat: return "cat.fill"
                                    case .parrot: return "bird.fill"
                                    case .fox: return "flame.fill"
                                    case .robodog: return "cpu.fill"
                                    case .both: return "heart.circle.fill"
                                    case .all: return "sparkles"
                                    }
                                }()
                                Button {
                                    m.petModeRaw = sel.rawValue
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: icon).font(.system(size: 11))
                                        Text(sel.title)
                                            .font(.system(size: 11, weight: active ? .semibold : .regular))
                                            .lineLimit(1)
                                    }
                                    .padding(.vertical, 6)
                                    .padding(.horizontal, 8)
                                    .frame(maxWidth: .infinity)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(active ? m.settingsAccentColor.opacity(0.16) : Color.primary.opacity(0.05))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .stroke(active ? m.settingsAccentColor : Color.primary.opacity(0.10), lineWidth: active ? 1.4 : 0.7)
                                            )
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                Text("Интерактив: погладьте любого питомца курсором мыши (пустит сердечки), схватите и бросьте мячик мышкой, а под музыку питомцы пританцовывают в такт басу.")
                    .font(.caption)
                    .foregroundColor(.secondary)

                if m.petSelection.isEnabled && !petWorld.uiStatusSummary.isEmpty {
                    Divider()
                    ForEach(petWorld.uiStatusSummary) { pet in
                        HStack(spacing: 10) {
                            Image(systemName: pet.species.symbolName)
                                .foregroundColor(m.settingsAccentColor)
                            Text(pet.species.displayName)
                                .font(.system(size: 12.5, weight: .semibold))
                                .frame(width: 68, alignment: .leading)
                            Text(pet.state.label(for: pet.species))
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                            Spacer()
                            if m.petFoodEnabled {
                                Text("Сытость \(max(0, 100 - Int(pet.hunger)))%")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(pet.hunger > 70 ? .orange : .secondary)
                            }
                            Text("Бодрость \(Int(pet.energy))%")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }

            Card("Миски и еда (можно выбрать корм или полностью отключить)") {
                HStack {
                    Toggle("Показывать миски с едой (питомцы сами подходят кушать, когда проголодаются)", isOn: $m.petFoodEnabled)
                    Spacer()
                    if m.petFoodEnabled && m.petSelection.isEnabled {
                        Button("Насыпать и покормить") {
                            PetWorldService.shared.refillBowlsAndCallToEat()
                        }
                    }
                }

                if m.petFoodEnabled {
                    HStack(spacing: 8) {
                        ForEach(PetFoodKind.allCases) { food in
                            let chosen = m.petFood == food
                            Button {
                                m.petFoodRaw = food.rawValue
                            } label: {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(food.fillColor)
                                        .frame(width: 9, height: 9)
                                        .overlay(Circle().stroke(Color.black.opacity(0.35), lineWidth: 0.6))
                                    Text(food.title)
                                        .font(.system(size: 11.5, weight: chosen ? .semibold : .regular))
                                        .lineLimit(1)
                                }
                                .padding(.vertical, 6)
                                .padding(.horizontal, 9)
                                .frame(maxWidth: .infinity)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(chosen ? m.settingsAccentColor.opacity(0.15) : Color.primary.opacity(0.04))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .stroke(chosen ? m.settingsAccentColor : Color.primary.opacity(0.10), lineWidth: chosen ? 1.3 : 0.7)
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            Card("Мячик, будка у собаки, когтеточка у кота и характер") {
                HStack {
                    Toggle("Игра с мячиком (питомцы пинают мячик лапой и гоняют его под островом)", isOn: $m.petBallEnabled)
                    Spacer()
                    if m.petBallEnabled && m.petSelection.isEnabled {
                        Button("Бросить мячик") {
                            PetWorldService.shared.tossBallNow()
                        }
                    }
                }

                HStack {
                    Toggle("Маленькая будка для собаки и когтеточка с помпоном для кота", isOn: $m.petPropsEnabled)
                    Spacer()
                    if m.petPropsEnabled && m.petSelection.isEnabled {
                        Button("Отправить отдыхать") {
                            PetWorldService.shared.sendPetsHome()
                        }
                    }
                }

                Divider()

                HStack {
                    Text("Темп активности").frame(width: 130, alignment: .leading)
                    Picker("", selection: $m.petPaceRaw) {
                        ForEach(PetActivityPace.allCases) { p in
                            Text(p.title).tag(p.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                HStack {
                    Text("Ночной фонарик будки").frame(width: 145, alignment: .leading)
                    Picker("", selection: $m.nightLanternRaw) {
                        ForEach(NightLanternMode.allCases) { mode in
                            Text(mode.title).tag(mode.rawValue)
                        }
                    }
                }

                HStack {
                    Text("Размер питомцев").frame(width: 145, alignment: .leading)
                    Slider(value: $m.petScale, in: 0.75...1.45)
                    Text("\(Int((m.petScale * 100).rounded()))%")
                        .font(.system(size: 11.5, design: .monospaced))
                        .frame(width: 48, alignment: .trailing)
                }
            }
        }
    }

    // MARK: Tab 1 - Appearance & Equalizer Styles

    private var appearanceTab: some View {
        Group {
            Card("Цветовая тема поверхности и акцентный цвет") {
                // Живой мини-макет раскрытого острова прямо внутри карточки настроек
                HStack(spacing: 12) {
                    HStack(spacing: 6) {
                        Image(systemName: "rectangle.split.2x1")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(m.accentColor)
                        Text("Окна")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(IslandPalette.inkPrimary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(m.accentColor.opacity(0.20))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(m.accentColor, lineWidth: 1.2)
                            )
                    )

                    HStack(spacing: 6) {
                        Image(systemName: "network")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(IslandPalette.iconNeutral)
                        Text("localhost")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(IslandPalette.inkSecondary)
                        Text(verbatim: ":3000")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundColor(m.accentColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(m.accentColor.opacity(0.15))
                            )
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                            .fill(m.theme.cellFillColor)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                                    .stroke(m.theme.rimColor.opacity(0.45), lineWidth: 0.75)
                            )
                    )

                    Spacer()

                    VStack(alignment: .trailing, spacing: 1) {
                        Text("\(m.theme.title) · \(m.accentPreset.title)")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(IslandPalette.inkPrimary)
                        Text(m.islandHidden ? "Остров скрыт (⌃⌥H)" : "Живое превью активно сверху")
                            .font(.system(size: 9.5))
                            .foregroundColor(IslandPalette.inkMuted)
                    }

                    EqualizerView(active: true, accent: m.waveformColor, maxHeight: 17, style: m.eqStyle)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [m.theme.topFillColor, m.theme.fillColor],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(m.theme == .classic ? m.accentColor.opacity(0.45) : m.theme.borderColor, lineWidth: 1.1)
                        )
                        .overlay(alignment: .bottom) {
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [m.accentColor.opacity(0.0), m.accentColor.opacity(0.55), m.accentColor.opacity(0.0)],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: 190, height: 1.2)
                        }
                )

                Text("Тема поверхности")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.secondary)

                HStack(spacing: 8) {
                    ForEach(IslandTheme.allCases) { t in
                        let selected = m.theme == t
                        Button {
                            m.selectTheme(t)
                        } label: {
                            HStack(spacing: 7) {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [t.topFillColor, t.fillColor],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .frame(width: 24, height: 16)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .stroke(t == .classic ? Color.white.opacity(0.32) : t.rimColor, lineWidth: 1.0)
                                    )
                                Text(t.title)
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(m.settingsAccentColor)
                                }
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 7)
                            .frame(maxWidth: .infinity)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(selected ? m.settingsAccentColor.opacity(0.14) : Color.primary.opacity(0.04))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .stroke(selected ? m.settingsAccentColor : Color.primary.opacity(0.12), lineWidth: selected ? 1.4 : 0.75)
                                    )
                            )
                            .background(PointerCursorArea(.pointingHand))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text("Акцентный цвет")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.secondary)

                let allAccents = IslandAccent.allCases
                let accentRows = [Array(allAccents.prefix(4)), Array(allAccents.dropFirst(4))]
                VStack(spacing: 6) {
                    ForEach(0..<accentRows.count, id: \.self) { rIdx in
                        HStack(spacing: 8) {
                            ForEach(accentRows[rIdx]) { acc in
                                let selected = m.accentPreset == acc
                                Button {
                                    m.selectAccent(acc.rawValue)
                                } label: {
                                    HStack(spacing: 7) {
                                        ZStack {
                                            Circle()
                                                .fill(Color.black.opacity(0.82))
                                                .frame(width: 16, height: 16)
                                            Circle()
                                                .fill(acc.color)
                                                .frame(width: 12, height: 12)
                                        }
                                        Text(acc.title)
                                            .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                                            .lineLimit(1)
                                        Spacer(minLength: 0)
                                        if selected {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundColor(m.settingsAccentColor)
                                        }
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 6.5)
                                    .frame(maxWidth: .infinity)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(selected ? m.settingsAccentColor.opacity(0.14) : Color.primary.opacity(0.04))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .stroke(selected ? m.settingsAccentColor : Color.primary.opacity(0.12), lineWidth: selected ? 1.4 : 0.75)
                                            )
                                    )
                                    .background(PointerCursorArea(.pointingHand))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                Toggle("Окрашивать эквалайзер и бейдж плеера в тон обложки трека (вместо акцентного цвета)", isOn: $m.autoTintWaveform)
                    .font(.system(size: 12))
            }

            Card("Живой эквалайзер в такт музыке (выбор стиля)") {
                HStack {
                    Toggle("Показывать эквалайзер на острове", isOn: $m.showEQ)
                    Spacer()
                    Text(audioBeat.liveAudioActive ? "Системный звук CoreAudio активен" : "Режим: ожидание музыки / адаптивный бит")
                        .font(.caption)
                        .foregroundColor(audioBeat.liveAudioActive ? .green : .secondary)
                }

                HStack(spacing: 10) {
                    ForEach(EqualizerStyle.allCases) { st in
                        let selected = m.eqStyle == st
                        Button {
                            m.eqStyleRaw = st.rawValue
                        } label: {
                            VStack(spacing: 8) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [m.theme.topFillColor, m.theme.fillColor],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                        .frame(height: 36)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .stroke(m.theme == .classic ? Color.white.opacity(0.16) : m.theme.borderColor, lineWidth: 0.8)
                                        )
                                    EqualizerView(active: true, accent: m.waveformColor, maxHeight: 19, style: st)
                                }
                                HStack(spacing: 4) {
                                    Image(systemName: st.iconName).font(.system(size: 10.5))
                                    Text(st.title).font(.system(size: 11, weight: selected ? .semibold : .regular))
                                        .lineLimit(1)
                                }
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(selected ? m.settingsAccentColor.opacity(0.15) : Color.primary.opacity(0.04))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(selected ? m.settingsAccentColor : Color.primary.opacity(0.10), lineWidth: selected ? 1.4 : 0.7)
                                    )
                            )
                            .background(PointerCursorArea(.pointingHand))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Toggle("Показывать обложку и эквалайзер по бокам выреза в свёрнутом виде", isOn: $m.showWings)
            }

            Card("Стиль индикации заряда (MacBook, AirPods, кейс и клавиатура)") {
                Picker("", selection: $m.batteryStyleRaw) {
                    ForEach(BatteryDisplayStyle.allCases) { bs in
                        Text(bs.title).tag(bs.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Text("Кольца показывают уровень заряда и зелёную молнию при питании. Компактный режим выводит только процент.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Card("Масштаб и габариты острова (2K / 4K)") {
                HStack(spacing: 10) {
                    Text("Увеличение UI").frame(width: 115, alignment: .leading)
                    Slider(value: $m.uiScale, in: 0.85...1.75, step: 0.05)
                    Text("\(Int((m.uiScale * 100).rounded()))%")
                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                        .foregroundColor(m.settingsAccentColor)
                        .frame(width: 55, alignment: .trailing)
                }
                HStack(spacing: 6) {
                    Text("Быстрый выбор:").font(.caption).foregroundColor(.secondary)
                    ForEach([1.0, 1.15, 1.30, 1.45, 1.60, 1.75], id: \.self) { sc in
                        let pct = Int((sc * 100).rounded())
                        Button("\(pct)%") { m.uiScale = sc }
                            .background(PointerCursorArea(.pointingHand))
                    }
                }
                Divider()
                HStack {
                    Text("Отступ от верха").frame(width: 115, alignment: .leading)
                    Slider(value: $m.topInset, in: 0...24, step: 1)
                    Text("\(Int(m.topInset)) pt").frame(width: 62, alignment: .trailing)
                }
                HStack {
                    Text("Базовая ширина").frame(width: 115, alignment: .leading)
                    Slider(value: $m.width, in: 360...1150)
                    Text("\(Int(m.effectiveExpandedWidth)) pt").frame(width: 62, alignment: .trailing)
                }
                HStack {
                    Text("Мин. высота").frame(width: 115, alignment: .leading)
                    Slider(value: $m.height, in: 160...650)
                    Text("\(Int(m.effectiveExpandedHeight)) pt").frame(width: 62, alignment: .trailing)
                }
                HStack {
                    Button("Сбросить (100%, 500×222)") { m.uiScale = 1.0; m.width = 500; m.height = 222; m.topInset = 7 }
                        .background(PointerCursorArea(.pointingHand))
                    Button("Пресет 4K (135%)") { m.uiScale = 1.35 }
                        .background(PointerCursorArea(.pointingHand))
                }
            }
        }
    }

    // MARK: Tab 2 - Modes & Workspace Switching (Anti-Slop Redesigned)

    private var modesTab: some View {
        Group {
            Card("Пространства острова (активный режим сейчас: \(m.workspace.title))") {
                HStack(spacing: 8) {
                    ForEach(IslandWorkspace.allCases) { ws in
                        let selected = m.workspace == ws
                        LocalHoverRegion { hovered in
                            Button {
                                m.selectWorkspace(ws)
                                m.pinned = true
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 6) {
                                        Image(systemName: ws.symbolName)
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundColor(selected ? m.settingsAccentColor : .secondary)
                                        Text(ws.title)
                                            .font(.system(size: 12, weight: selected ? .bold : .semibold))
                                            .foregroundColor(.primary)
                                        Spacer(minLength: 0)
                                        if selected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 11))
                                                .foregroundColor(m.settingsAccentColor)
                                        }
                                    }
                                    Text(workspaceShortSummary(ws))
                                        .font(.system(size: 10.5))
                                        .foregroundColor(.secondary)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                }
                                .padding(10)
                                .frame(maxWidth: .infinity, minHeight: 68, alignment: .topLeading)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(selected ? m.settingsAccentColor.opacity(0.14) : (hovered ? Color.primary.opacity(0.06) : Color.primary.opacity(0.035)))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .stroke(selected ? m.settingsAccentColor : (hovered ? Color.primary.opacity(0.22) : Color.primary.opacity(0.11)), lineWidth: selected ? 1.4 : 0.85)
                                        )
                                )
                                .contentShape(Rectangle())
                                .background(PointerCursorArea(.pointingHand))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if m.workspace == .studio {
                    HStack(spacing: 10) {
                        Text("Инструмент в Студии:")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                        Picker("", selection: $m.studioSubmodeRaw) {
                            ForEach(StudioSubmode.allCases) { sub in
                                Text(sub.title).tag(sub.rawValue)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 240)
                        Spacer()
                    }
                }

                Divider()

                Text("Расположение переключателя вкладок")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)

                HStack(spacing: 10) {
                    ForEach(ModeBarStyle.allCases) { barStyle in
                        let selected = m.modeBarStyle == barStyle
                        LocalHoverRegion { hovered in
                            Button {
                                m.modeBarStyleRaw = barStyle.rawValue
                            } label: {
                                HStack(spacing: 10) {
                                    VStack(spacing: 3) {
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(Color.primary.opacity(0.22))
                                            .frame(width: 44, height: 14)
                                        if barStyle == .floating {
                                            Capsule()
                                                .fill(selected ? m.settingsAccentColor : Color.primary.opacity(0.32))
                                                .frame(width: 34, height: 5)
                                        }
                                    }
                                    .frame(width: 48, height: 24)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(barStyle.shortTitle)
                                            .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                            .foregroundColor(.primary)
                                            .lineLimit(1)
                                        Text(barStyle == .floating ? "Отдельная капсула под островом" : "Встроенная строка снизу")
                                            .font(.system(size: 10.5))
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                    if selected {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 10.5, weight: .bold))
                                            .foregroundColor(m.settingsAccentColor)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(selected ? m.settingsAccentColor.opacity(0.14) : (hovered ? Color.primary.opacity(0.06) : Color.primary.opacity(0.035)))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .stroke(selected ? m.settingsAccentColor : (hovered ? Color.primary.opacity(0.22) : Color.primary.opacity(0.11)), lineWidth: selected ? 1.4 : 0.85)
                                        )
                                )
                                .contentShape(Rectangle())
                                .background(PointerCursorArea(.pointingHand))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            Card("Показ острова, экраны и горячие клавиши") {
                if installer.locationKind.needsMoveToApplications {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                        Text("MyNotch запущен не из /Applications, после перезагрузки Mac он может не стартовать.")
                            .font(.footnote)
                            .foregroundColor(.orange)
                        Spacer()
                        Button("Перенести в Программы") {
                            _ = installer.installToApplicationsAndRelaunch()
                        }
                        .background(PointerCursorArea(.pointingHand))
                    }
                    Divider()
                }

                Toggle("Закрепить остров раскрытым на экране", isOn: $m.pinned)
                Toggle("Показывать только по кнопке (\(m.hotKeyPreset.title)), без раскрытия от мыши", isOn: $m.showOnlyOnHotKey)
                Toggle("Скрывать автоматически в играх и полноэкранных окнах", isOn: $m.autoHideInGames)
                Toggle("Скрыть остров сейчас (возврат по \(m.hideHotKeyPreset.title) или из строки меню)", isOn: $m.islandHidden)

                if m.autoHideInGames && gameDetector.isFullscreenOrGameActive && !gameDetector.activeReason.isEmpty {
                    Text("Сейчас активно автоскрытие (\(gameDetector.activeReason)). Вызовите остров клавишами \(m.hotKeyPreset.title).")
                        .font(.caption)
                        .foregroundColor(m.settingsAccentColor)
                }

                Divider()

                HStack {
                    Text("Монитор").frame(width: 155, alignment: .leading)
                    Picker("", selection: $m.monitor) {
                        Text("Авто (экран с вырезом)").tag(-1)
                        ForEach(Array(NSScreen.screens.enumerated()), id: \.offset) { idx, scr in
                            Text("\(idx + 1): \(scr.localizedName) (\(Int(scr.frame.width))×\(Int(scr.frame.height)))").tag(idx)
                        }
                    }
                }
                HStack {
                    Text("Показ и закрепление").frame(width: 155, alignment: .leading)
                    Picker("", selection: $m.hotKeyRaw) {
                        ForEach(HotKeyPreset.allCases) { hk in Text(hk.title).tag(hk.rawValue) }
                    }
                }
                HStack {
                    Text("Скрыть и вернуть").frame(width: 155, alignment: .leading)
                    Picker("", selection: $m.hideHotKeyRaw) {
                        ForEach(HideHotKeyPreset.allCases) { hk in Text(hk.title).tag(hk.rawValue) }
                    }
                }
            }

            Card("Stage Mode, лирика и оформление экрана") {
                HStack {
                    Text("Стиль сцены Stage Mode").frame(width: 155, alignment: .leading)
                    Picker("", selection: $m.stageStyleRaw) {
                        ForEach(MusicStageStyle.allCases) { st in
                            Text(st.title).tag(st.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                Toggle("Лирика (.lrc) в плеере и кнопка полноэкранной сцены Stage", isOn: $m.lyricsOn)
                Toggle("Пословная подсветка караоке в Stage Mode", isOn: $m.wordByWordLyricsOn)
                Toggle("Depth-часы позади переднего плана обоев", isOn: $m.depthStageClockOn)
                Toggle("Скруглять нижние углы экрана", isOn: $m.roundBottomCornersOn)

                HStack(spacing: 8) {
                    Button(depth.isProcessing ? "Обрабатываю маску…" : "Выбрать фото для Depth-часов…") {
                        depth.pickAndGenerateStageWallpaper()
                    }
                    .disabled(depth.isProcessing)
                    .background(PointerCursorArea(.pointingHand))

                    if depth.hasDepthPair {
                        Text("Активен: \(depth.activePresetTitle)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Button("Сбросить фото") {
                            depth.clearSavedDepthPair()
                        }
                        .background(PointerCursorArea(.pointingHand))
                    }
                }

                HStack(spacing: 8) {
                    Button("Выбрать видео-обои (.mp4 / .mov)…") {
                        depth.pickMotionVideo()
                    }
                    .background(PointerCursorArea(.pointingHand))

                    if depth.motionVideoURL != nil {
                        Text("Видео-обои активны")
                            .font(.caption)
                            .foregroundColor(.green)
                        Button("Убрать видео") {
                            depth.clearMotionVideo()
                        }
                        .background(PointerCursorArea(.pointingHand))
                    }
                }
            }

            Card("Режимы Lock Desk, WebDrop, крылья и жесты") {
                HStack(spacing: 10) {
                    Toggle("Автозапуск Lock Desk при простое (мин):", isOn: $m.lockDeskAutoOn)
                    Stepper("\(m.lockDeskIdleMinutes) мин", value: $m.lockDeskIdleMinutes, in: 1...60)
                        .frame(width: 110)
                    Button("Открыть Lock Desk") {
                        LockDeskController.shared.present(model: m, screen: NSScreen.main)
                    }
                    .background(PointerCursorArea(.pointingHand))
                }
                Toggle("Запрашивать Touch ID или пароль при выходе из Lock Desk", isOn: $m.lockDeskRequireAuth)

                HStack(spacing: 8) {
                    Text("Анимация прилёта WebDrop").frame(width: 175, alignment: .leading)
                    Picker("", selection: $m.webDropArrivalStyleRaw) {
                        ForEach(WebDropArrivalStyle.allCases) { st in
                            Text(st.title).tag(st.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 220)
                }

                Divider()

                Toggle("Параллельные Live-крылья (музыка + таймер или таймер + агент)", isOn: $m.sideBySideLiveWingsOn)
                Toggle("Открывать компактный пульт (Popover) кликом по иконке меню", isOn: $m.menuBarPopoverOn)
                Toggle("Ползунки громкости и яркости в пространстве «Пульт»", isOn: $m.volumeBrightnessSlidersOn)
                Toggle("Полоска быстрого запуска программ в «Пульте»", isOn: $m.quickLaunchDockOn)
                Toggle("Жест Shake-to-Shelf (встряхивание файла открывает Полку)", isOn: $m.shakeToShelfOn)
                Toggle("Подсветка нижней кромки в покое при активной задаче", isOn: $m.edgeGlowOn)
                Toggle("Котировки BTC, ETH, SOL и USD/RUB во вкладке «Агенты»", isOn: $m.tickersOn)

                HStack {
                    Button("Повторить экран знакомства в чёлке") {
                        m.restartOnboardingInNotch()
                    }
                    .background(PointerCursorArea(.pointingHand))
                    Spacer()
                }
            }
        }
    }

    private func workspaceShortSummary(_ ws: IslandWorkspace) -> String {
        switch ws {
        case .home: return "Музыка, утилиты, заряды и ползунки"
        case .shelf: return "История буфера, файлы и AirDrop / QR"
        case .studio: return "Телесуфлёр с голосом и заметки"
        case .dev: return "ИИ-агенты, порты и тикеры"
        }
    }

    // MARK: Tab 2 - All Bluetooth Devices, Calendar Sync & Flexible Pomodoro

    private var widgetsTab: some View {
        Group {
            Card("Все подключённые Bluetooth-устройства Мака (\(devices.info.connectedDevices.count))") {
                HStack {
                    Toggle("Показывать все активные Bluetooth-соединения и их заряд в строке острова", isOn: $m.devicesOn)
                    Spacer()
                    Button("Обновить BT") { devices.refresh() }
                }
                if m.devicesOn {
                    if devices.info.connectedDevices.isEmpty {
                        Text("Сейчас к Маку не подключено ни одного активного Bluetooth-устройства. Как только вы включите наушники, мышь, клавиатуру, трекпад, геймпад или колонку, они появятся здесь и на острове.")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(devices.info.connectedDevices) { dev in
                            HStack(spacing: 8) {
                                Image(systemName: dev.kind.symbolName)
                                    .foregroundColor(dev.isLowBattery ? .orange : m.settingsAccentColor)
                                    .frame(width: 18)
                                Text(dev.name).font(.system(size: 12.5, weight: .medium))
                                Text(dev.connected ? "подключено" : "рядом")
                                    .font(.caption)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(Capsule().fill(dev.connected ? Color.green.opacity(0.22) : Color.secondary.opacity(0.18)))
                                Spacer()
                                if let b = dev.battery {
                                    Text("\(dev.charging ? "⚡︎ " : "")\(b)%")
                                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                        .foregroundColor(dev.isLowBattery ? .orange : .primary)
                                } else {
                                    Text("без датчика %")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                            .help(dev.detailText)
                        }
                    }

                    Divider()
                    HStack {
                        TextField("Мост Apple Watch % (0..100)", text: $d.watchManual).frame(width: 195)
                        Button("Сохранить заряд Watch") {
                            guard let lv = Int(d.watchManual.trimmingCharacters(in: .whitespaces)), (0...100).contains(lv) else { return }
                            let payload: [String: Any] = ["watch": ["level": lv, "charging": false, "name": devices.info.watchName ?? "Apple Watch"]]
                            if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted]) {
                                try? FileManager.default.createDirectory(at: DevicesService.localWatchFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                                try? data.write(to: DevicesService.localWatchFile, options: .atomic)
                                d.watchManual = ""
                                devices.refresh()
                            }
                        }
                        Text("Для часов в паре с iPhone (или через `mynotch-sub watch 85`).")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
            }

            Card("Синхронизация с Календарём macOS") {
                HStack {
                    Toggle("Показывать встречи и синхронизировать Календарь (iCloud, Google, Exchange)", isOn: $m.calendarOn)
                    Spacer()
                    if m.calendarOn {
                        Button(calendar.authorized ? "Синхронизировать сейчас" : "Подключить Календарь") {
                            calendar.syncNow()
                        }
                    }
                }

                if m.calendarOn {
                    if calendar.authState == .denied {
                        HStack {
                            Text("Доступ к Календарю выключен в настройках macOS.")
                                .font(.footnote).foregroundColor(.orange)
                            Button("Открыть Настройки доступа…") {
                                calendar.openPrivacySettings()
                            }
                        }
                    } else if calendar.authorized {
                        if let synced = calendar.lastSyncedAt {
                            Text("Автосинхронизация активна (последнее обновление в \(synced, style: .time)). События обновляются мгновенно при правках в Календаре.")
                                .font(.caption).foregroundColor(.secondary)
                        }
                        if !calendar.availableCalendars.isEmpty {
                            Text("Календари для показа на острове:").font(.caption).foregroundColor(.secondary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(calendar.availableCalendars) { cal in
                                        let enabled = !calendar.disabledCalendarIDs.contains(cal.id)
                                        Button {
                                            calendar.toggleCalendar(id: cal.id)
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: enabled ? "checkmark.circle.fill" : "circle")
                                                    .foregroundColor(enabled ? m.settingsAccentColor : .secondary)
                                                Text(cal.title).font(.system(size: 11.5))
                                            }
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(Capsule().fill(Color.primary.opacity(enabled ? 0.10 : 0.04)))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        if calendar.upcomingMeetings.isEmpty {
                            Text("В ближайшие 7 дней запланированных встреч нет.")
                                .font(.footnote).foregroundColor(.secondary)
                        } else {
                            ForEach(Array(calendar.upcomingMeetings.prefix(4))) { ev in
                                HStack {
                                    Image(systemName: "calendar").foregroundColor(m.settingsAccentColor)
                                    Text(ev.badgeText()).font(.system(size: 12, weight: .medium))
                                    Spacer()
                                    if !ev.calendarTitle.isEmpty {
                                        Text(ev.calendarTitle).font(.caption).foregroundColor(.secondary)
                                    }
                                }
                            }
                        }
                    } else {
                        Text("Нажмите «Подключить Календарь», чтобы разрешить чтение расписания.")
                            .font(.footnote).foregroundColor(.secondary)
                    }
                }
            }

            Card("Гибкий таймер Помодоро (любое время от 1 до 240 минут)") {
                Toggle("Показывать таймер Помодоро на острове", isOn: $m.showPomodoro)
                HStack {
                    Text("Тактильный отклик трекпада при завершении:")
                    Picker("", selection: $m.hapticStrengthRaw) {
                        ForEach(HapticStrength.allCases) { hs in
                            Text(hs.title).tag(hs.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 210)
                    if pomo.alertRinging {
                        Button("Остановить сигнал") { pomo.dismissAlert() }
                    }
                }
                HStack(spacing: 6) {
                    Text("Быстрый старт:").font(.footnote).foregroundColor(.secondary)
                    ForEach(PomodoroService.presets, id: \.self) { mins in
                        Button("\(mins) м") {
                            pomo.applyCustomMinutes(mins, startImmediately: false)
                            d.customWorkText = "\(mins)"
                        }
                    }
                }
                HStack(spacing: 10) {
                    Text("Своё время фокуса (мин):")
                    TextField("\(pomo.workMinutes)", text: $d.customWorkText)
                        .frame(width: 60)
                    Stepper("", value: $pomo.workMinutes, in: 1...240, step: 1).labelsHidden()
                    Text("Перерыв (мин):")
                    TextField("\(pomo.breakMinutes)", text: $d.customBreakText)
                        .frame(width: 50)
                    Stepper("", value: $pomo.breakMinutes, in: 1...90, step: 1).labelsHidden()
                    Button("Применить") {
                        if let w = Int(d.customWorkText.trimmingCharacters(in: .whitespaces)), w >= 1 {
                            pomo.applyCustomMinutes(w, startImmediately: false)
                        }
                        if let b = Int(d.customBreakText.trimmingCharacters(in: .whitespaces)), b >= 1 {
                            pomo.breakMinutes = min(90, max(1, b))
                        }
                    }
                }
                HStack(spacing: 8) {
                    Button(pomo.running ? "Пауза (\(pomo.formatted))" : "Старт (\(pomo.formatted))") {
                        if let w = Int(d.customWorkText.trimmingCharacters(in: .whitespaces)), w >= 1, !pomo.running, w != pomo.workMinutes {
                            pomo.applyCustomMinutes(w, startImmediately: true)
                        } else {
                            pomo.toggle()
                        }
                    }
                    Button("-1 мин") { pomo.adjustRemaining(deltaSeconds: -60) }
                    Button("+1 мин") { pomo.adjustRemaining(deltaSeconds: 60) }
                    Button("+5 мин") { pomo.adjustRemaining(deltaSeconds: 300) }
                    Button("Сброс") { pomo.reset() }
                    Spacer()
                    Text("Сейчас: \(pomo.workMinutes) мин фокус / \(pomo.breakMinutes) мин отдых")
                        .font(.caption).foregroundColor(.secondary)
                }
            }

            Card("Лаунчер, управление окнами и системные утилиты") {
                HStack(spacing: 18) {
                    Toggle("Лаунчер программ, калькулятор и валюты", isOn: $m.launcherOn)
                    Toggle("Глобальный хоткей ⌥Space", isOn: $m.launcherHotKeyOn)
                }
                HStack(spacing: 18) {
                    Toggle("Менеджер окон (замена Rectangle)", isOn: $m.windowManagerOn)
                    Toggle("Хоткеи окон Rectangle (⌃⌥ стрелки / ↩ / C / ⇥ / ⌫)", isOn: $m.windowHotKeysOn)
                }
                HStack(spacing: 18) {
                    Toggle("Хоткей буфера и сниппетов ⌥⌘V", isOn: $m.clipboardHotKeyOn)
                    Toggle("Системные команды и Кофеин", isOn: $m.systemCommandsOn)
                    Toggle("Диспетчер процессов", isOn: $m.processManagerOn)
                }
                Divider()
                HStack(spacing: 10) {
                    Circle()
                        .fill(winMgr.isAccessibilityTrusted ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    Text(winMgr.isAccessibilityTrusted
                        ? "Универсальный доступ активен: управление окнами и перенос на 4K-экран готовы"
                        : "Для управления окнами вместо Rectangle выдайте MyNotch право «Универсальный доступ»")
                        .font(.caption)
                        .foregroundColor(winMgr.isAccessibilityTrusted ? .secondary : .orange)
                    Spacer()
                    Button(winMgr.isAccessibilityTrusted ? "Проверить доступ" : "Выдать доступ…") {
                        if !winMgr.refreshTrustStatus() {
                            winMgr.requestAccessibilityPermission()
                        }
                    }
                }
            }

            Card("Инструменты продуктивности, системные HUD и ИИ-агенты") {
                HStack(spacing: 18) {
                    Toggle("Полка файлов (AirDrop и сжатие JPG)", isOn: $m.fileTrayOn)
                    Toggle("Буфер обмена и быстрая заметка", isOn: $m.clipboardOn)
                }
                HStack(spacing: 18) {
                    Toggle("Зеркало камеры в 1 клик", isOn: $m.mirrorOn)
                    Toggle("HUD-ушки громкости и яркости", isOn: $m.hudOn)
                }
                HStack(spacing: 18) {
                    Toggle("Пуш при заряде Bluetooth <= 15%", isOn: $m.lowBatteryAlertsOn)
                    Toggle("Статус фоновых ИИ-агентов", isOn: $m.agentStatusOn)
                }
                HStack(spacing: 18) {
                    Toggle("Порты localhost dev-серверов", isOn: $m.localServersOn)
                    Toggle("Батарея Mac", isOn: $m.showBattery)
                    Toggle("Часы", isOn: $m.showClock)
                    Toggle("Загрузки ~/Downloads", isOn: $m.showDownloads)
                }
            }
        }
    }

    // MARK: Tab 5 - AI Quotas & Neural Subscriptions

    private var subscriptionsTab: some View {
        Group {
            Card("Локальные ИИ-сессии и облачные API-квоты") {
                HStack {
                    Toggle("Показывать квоты и токены на острове", isOn: $m.showQuotas)
                    Spacer()
                    if !quotas.accounts.isEmpty {
                        Button("Обновить все") { quotas.refreshAll() }
                            .background(PointerCursorArea(.pointingHand))
                    }
                }

                // 1-клик подключение локальных логов без API-ключей
                HStack(spacing: 8) {
                    Text("Без ключа по логам:").font(.caption).foregroundColor(.secondary)
                    Button("+ Antigravity") {
                        quotas.connect(provider: .antigravityLocal, customTitle: "", apiKey: "", limit: 0)
                    }
                    .background(PointerCursorArea(.pointingHand))

                    Button("+ Claude Code") {
                        quotas.connect(provider: .claudeCodeLocal, customTitle: "", apiKey: "", limit: 0)
                    }
                    .background(PointerCursorArea(.pointingHand))

                    Button("+ Codex CLI") {
                        quotas.connect(provider: .codexLocal, customTitle: "", apiKey: "", limit: 0)
                    }
                    .background(PointerCursorArea(.pointingHand))
                }

                Divider()

                // Подключение облачного API или ручной квоты
                HStack(spacing: 8) {
                    Picker("Провайдер", selection: $d.quotaProvider) {
                        ForEach(QuotaProviderKind.allCases) { p in
                            Text(p.title).tag(p)
                        }
                    }
                    TextField("Название (необяз.)", text: $d.quotaTitle)
                        .frame(width: 140)
                }

                HStack(spacing: 8) {
                    if d.quotaProvider.requiresAPIKey {
                        SecureField(d.quotaProvider.keyPlaceholder, text: $d.quotaKey)
                    } else if d.quotaProvider == .agentManual {
                        TextField("Потрачено сейчас", text: $d.quotaInitialUsed)
                            .frame(width: 125)
                    }
                    if d.quotaProvider.requiresAPIKey || d.quotaProvider == .agentManual {
                        TextField("Лимит (\(d.quotaProvider.defaultUnit), 0 = без лимита)", text: $d.quotaLimit)
                            .frame(width: 175)
                    }
                    Button("Подключить") {
                        let lim = Double(d.quotaLimit.replacingOccurrences(of: ",", with: ".")) ?? 0
                        let initUsed = Double(d.quotaInitialUsed.replacingOccurrences(of: ",", with: ".")) ?? 0
                        quotas.connect(
                            provider: d.quotaProvider,
                            customTitle: d.quotaTitle,
                            apiKey: d.quotaKey,
                            limit: lim,
                            initialUsed: initUsed
                        )
                        if !d.quotaProvider.requiresAPIKey || !d.quotaKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            d.quotaKey = ""
                            d.quotaTitle = ""
                            d.quotaLimit = ""
                            d.quotaInitialUsed = ""
                        }
                    }
                    .background(PointerCursorArea(.pointingHand))
                }

                Text(d.quotaProvider.setupHint)
                    .font(.caption)
                    .foregroundColor(.secondary)

                if !quotas.statusMessage.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: quotas.statusMessage.contains("Не найден") || quotas.statusMessage.contains("Ошибка") || quotas.statusMessage.contains("Введите") || quotas.statusMessage.contains("отклонён") || quotas.statusMessage.contains("Не удалось")
                              ? "exclamationmark.triangle.fill"
                              : "info.circle.fill")
                            .font(.system(size: 11))
                        Text(quotas.statusMessage)
                            .font(.caption)
                    }
                    .foregroundColor(
                        quotas.statusMessage.contains("Не найден") || quotas.statusMessage.contains("Ошибка") || quotas.statusMessage.contains("Введите") || quotas.statusMessage.contains("отклонён") || quotas.statusMessage.contains("Не удалось")
                        ? .orange
                        : m.settingsAccentColor
                    )
                }

                if quotas.accounts.isEmpty {
                    Text("Аккаунты квот не подключены. Выберите локальный агент выше или вставьте ключ OpenRouter / OpenAI / Anthropic / DeepSeek.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .padding(.top, 2)
                } else {
                    Divider()
                    ForEach(quotas.accounts) { q in
                        let isSyncing = quotas.syncingIDs.contains(q.id)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Text(q.title).font(.system(size: 12.5, weight: .semibold))
                                Text(q.provider.shortTitle)
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                                if q.source != "вручную" {
                                    Text(q.source)
                                        .font(.caption2)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(Capsule().fill(Color.green.opacity(0.22)))
                                }
                                Spacer()
                                if q.isNearLimit {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.system(size: 11))
                                        .foregroundColor(.orange)
                                        .help("Приближение к лимиту или низкий остаток баланса")
                                }
                                Text(q.chipText)
                                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                                    .foregroundColor(q.isNearLimit ? .orange : .primary)

                                if q.provider == .agentManual {
                                    Button("-1") { quotas.adjustManualQuota(id: q.id, delta: -1) }
                                        .buttonStyle(.bordered).controlSize(.mini)
                                        .background(PointerCursorArea(.pointingHand))
                                    Button("+1") { quotas.adjustManualQuota(id: q.id, delta: 1) }
                                        .buttonStyle(.bordered).controlSize(.mini)
                                        .background(PointerCursorArea(.pointingHand))
                                } else if isSyncing {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Button {
                                        quotas.refreshAccount(id: q.id)
                                    } label: {
                                        Image(systemName: "arrow.clockwise")
                                    }
                                    .buttonStyle(.plain)
                                    .background(PointerCursorArea(.pointingHand))
                                    .help("Обновить данные по API или локальным логам")
                                }

                                Button {
                                    quotas.remove(id: q.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.plain)
                                .background(PointerCursorArea(.pointingHand))
                                .help("Удалить квоту и ключ из Связки ключей")
                            }
                            if let ratio = q.usageRatio {
                                ProgressView(value: ratio)
                                    .tint(q.isNearLimit ? .orange : m.settingsAccentColor)
                            }
                            Text("\(q.status) · источник: \(q.keyHint)")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 3)
                    }
                }
            }

            Card("Месячный бюджет и уведомления о списаниях") {
                HStack {
                    Text("Лимит в месяц:")
                    TextField("0 = выкл", value: $m.budget, formatter: NumberFormatter()).frame(width: 90)
                    Picker("", selection: $m.budgetCurrency) {
                        Text("₽ RUB").tag("RUB")
                        Text("$ USD").tag("USD")
                        Text("€ EUR").tag("EUR")
                        Text("£ GBP").tag("GBP")
                    }.frame(width: 100)
                }
                Toggle("Пересчитывать подписки в других валютах по курсу", isOn: $m.convertCurrencies)
                if m.budget > 0 {
                    let ratio = min(1.0, m.spent / max(1, m.budget))
                    ProgressView(value: ratio)
                        .tint(m.overBudget ? .red : m.settingsAccentColor)
                    HStack(spacing: 5) {
                        if m.overBudget {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 11))
                                .foregroundColor(.orange)
                        }
                        Text("Расход: \(Int(m.spent.rounded())) из \(Int(m.budget.rounded())) \(m.budgetSymbol)/мес" + (m.overBudget ? " (превышен на \(Int((m.spent - m.budget).rounded())) \(m.budgetSymbol))" : ""))
                            .font(.footnote)
                            .foregroundColor(m.overBudget ? .orange : .secondary)
                    }
                }
                Divider()
                Toggle("Уведомлять за 1 день до списания подписки", isOn: $m.notifyEnabled)
                Toggle("Тихий режим (не беспокоить ночью, доставлять утром)", isOn: $m.quietEnabled)
                if m.quietEnabled {
                    HStack {
                        Text("Тихие часы с")
                        Picker("", selection: $m.quietFrom) {
                            ForEach(0..<24, id: \.self) { h in Text(String(format: "%02d:00", h)).tag(h) }
                        }.frame(width: 85)
                        Text("до")
                        Picker("", selection: $m.quietTo) {
                            ForEach(0..<24, id: \.self) { h in Text(String(format: "%02d:00", h)).tag(h) }
                        }.frame(width: 85)
                    }
                }
            }

            Card("Регулярные подписки (\(m.subs.count), от агентов: \(agentSubs))") {
                HStack(spacing: 6) {
                    Text("Быстро добавить:").font(.caption).foregroundColor(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(AISubscriptionPreset.allPresets) { preset in
                                let alreadyAdded = m.subs.contains { $0.name.caseInsensitiveCompare(preset.name) == .orderedSame }
                                Button(alreadyAdded ? "\(preset.name) (добавлена)" : "+ \(preset.name) $\(Int(preset.price))") {
                                    guard !alreadyAdded else { return }
                                    let nextDate = Calendar.current.date(byAdding: .month, value: 1, to: Date()) ?? Date()
                                    m.subs.append(Sub(
                                        name: preset.name,
                                        price: preset.price,
                                        currency: preset.currency,
                                        next: nextDate,
                                        cycle: preset.cycle,
                                        note: preset.note
                                    ))
                                    d.subValidationError = ""
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(alreadyAdded)
                                .background(PointerCursorArea(alreadyAdded ? .arrow : .pointingHand))
                            }
                        }
                    }
                }

                if m.subs.isEmpty {
                    Text("Подписок пока нет. Выберите сервис выше или заполните форму ниже.")
                        .font(.footnote).foregroundColor(.secondary)
                } else {
                    Divider()
                    ForEach(m.subs.sorted { $0.nextCharge() < $1.nextCharge() }) { sub in
                        HStack {
                            Text(sub.name).frame(width: 130, alignment: .leading).help(sub.note)
                            Text("\(sub.price, specifier: "%.0f") \(sub.symbol)")
                                .font(.system(size: 12, design: .monospaced))
                            Text(sub.cycle == "week" ? "нед" : sub.cycle == "year" ? "год" : "мес")
                                .foregroundColor(.secondary)
                            Text(sub.source)
                                .font(.caption)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(sub.source == "вручную" ? Color.gray.opacity(0.22) : Color.green.opacity(0.26)))
                            Spacer()
                            Text(sub.nextCharge(), style: .date).foregroundColor(.secondary)
                            Button {
                                m.subs.removeAll { $0.id == sub.id }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.plain)
                            .background(PointerCursorArea(.pointingHand))
                            .help("Удалить подписку \(sub.name)")
                        }
                    }
                }

                Divider()
                HStack {
                    TextField("Сервис (например, Claude Pro)", text: $d.name).frame(width: 170)
                    TextField("Цена", text: $d.price).frame(width: 65)
                    Picker("", selection: $d.currency) {
                        Text("₽").tag("RUB"); Text("$").tag("USD"); Text("€").tag("EUR"); Text("£").tag("GBP")
                    }.frame(width: 65)
                    Picker("", selection: $d.cycle) {
                        Text("мес").tag("month"); Text("год").tag("year"); Text("нед").tag("week")
                    }.frame(width: 75)
                }
                HStack {
                    DatePicker("Следующее списание", selection: $d.date, displayedComponents: .date)
                    Button("Добавить подписку") {
                        let cleanName = d.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        let normalizedPrice = d.price.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
                        guard !cleanName.isEmpty, let p = Double(normalizedPrice), p > 0 else {
                            d.subValidationError = "Укажите название сервиса и положительную цену."
                            return
                        }
                        d.subValidationError = ""
                        m.subs.append(Sub(name: cleanName, price: p, currency: d.currency, next: d.date, cycle: d.cycle, note: d.note))
                        d.name = ""; d.price = ""; d.note = ""
                    }
                    .background(PointerCursorArea(.pointingHand))
                }

                if !d.subValidationError.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                        Text(d.subValidationError)
                            .font(.caption)
                    }
                    .foregroundColor(.orange)
                }
            }
        }
    }

    // MARK: Tab 4 - System & Agents

    private func authorQuickLinkButton(title: String, icon: String, url: URL) -> some View {
        Button {
            NSWorkspace.shared.open(url)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .medium))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(Color.primary.opacity(0.12), lineWidth: 0.75)
                    )
            )
            .background(PointerCursorArea(.pointingHand))
        }
        .buttonStyle(.plain)
    }

    private var authorAndSupportCard: some View {
        Card("Автор, сайты, Telegram и поддержка проекта (Донаты и Крипта)") {
            Text("MyNotch выходит бесплатно с открытым кодом (MIT) и без платных подписок. Здесь собраны прямые ссылки автора и способы поддержать дальнейшую разработку.")
                .font(.system(size: 11.5))
                .foregroundColor(.secondary)

            HStack(spacing: 8) {
                Button {
                    NSWorkspace.shared.open(AuthorLinks.telegramFunnel)
                } label: {
                    Label("Telegram (@aidevsecopsbot)", systemImage: "paperplane.fill")
                }
                Button {
                    NSWorkspace.shared.open(AuthorLinks.mynotchSite)
                } label: {
                    Label("Сайт MyNotch", systemImage: "globe")
                }
                Button {
                    NSWorkspace.shared.open(AuthorLinks.blogSite)
                } label: {
                    Label("Блог labsnotes.xyz", systemImage: "book.closed.fill")
                }
                Button {
                    NSWorkspace.shared.open(AuthorLinks.workshopSite)
                } label: {
                    Label("Мастерская SYNAPSE", systemImage: "graduationcap.fill")
                }
            }

            HStack(spacing: 8) {
                Button {
                    NSWorkspace.shared.open(AuthorLinks.xProfile)
                } label: {
                    Label("X (@ViceBuilder)", systemImage: "arrow.up.right.square")
                }
                Button {
                    NSWorkspace.shared.open(AuthorLinks.youtubeChannel)
                } label: {
                    Label("YouTube: SYNAPSE", systemImage: "play.rectangle.fill")
                }
                Button {
                    NSWorkspace.shared.open(AuthorLinks.githubProfile)
                } label: {
                    Label("GitHub (@LookForExcuses)", systemImage: "chevron.left.forwardslash.chevron.right")
                }
            }

            Divider()

            HStack(spacing: 8) {
                Button {
                    NSWorkspace.shared.open(donations.botDonateURL)
                } label: {
                    Label("Поддержать в Telegram (Stars и Крипта)", systemImage: "star.fill")
                }
                .buttonStyle(.borderedProminent)

                Button {
                    NSWorkspace.shared.open(AuthorLinks.supportPage)
                } label: {
                    Label("Страница донатов на сайте", systemImage: "heart.fill")
                }

                Button(donations.loadState == .loading ? "Обновляю…" : "Обновить реквизиты") {
                    donations.refreshIfNeeded(force: true)
                }
                .disabled(donations.loadState == .loading)

                Spacer()
                if donations.donationsCount > 0 {
                    Text("Поддержали: \(donations.donationsCount)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundColor(.secondary)
                }
            }

            if !donations.links.isEmpty {
                HStack(spacing: 8) {
                    ForEach(donations.links) { item in
                        if let u = URL(string: item.url) {
                            Button(item.title) {
                                NSWorkspace.shared.open(u)
                            }
                        }
                    }
                }
            }

            switch donations.loadState {
            case .loading where donations.wallets.isEmpty:
                Text("Загружаю актуальные крипто-реквизиты (TON, USDT TRC-20, ETH/Base, SOL, BTC)…")
                    .font(.footnote)
                    .foregroundColor(.secondary)

            case .error(let msg) where donations.wallets.isEmpty:
                VStack(alignment: .leading, spacing: 6) {
                    Text(msg)
                        .font(.footnote)
                        .foregroundColor(.orange)
                    HStack(spacing: 8) {
                        Button("Повторить загрузку") {
                            donations.refreshIfNeeded(force: true)
                        }
                        Button("Открыть донат-бота в Telegram") {
                            NSWorkspace.shared.open(donations.botDonateURL)
                        }
                    }
                }

            default:
                if !donations.wallets.isEmpty, let active = donations.activeWallet {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            ForEach(donations.wallets) { w in
                                let isSel = w.network == active.network
                                Button {
                                    donations.selectNetwork(w.network)
                                } label: {
                                    Text(w.shortTitle)
                                        .font(.system(size: 11, weight: isSel ? .semibold : .regular))
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 4)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(isSel ? m.settingsAccentColor.opacity(0.16) : Color.primary.opacity(0.05))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                        .stroke(isSel ? m.settingsAccentColor : Color.primary.opacity(0.13), lineWidth: isSel ? 1.3 : 0.75)
                                                )
                                        )
                                        .background(PointerCursorArea(.pointingHand))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        HStack(alignment: .top, spacing: 12) {
                            if let qr = DonationService.generateQRCodeImage(for: active.qrPayload, size: 96) {
                                Image(nsImage: qr)
                                    .interpolation(.none)
                                    .resizable()
                                    .frame(width: 96, height: 96)
                                    .padding(6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(Color.white)
                                    )
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(active.label) · \(active.symbol)")
                                    .font(.system(size: 12, weight: .semibold))
                                Text(verbatim: active.address)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .textSelection(.enabled)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(Color.primary.opacity(0.06))
                                    )
                                HStack(spacing: 8) {
                                    let copied = donations.copiedFeedbackNetwork == active.network
                                    Button(copied ? "✓ Адрес скопирован" : "Скопировать адрес") {
                                        donations.copyAddress(active)
                                    }
                                    if let dl = active.deepLink, let dlURL = URL(string: dl) {
                                        Button("Открыть в кошельке") {
                                            NSWorkspace.shared.open(dlURL)
                                        }
                                    }
                                    if let exp = active.explorerUrl, let expURL = URL(string: exp) {
                                        Button("Эксплорер") {
                                            NSWorkspace.shared.open(expURL)
                                        }
                                    }
                                }
                                Text("Бот-трекер проверяет поступления каждые 2 минуты и автоматически уведомляет автора.")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                } else {
                    HStack(alignment: .center, spacing: 12) {
                        if let qr = DonationService.generateQRCodeImage(for: donations.botDonateURL.absoluteString, size: 84) {
                            Image(nsImage: qr)
                                .interpolation(.none)
                                .resizable()
                                .frame(width: 84, height: 84)
                                .padding(5)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.white)
                                )
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Крипта (TON, USDT TRC-20, ETH / Base, SOL, BTC) и Telegram Stars")
                                .font(.system(size: 12, weight: .semibold))
                            Text("Нажмите «Поддержать в Telegram» или наведите камеру телефона на QR: в @aidevsecopsbot доступна оплата Telegram Stars в 1 тап и актуальные крипто-реквизиты с авто-трекингом.")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
        }
        .onAppear {
            donations.refreshIfNeeded(force: false)
        }
    }

    private var systemTab: some View {
        Group {
            Card("Автозапуск и строка меню") {
                Toggle("Запускать MyNotch автоматически при входе в систему", isOn: Binding(
                    get: { loginService.enabled },
                    set: { on in
                        _ = loginService.setEnabled(on)
                        m.objectWillChange.send()
                    }
                ))
                Toggle("Показывать иконку MyNotch в строке меню macOS", isOn: $m.showMenuBarIcon)
            }

            Card("Резервная копия и обновления") {
                HStack {
                    Button("Экспорт настроек в JSON…") { exportBackup() }
                    Button("Импорт настроек из JSON…") { importBackup() }
                    if !d.backupMessage.isEmpty {
                        Text(d.backupMessage).font(.caption).foregroundColor(.secondary)
                    }
                }
                Divider()
                Toggle("Проверять выход новых релизов автоматически при запуске и пробуждении Mac", isOn: $m.updatesOn)
                Toggle("Анонимная статистика установок (только версия и модель чипа)", isOn: $m.telemetryOn)
                HStack(spacing: 8) {
                    Button(updater.checking ? "Проверяю…" : "Проверить и обновить автоматически") {
                        updater.checkAndAutoInstallIfNewer()
                    }
                    .disabled(updater.installing || updater.checking)

                    if updater.updateAvailable {
                        Button("Установить \(updater.latestVersion ?? "") сейчас") {
                            updater.installUpdate()
                        }
                        .disabled(updater.installing)
                    }

                    Button("Пересобрать и переустановить сборку") {
                        updater.installUpdate(force: true)
                    }
                    .disabled(updater.installing || updater.checking)
                    .help("Принудительно скачать актуальный релиз без кеша, снять карантин, переподписать бандл локально и заменить /Applications/MyNotch.app с сохранением всех настроек")
                }
                if !updater.statusText.isEmpty {
                    Text(updater.statusText).font(.footnote).foregroundColor(updater.updateAvailable ? .green : .secondary)
                }
            }

            Card("Журнал действий ИИ-агентов (подписки и API-квоты)") {
                if m.log.isEmpty {
                    Text("Записей от агентов пока нет. Команды CLI: `tools/mynotch-sub add ...` и `tools/mynotch-sub quota connect ...`").font(.footnote).foregroundColor(.secondary)
                }
                ForEach(Array(m.log.prefix(12).enumerated()), id: \.offset) { _, line in
                    Text(line).font(.system(size: 11, design: .monospaced)).foregroundColor(.secondary)
                }
                HStack {
                    Button("Открыть папку ~/.mynotch в Finder") { NSWorkspace.shared.activateFileViewerSelecting([m.subsURL]) }
                    Button("Открыть AGENTS.md на GitHub") {
                        NSWorkspace.shared.open(URL(string: "https://github.com/LookForExcuses/mynotch/blob/main/AGENTS.md")!)
                    }
                }
            }

            authorAndSupportCard
        }
    }

    private func exportBackup() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "mynotch-backup.json"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let data = try m.exportJSONData()
                try data.write(to: url, options: .atomic)
                d.backupMessage = "Сохранено в \(url.lastPathComponent)"
            } catch {
                d.backupMessage = "Ошибка экспорта: \(error.localizedDescription)"
            }
        }
    }

    private func importBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let data = try Data(contentsOf: url)
                guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    d.backupMessage = "Неверный формат JSON"
                    return
                }
                m.apply(obj)
                d.backupMessage = "Настройки импортированы"
            } catch {
                d.backupMessage = "Ошибка импорта: \(error.localizedDescription)"
            }
        }
    }
}

private struct PomodoroRingBadge: View {
    let progress: Double
    let tint: Color
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.20), lineWidth: 2.0)
            Circle()
                .trim(from: 0, to: CGFloat(max(0.04, min(1.0, progress))))
                .stroke(tint, style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}

private struct NotchOnboardingBanner: View {
    @ObservedObject var m: Model
    let scale: CGFloat

    var body: some View {
        let step = max(0, min(2, m.onboardingStep))
        VStack(alignment: .leading, spacing: 6 * scale) {
            HStack(spacing: 6 * scale) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11 * scale, weight: .bold))
                    .foregroundColor(m.accentColor)
                Text(stepTitle(step))
                    .font(.system(size: 10.5 * scale, weight: .bold))
                    .foregroundColor(IslandPalette.inkPrimary)
                Spacer()
                Text("\(step + 1)/3")
                    .font(.system(size: 9.5 * scale, weight: .bold, design: .monospaced))
                    .foregroundColor(IslandPalette.inkMuted)
            }

            if step == 0 {
                HStack(spacing: 6 * scale) {
                    Button(m.theme == .liquidGlass ? "✓ Жидкое стекло" : "Жидкое стекло") {
                        m.themeRaw = IslandTheme.liquidGlass.rawValue
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button(m.roundBottomCornersOn ? "✓ Углы экрана" : "Скруглить углы") {
                        m.roundBottomCornersOn.toggle()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Spacer()
                }
            } else if step == 1 {
                HStack(spacing: 6 * scale) {
                    Button(m.wordByWordLyricsOn ? "✓ Пословная лирика" : "Пословная лирика") {
                        m.wordByWordLyricsOn.toggle()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button(m.hapticStrength == .off ? "Вкл. Haptic" : "✓ Haptic: \(m.hapticStrength.title)") {
                        m.hapticStrengthRaw = (m.hapticStrength == .hard) ? HapticStrength.light.rawValue : HapticStrength.hard.rawValue
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Spacer()
                }
            } else {
                Text("Готово! Базовые функции работают без разрешения «Универсальный доступ» (оно нужно только для хоткеев окон).")
                    .font(.system(size: 9.5 * scale))
                    .foregroundColor(IslandPalette.inkSecondary)
                    .lineLimit(2)
            }

            HStack {
                Button("Пропустить") {
                    m.onboardingCompleted = true
                }
                .buttonStyle(.plain)
                .font(.system(size: 9.5 * scale))
                .foregroundColor(IslandPalette.inkMuted)
                Spacer()
                if step > 0 {
                    Button("Назад") { m.onboardingStep = step - 1 }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.8 * scale, weight: .semibold))
                        .foregroundColor(IslandPalette.inkSecondary)
                }
                Button(step < 2 ? "Дальше →" : "Начать") {
                    if step < 2 {
                        m.onboardingStep = step + 1
                    } else {
                        m.onboardingCompleted = true
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 9.8 * scale, weight: .bold))
                .foregroundColor(.black)
                .padding(.horizontal, 10 * scale)
                .padding(.vertical, 3.5 * scale)
                .background(Capsule().fill(m.accentColor))
            }
        }
        .padding(.horizontal, 11 * scale)
        .padding(.vertical, 7 * scale)
        .background(
            RoundedRectangle(cornerRadius: 10 * scale, style: .continuous)
                .fill(m.theme.dockFillColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 10 * scale, style: .continuous)
                        .stroke(m.accentColor.opacity(0.45), lineWidth: 0.9)
                )
        )
    }

    private func stepTitle(_ step: Int) -> String {
        switch step {
        case 0: return "Знакомство в чёлке: вид и скругление углов"
        case 1: return "Stage Mode, пословная лирика и тактильный отклик"
        default: return "Всё настроено: остров готов к работе"
        }
    }
}

private struct AudioMixerDrawerView: View {
    @ObservedObject var m: Model
    @ObservedObject var audio = PerAppAudioService.shared
    let scale: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 6 * scale) {
            HStack(spacing: 6 * scale) {
                Image(systemName: "speaker.wave.3.fill")
                    .font(.system(size: 11 * scale, weight: .bold))
                    .foregroundColor(m.accentColor)
                Text("Устройства вывода и микшер приложений")
                    .font(.system(size: 10.2 * scale, weight: .bold))
                    .foregroundColor(IslandPalette.inkPrimary)
                Spacer()
                ForEach(AudioEQPreset.allCases) { eq in
                    let active = audio.eqPreset == eq
                    Button(eq.title) {
                        audio.eqPresetRaw = eq.rawValue
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 8.6 * scale, weight: active ? .bold : .medium))
                    .foregroundColor(active ? .black : IslandPalette.inkSecondary)
                    .padding(.horizontal, 6 * scale)
                    .padding(.vertical, 2.2 * scale)
                    .background(Capsule().fill(active ? m.accentColor : Color.white.opacity(0.10)))
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5 * scale) {
                    ForEach(audio.outputDevices) { dev in
                        Button {
                            _ = audio.selectOutputDevice(dev)
                        } label: {
                            HStack(spacing: 4 * scale) {
                                Image(systemName: dev.symbolName)
                                    .font(.system(size: 9.5 * scale))
                                Text(dev.name)
                                    .lineLimit(1)
                            }
                            .font(.system(size: 9.2 * scale, weight: dev.isDefault ? .bold : .medium))
                            .foregroundColor(dev.isDefault ? .black : IslandPalette.inkPrimary)
                            .padding(.horizontal, 8 * scale)
                            .padding(.vertical, 4 * scale)
                            .background(Capsule().fill(dev.isDefault ? m.accentColor : Color.white.opacity(0.11)))
                        }
                        .buttonStyle(.plain)
                        .background(PointerCursorArea(.pointingHand))
                    }
                }
            }

            if audio.appChannels.isEmpty {
                Text("Откройте Spotify, Apple Music, VOX или браузер для управления каналами")
                    .font(.system(size: 9.2 * scale))
                    .foregroundColor(IslandPalette.inkMuted)
            } else {
                ScrollView {
                    VStack(spacing: 4 * scale) {
                        ForEach(audio.appChannels) { ch in
                            HStack(spacing: 7 * scale) {
                                Button {
                                    audio.focusApp(ch.bundleID)
                                } label: {
                                    Text(ch.name)
                                        .font(.system(size: 9.6 * scale, weight: .semibold))
                                        .foregroundColor(IslandPalette.inkPrimary)
                                        .frame(width: 86 * scale, alignment: .leading)
                                        .lineLimit(1)
                                }
                                .buttonStyle(.plain)

                                if ch.supportsDirectVolume {
                                    Slider(
                                        value: Binding(
                                            get: { ch.volume },
                                            set: { audio.setAppVolume(ch.bundleID, volume: $0) }
                                        ),
                                        in: 0...100
                                    )
                                    Text(verbatim: "\(Int(ch.volume.rounded()))%")
                                        .font(.system(size: 9.0 * scale, weight: .bold, design: .monospaced))
                                        .foregroundColor(m.accentColor)
                                        .frame(width: 34 * scale, alignment: .trailing)
                                } else {
                                    Spacer()
                                    Text("Активно")
                                        .font(.system(size: 8.8 * scale))
                                        .foregroundColor(IslandPalette.inkMuted)
                                }
                            }
                        }
                    }
                }
                .frame(height: 68 * scale)
            }
        }
        .padding(.horizontal, 12 * scale)
        .padding(.vertical, 8 * scale)
        .background(
            RoundedRectangle(cornerRadius: 11 * scale, style: .continuous)
                .fill(Color.white.opacity(0.07))
                .overlay(RoundedRectangle(cornerRadius: 11 * scale, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 0.7))
        )
        .padding(.horizontal, 18 * scale)
    }
}

private struct WebDropQRDrawerView: View {
    @ObservedObject var m: Model
    @ObservedObject var drop = WebDropService.shared
    let scale: CGFloat

    var body: some View {
        HStack(spacing: 12 * scale) {
            if let qr = drop.qrImage {
                Image(nsImage: qr)
                    .resizable()
                    .interpolation(.none)
                    .frame(width: 88 * scale, height: 88 * scale)
                    .padding(6 * scale)
                    .background(RoundedRectangle(cornerRadius: 10 * scale).fill(Color.white))
            } else {
                RoundedRectangle(cornerRadius: 10 * scale)
                    .fill(Color.white.opacity(0.10))
                    .frame(width: 100 * scale, height: 100 * scale)
                    .overlay(
                        Image(systemName: "qrcode")
                            .font(.system(size: 32 * scale))
                            .foregroundColor(IslandPalette.inkMuted)
                    )
            }

            VStack(alignment: .leading, spacing: 5 * scale) {
                HStack(spacing: 6 * scale) {
                    Text("WebDrop с iPhone (без AirDrop)")
                        .font(.system(size: 10.8 * scale, weight: .bold))
                        .foregroundColor(IslandPalette.inkPrimary)
                    if drop.isRunning {
                        Text("ON")
                            .font(.system(size: 8.5 * scale, weight: .bold, design: .monospaced))
                            .foregroundColor(.black)
                            .padding(.horizontal, 5 * scale)
                            .padding(.vertical, 1.5 * scale)
                            .background(Capsule().fill(IslandPalette.appleGreen))
                    }
                }

                Text(drop.isRunning
                     ? "Отсканируйте QR-код камерой iPhone в той же сети Wi-Fi и отправьте фото или текст прямо на Полку MyNotch."
                     : "Запустите локальный Wi-Fi приёмник: iPhone подключится через Safari без установки приложений.")
                    .font(.system(size: 9.2 * scale))
                    .foregroundColor(IslandPalette.inkSecondary)
                    .lineLimit(3)

                if !drop.shareURLString.isEmpty {
                    Text(verbatim: drop.shareURLString)
                        .font(.system(size: 8.6 * scale, design: .monospaced))
                        .foregroundColor(m.accentColor)
                        .lineLimit(1)
                }

                HStack(spacing: 6 * scale) {
                    Button(drop.isRunning ? "Остановить" : "Запустить сервер") {
                        drop.toggle()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.4 * scale, weight: .bold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 9 * scale)
                    .padding(.vertical, 4 * scale)
                    .background(Capsule().fill(drop.isRunning ? Color.white.opacity(0.85) : m.accentColor))

                    if drop.isRunning {
                        Button("Копировать URL") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(drop.shareURLString, forType: .string)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 9.2 * scale, weight: .semibold))
                        .foregroundColor(IslandPalette.inkPrimary)
                        .padding(.horizontal, 8 * scale)
                        .padding(.vertical, 4 * scale)
                        .background(Capsule().fill(Color.white.opacity(0.12)))
                    }

                    if drop.receivedCount > 0 {
                        Text("Принято: \(drop.receivedCount)")
                            .font(.system(size: 9.0 * scale, weight: .semibold, design: .monospaced))
                            .foregroundColor(IslandPalette.appleGreen)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12 * scale)
        .padding(.vertical, 10 * scale)
        .background(
            RoundedRectangle(cornerRadius: 11 * scale, style: .continuous)
                .fill(Color.white.opacity(0.07))
                .overlay(RoundedRectangle(cornerRadius: 11 * scale, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 0.7))
        )
        .padding(.horizontal, 18 * scale)
    }
}

public struct MenuBarPopoverView: View {
    @ObservedObject var m: Model
    @ObservedObject var audio = PerAppAudioService.shared
    @ObservedObject var pomo = PomodoroService.shared
    @ObservedObject var webDrop = WebDropService.shared
    @ObservedObject var agents = AgentStatusService.shared
    public let onOpenSettings: () -> Void
    public let onShowClassicMenu: () -> Void
    public let onClosePopover: () -> Void

    public init(
        m: Model,
        onOpenSettings: @escaping () -> Void,
        onShowClassicMenu: @escaping () -> Void,
        onClosePopover: @escaping () -> Void
    ) {
        self.m = m
        self.onOpenSettings = onOpenSettings
        self.onShowClassicMenu = onShowClassicMenu
        self.onClosePopover = onClosePopover
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("MyNotch v\(AppVersion.current)")
                    .font(.system(size: 13, weight: .bold))
                Spacer()
                Button {
                    onClosePopover()
                    MusicStageController.shared.present(model: m, screen: NSScreen.main)
                } label: {
                    Label("Stage", systemImage: "sparkles.tv")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    onClosePopover()
                    LockDeskController.shared.present(model: m, screen: NSScreen.main)
                } label: {
                    Label("Lock Desk", systemImage: "moon.stars.fill")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if let np = m.nowPlaying {
                HStack(spacing: 10) {
                    ArtworkThumb(track: np, size: 38, cornerRadius: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(np.track).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Text(np.artist).font(.system(size: 10.5)).foregroundColor(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Button { m.controlMusic("previous track") } label: { Image(systemName: "backward.fill") }.buttonStyle(.plain)
                    Button { m.controlMusic("playpause") } label: {
                        Image(systemName: np.playing ? "pause.fill" : "play.fill")
                    }.buttonStyle(.borderedProminent).controlSize(.small)
                    Button { m.controlMusic("next track") } label: { Image(systemName: "forward.fill") }.buttonStyle(.plain)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))
            }

            if !audio.outputDevices.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Звук на выходе").font(.system(size: 11, weight: .semibold)).foregroundColor(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(audio.outputDevices) { dev in
                                Button {
                                    _ = audio.selectOutputDevice(dev)
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: dev.symbolName).font(.system(size: 10))
                                        Text(dev.name).font(.system(size: 10.5, weight: dev.isDefault ? .bold : .regular)).lineLimit(1)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(dev.isDefault ? m.settingsAccentColor.opacity(0.22) : Color.primary.opacity(0.07)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                Button {
                    pomo.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: pomo.running ? "pause.circle.fill" : "timer")
                        Text(pomo.formatted)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    onClosePopover()
                    ClipboardArchiveWindowController.shared.present(model: m)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "rectangle.grid.2x2.fill")
                        Text("Весь буфер")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    webDrop.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "qrcode")
                        Text(webDrop.isRunning ? "WebDrop ON" : "WebDrop")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if let ag = agents.activeAgents.first {
                HStack(spacing: 6) {
                    Image(systemName: "terminal.fill").foregroundColor(m.settingsAccentColor)
                    Text("\(ag.agentName): \(ag.liveMetricsBadge() ?? ag.state.badgeTitle)")
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                    Spacer()
                }
                .padding(7)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
            }

            Divider()

            HStack {
                Button("Настройки…") {
                    onClosePopover()
                    onOpenSettings()
                }
                Button("Меню ▾") {
                    onClosePopover()
                    onShowClassicMenu()
                }
                Spacer()
                Button(m.islandHidden ? "Показать" : "Скрыть") {
                    m.toggleManualIslandHidden()
                }
                Button("Выход") {
                    NSApp.terminate(nil)
                }
            }
            .font(.system(size: 11))
        }
        .padding(14)
        .frame(width: 310)
        .onAppear { audio.refresh() }
    }
}
