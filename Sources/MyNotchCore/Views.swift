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

/// Тактильная кнопка для иконок управления внутри острова (подсветка при наведении и отклик нажатия, как в Alcove).
public struct TactileIconButton: View {
    let systemName: String
    var size: CGFloat = 13
    var pad: CGFloat = 6
    var tint: Color = .white
    var helpText: String = ""
    let action: () -> Void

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
                .foregroundColor(tint)
                .padding(pad)
                .background(Circle().fill(Color.white.opacity(0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(helpText)
    }
}

/// 6-полосная симметричная звуковая волна в стиле Dynamic Island iPhone 16 Pro Max.
public struct IOSWaveformView: View {
    public let active: Bool
    public var color: Color
    public var maxHeight: CGFloat = 17

    private static let envelope: [Double] = [0.50, 0.74, 0.62, 0.90, 1.00, 0.68]
    private static let idleHeights: [CGFloat] = [4.0, 6.0, 5.0, 7.0, 6.0, 4.0]

    public init(active: Bool, color: Color, maxHeight: CGFloat = 17) {
        self.active = active
        self.color = color
        self.maxHeight = maxHeight
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !active)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2.3) {
                ForEach(0..<6, id: \.self) { i in
                    let h: CGFloat = {
                        guard active else { return Self.idleHeights[i] }
                        let w1 = 0.5 + 0.5 * sin(t * (3.8 + Double(i) * 0.85) + Double(i) * 1.35)
                        let w2 = 0.55 + 0.45 * sin(t * (2.1 + Double(5 - i) * 0.4) + Double(i) * 0.9)
                        let amp = max(0.18, Self.envelope[i] * (0.25 + 0.75 * w1 * w2))
                        return max(3.5, maxHeight * CGFloat(amp))
                    }()
                    Capsule()
                        .fill(color.opacity(active ? (i % 2 == 0 ? 0.88 : 1.0) : 0.55))
                        .frame(width: 2.5, height: h)
                }
            }
            .frame(height: maxHeight, alignment: .center)
        }
    }
}

public struct EqualizerView: View {
    public let active: Bool
    public var accent: Color = .green
    public var maxHeight: CGFloat = 20
    public init(active: Bool, accent: Color = .green, maxHeight: CGFloat = 20) {
        self.active = active
        self.accent = accent
        self.maxHeight = maxHeight
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !active)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2.8) {
                ForEach(0..<9, id: \.self) { i in
                    let v = active
                        ? (0.5 + 0.5 * sin(t * (3.2 + Double(i) * 0.85) + Double(i) * 1.6)) * (0.55 + 0.45 * sin(t * 1.4 + Double(i)))
                        : 0.16
                    Capsule()
                        .fill(accent)
                        .frame(width: 3.0, height: max(3.0, maxHeight * CGFloat(abs(v))))
                }
            }
            .frame(height: maxHeight, alignment: .center)
        }
    }
}

public struct ChipsRow: View {
    @ObservedObject var m: Model
    @ObservedObject var devices = DevicesService.shared
    @ObservedObject var calendar = CalendarService.shared
    @ObservedObject var pomo = PomodoroService.shared
    @ObservedObject var downloads = DownloadsService.shared
    public var includeSubscriptionChip: Bool = false
    public var fontSize: CGFloat = 11
    public var verticalPad: CGFloat = 4

    public init(m: Model, includeSubscriptionChip: Bool = false, fontSize: CGFloat = 11, verticalPad: CGFloat = 4) {
        self.m = m
        self.includeSubscriptionChip = includeSubscriptionChip
        self.fontSize = fontSize
        self.verticalPad = verticalPad
    }

    private func chip<C: View>(accent: Color? = nil, @ViewBuilder _ content: () -> C) -> some View {
        content()
            .font(.system(size: fontSize, weight: .medium))
            .foregroundColor(.white)
            .padding(.horizontal, 9)
            .padding(.vertical, verticalPad)
            .background(
                Capsule()
                    .fill((accent ?? Color.white).opacity(accent == nil ? 0.10 : 0.22))
                    .overlay(Capsule().stroke((accent ?? Color.white).opacity(accent == nil ? 0.12 : 0.35), lineWidth: 0.6))
            )
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if includeSubscriptionChip && !m.subs.isEmpty {
                    chip(accent: m.overBudget ? .orange : nil) {
                        HStack(spacing: 4) {
                            Image(systemName: m.overBudget ? "exclamationmark.triangle.fill" : "creditcard.fill")
                                .foregroundColor(m.overBudget ? .orange : m.accentColor)
                            Text(m.upcoming).lineLimit(1)
                        }
                    }
                    .help(m.overBudget ? "Бюджет превышен: \(Int(m.spent)) из \(Int(m.budget)) \(m.budgetSymbol)/мес" : "Ближайшее списание")
                }

                if m.devicesOn, let ap = devices.info.airPodsLevel {
                    chip {
                        HStack(spacing: 4) {
                            Image(systemName: "airpodspro")
                                .foregroundColor(m.accentColor)
                            Text("\(ap)%")
                        }
                    }
                    .help(devices.info.airPodsDetail)
                }

                if m.devicesOn, let wl = devices.info.watchLevel {
                    chip {
                        HStack(spacing: 4) {
                            Image(systemName: "applewatch")
                                .foregroundColor(m.accentColor)
                            Text("\(devices.info.watchCharging ? "⚡︎" : "")\(wl)%")
                        }
                    }
                    .help("\(devices.info.watchName ?? "Apple Watch"): \(wl)% (\(devices.info.watchSource))")
                }

                if m.calendarOn, let ev = calendar.nextMeeting {
                    Button {
                        if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
                            NSWorkspace.shared.open(u)
                        }
                    } label: {
                        chip {
                            HStack(spacing: 4) {
                                Image(systemName: "calendar")
                                    .foregroundColor(m.accentColor)
                                Text(ev.badgeText())
                                    .lineLimit(1)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }

                if m.showDownloads, let dl = downloads.active {
                    chip(accent: dl.finished ? .green : m.accentColor) {
                        HStack(spacing: 4) {
                            Image(systemName: dl.finished ? "checkmark.circle.fill" : "arrow.down.circle.fill")
                            Text(dl.name).lineLimit(1).frame(maxWidth: 110)
                            if let f = dl.fraction, !dl.finished {
                                Text("\(Int(f * 100))%").foregroundColor(.white.opacity(0.8))
                            } else {
                                Text(dl.bytesText).foregroundColor(.white.opacity(0.8))
                            }
                        }
                    }
                }

                if m.showPomodoro {
                    HStack(spacing: 5) {
                        Button { pomo.toggle() } label: {
                            HStack(spacing: 4) {
                                Image(systemName: pomo.running ? "pause.circle.fill" : "timer")
                                    .foregroundColor(pomo.isBreak ? .orange : m.accentColor)
                                Text(pomo.formatted)
                                    .font(.system(size: fontSize, weight: .semibold, design: .monospaced))
                            }
                        }
                        .buttonStyle(.plain)
                        .help(pomo.isBreak ? "Перерыв (клик: старт/пауза)" : "Помодоро (клик: старт/пауза)")

                        if pomo.running || pomo.remaining != pomo.workMinutes * 60 {
                            Button { pomo.reset() } label: {
                                Image(systemName: "arrow.counterclockwise")
                                    .font(.system(size: 9))
                                    .foregroundColor(.gray)
                            }
                            .buttonStyle(.plain)
                            .help("Сбросить таймер")
                        }
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, verticalPad)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(0.10))
                            .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.6))
                    )
                }
            }
            .padding(.horizontal, 18)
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

public struct IslandView: View {
    @ObservedObject var m: Model
    @ObservedObject var updater = Updater.shared
    public var onOpenSettings: () -> Void

    public init(m: Model, onOpenSettings: @escaping () -> Void) {
        self.m = m
        self.onOpenSettings = onOpenSettings
    }

    var notchW: CGFloat { m.notchW }
    var notchH: CGFloat { m.notchH }

    public var body: some View {
        let wings = !m.expanded && m.wingsVisible
        let W: CGFloat = m.expanded ? CGFloat(m.width) : m.collapsedWidth
        let H: CGFloat = m.expanded ? CGFloat(m.height) : notchH
        let topR: CGFloat = m.expanded ? 8 : (wings ? Model.topFillet : 0)
        let botR: CGFloat = m.expanded ? 22 : (wings ? min(14, notchH * 0.44) : 10)
        let shape = NotchShape(topRadius: topR, bottomRadius: botR)

        // Блик по нижнему контуру стекла, при нулевой линии сверху для бесшовного слияния с рамкой экрана
        let bottomStrokeColor: Color = (m.expanded && m.theme != .classic)
            ? m.theme.borderColor
            : Color.white.opacity(m.expanded ? 0.14 : (wings ? 0.10 : 0.0))
        let rimGradient = LinearGradient(
            colors: [Color.white.opacity(0.0), bottomStrokeColor],
            startPoint: .top,
            endPoint: .bottom
        )

        ZStack(alignment: .top) {
            ZStack(alignment: .topLeading) {
                shape.fill(m.expanded ? m.theme.fillColor : .black)

                // Локальный мягкий отсвет обложки (один акцент глубины, как в Alcove / NotchNook)
                if m.expanded, m.nowPlaying != nil {
                    Circle()
                        .fill(m.waveformColor.opacity(0.18))
                        .frame(width: 120, height: 120)
                        .blur(radius: 28)
                        .offset(x: 16, y: notchH - 6)
                }
            }
            .frame(width: W, height: H)
            .clipShape(shape)
            .overlay(shape.stroke(rimGradient, lineWidth: 0.9))

            // Свёрнутый режим с музыкой по бокам выреза (стиль Dynamic Island iPhone 16 Pro Max)
            if wings, let np = m.nowPlaying {
                let thumbSize = min(max(notchH - 10, 18), 23)
                HStack(spacing: 0) {
                    HStack(spacing: 0) {
                        ArtworkThumb(track: np, size: thumbSize, cornerRadius: 5.5)
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 10)
                    .frame(width: Model.wingWidth, height: notchH)

                    Color.clear.frame(width: notchW, height: notchH)

                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        IOSWaveformView(
                            active: np.playing,
                            color: m.waveformColor,
                            maxHeight: min(notchH - 13, 17)
                        )
                    }
                    .padding(.trailing, 11)
                    .frame(width: Model.wingWidth, height: notchH)
                }
                .padding(.horizontal, Model.topFillet)
                .frame(width: W, height: notchH)
                .transition(.opacity)
            }

            if m.expanded {
                let lay = IslandLayoutMetrics(width: W, height: H, notchW: notchW, notchH: notchH, topRadius: topR)
                let clockText = lay.useShortClock ? String(m.time.prefix(5)) : m.time

                ZStack(alignment: .bottomTrailing) {
                    VStack(spacing: lay.rowSpacing) {
                        HStack(spacing: 0) {
                            HStack(spacing: 0) {
                                if lay.showSubInHeader && !m.subs.isEmpty {
                                    Text((m.overBudget ? "⚠︎ " : "") + m.upcoming)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(m.overBudget ? .orange : Color.white.opacity(0.62))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                        .help(m.overBudget ? "Бюджет превышен: \(Int(m.spent)) из \(Int(m.budget)) \(m.budgetSymbol)/мес" : "Ближайшее списание")
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.leading, 14)
                            .padding(.trailing, 6)
                            .frame(width: lay.sideSlotWidth, height: notchH)

                            Color.clear.frame(width: notchW, height: notchH)

                            HStack(spacing: 6) {
                                Spacer(minLength: 0)
                                if updater.updateAvailable {
                                    TactileIconButton("arrow.down.circle.fill", size: 11, pad: 4.5, tint: m.accentColor, helpText: "Доступно обновление \(updater.latestVersion ?? "")") {
                                        onOpenSettings()
                                    }
                                }
                                TactileIconButton("gearshape.fill", size: 10.5, pad: 4.5, tint: Color.white.opacity(0.68), helpText: "Настройки") {
                                    onOpenSettings()
                                }
                                TactileIconButton(m.pinned ? "pin.fill" : "pin", size: 10.5, pad: 4.5, tint: m.pinned ? m.accentColor : Color.white.opacity(0.68), helpText: m.pinned ? "Открепить (\(m.hotKeyPreset.title))" : "Закрепить (\(m.hotKeyPreset.title))") {
                                    m.pinned.toggle()
                                }
                            }
                            .padding(.leading, 6)
                            .padding(.trailing, 12)
                            .frame(width: lay.sideSlotWidth, height: notchH)
                        }
                        .frame(width: lay.innerWidth, height: notchH)

                        if let np = m.nowPlaying {
                            HStack(spacing: lay.isCompactWidth ? 10 : 12) {
                                ArtworkThumb(track: np, size: lay.artworkSize, cornerRadius: lay.isCompactHeight ? 7 : 10)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(np.track)
                                        .font(.system(size: lay.isCompactHeight ? 12.5 : 13.5, weight: .semibold))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    HStack(spacing: 6) {
                                        Text(np.artist)
                                            .font(.system(size: lay.isCompactHeight ? 10.5 : 11.5))
                                            .foregroundColor(Color.white.opacity(0.62))
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                        if lay.showPlayerBadge {
                                            Text(np.playerName)
                                                .font(.system(size: 9, weight: .semibold))
                                                .foregroundColor(m.waveformColor)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 1.5)
                                                .background(Capsule().fill(m.waveformColor.opacity(0.18)))
                                                .fixedSize()
                                        }
                                    }
                                }
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity, alignment: .leading)

                                HStack(spacing: lay.isCompactWidth ? 5 : 7) {
                                    TactileIconButton("backward.fill", size: lay.isCompactHeight ? 11.5 : 12.5, pad: lay.isCompactHeight ? 5.5 : 6.5, helpText: "Предыдущий трек") {
                                        m.controlMusic("previous track")
                                    }
                                    TactileIconButton(np.playing ? "pause.fill" : "play.fill", size: lay.isCompactHeight ? 12.5 : 14, pad: lay.isCompactHeight ? 6.5 : 7.5, helpText: np.playing ? "Пауза" : "Воспроизвести") {
                                        m.controlMusic("playpause")
                                    }
                                    TactileIconButton("forward.fill", size: lay.isCompactHeight ? 11.5 : 12.5, pad: lay.isCompactHeight ? 5.5 : 6.5, helpText: "Следующий трек") {
                                        m.controlMusic("next track")
                                    }
                                }
                                .fixedSize()
                            }
                            .padding(.horizontal, 18)
                        }

                        ChipsRow(
                            m: m,
                            includeSubscriptionChip: !lay.showSubInHeader,
                            fontSize: lay.chipFontSize,
                            verticalPad: lay.chipVerticalPad
                        )

                        Spacer(minLength: 0)

                        HStack(spacing: 8) {
                            if m.showBattery {
                                Label(m.battery, systemImage: "battery.100")
                                    .font(.system(size: lay.isCompactHeight ? 11 : 12, weight: .medium))
                                    .foregroundColor(Color.white.opacity(0.88))
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                            Spacer(minLength: 4)
                            if m.showEQ && m.nowPlaying != nil {
                                EqualizerView(
                                    active: m.nowPlaying?.playing == true,
                                    accent: m.waveformColor,
                                    maxHeight: lay.eqMaxHeight
                                )
                                .fixedSize()
                            }
                            Spacer(minLength: 4)
                            if m.showClock {
                                Text(clockText)
                                    .font(.system(size: lay.isCompactHeight ? 12.5 : 14, weight: .semibold, design: .monospaced))
                                    .foregroundColor(Color.white.opacity(0.90))
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                        }
                        .padding(.leading, 18)
                        .padding(.trailing, lay.bottomTrailingForHandle)
                        .padding(.bottom, lay.bottomPadding)
                    }
                    .frame(width: lay.innerWidth, height: H, alignment: .top)

                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.white.opacity(0.65))
                        .padding(8)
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
                                    m.width = min(800, max(380, m.startW + 2 * (mouse.x - m.startMouse.x)))
                                    m.height = min(440, max(160, m.startH + (m.startMouse.y - mouse.y)))
                                }
                                .onEnded { _ in m.resizing = false }
                        )
                }
                .padding(.horizontal, topR)
                .frame(width: W, height: H, alignment: .top)
                .clipShape(shape)
                .transition(.opacity)
            }
        }
        .frame(width: W, height: H, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .animation(m.resizing ? nil : .spring(response: 0.34, dampingFraction: 0.80), value: m.expanded)
        .animation(.spring(response: 0.34, dampingFraction: 0.80), value: m.wingsVisible)
        .onHover { m.setHoverDebounced($0) }
        .contextMenu {
            Button(m.pinned ? "Открепить (\(m.hotKeyPreset.title))" : "Закрепить (\(m.hotKeyPreset.title))") { m.pinned.toggle() }
            Toggle("Музыка по бокам выреза (стиль iPhone)", isOn: $m.showWings)
            Button(PomodoroService.shared.running ? "Пауза Помодоро" : "Старт Помодоро") { PomodoroService.shared.toggle() }
            Button("Настройки…") { onOpenSettings() }
            Divider()
            Button("Выйти") { NSApp.terminate(nil) }
        }
    }
}

// MARK: - Settings Window (4-tab macOS Preferences)

public enum SettingsTab: String, CaseIterable, Identifiable {
    case appearance = "Остров и вид"
    case widgets = "Музыка и гаджеты"
    case subscriptions = "Подписки и бюджет"
    case system = "Система и агенты"
    public var id: String { rawValue }
}

public final class SettingsFormState: ObservableObject {
    @Published public var tab: SettingsTab = .appearance
    @Published public var name = ""
    @Published public var price = ""
    @Published public var currency = "RUB"
    @Published public var date = Date()
    @Published public var cycle = "month"
    @Published public var note = ""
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
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.system(size: 13, weight: .semibold))
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.primary.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(Color.primary.opacity(0.09), lineWidth: 0.8)
                )
        )
    }
}

public struct SettingsView: View {
    @ObservedObject var m: Model
    @StateObject var d = SettingsFormState()
    @ObservedObject var devices = DevicesService.shared
    @ObservedObject var calendar = CalendarService.shared
    @ObservedObject var pomo = PomodoroService.shared
    @ObservedObject var updater = Updater.shared

    public init(m: Model) { self.m = m }

    var agentSubs: Int { m.subs.filter { $0.source != "вручную" }.count }

    public var body: some View {
        VStack(spacing: 0) {
            // Шапка окна настроек в стиле нативных утилит macOS (Alcove / NotchNook)
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.black)
                            .frame(width: 40, height: 40)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(Color.white.opacity(0.16), lineWidth: 0.8)
                            )
                        IOSWaveformView(active: false, color: m.accentColor, maxHeight: 16)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("MyNotch").font(.system(size: 15, weight: .bold))
                            Text("v\(updater.currentVersion)")
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                        Text("\(m.subs.count) подписок · хоткей \(m.hotKeyPreset.title) · \(m.pinned ? "закреплён" : "раскрытие по наведению")")
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    Button(m.pinned ? "Открепить остров" : "Показать остров") {
                        m.pinned.toggle()
                    }
                }

                Picker("", selection: $d.tab) {
                    ForEach(SettingsTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 12)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch d.tab {
                    case .appearance:
                        appearanceTab
                    case .widgets:
                        widgetsTab
                    case .subscriptions:
                        subscriptionsTab
                    case .system:
                        systemTab
                    }
                }
                .padding(20)
            }
        }
        .frame(width: 600, height: 560)
    }

    private var appearanceTab: some View {
        Group {
            Card("Стиль iPhone 16 Pro Max и поведение") {
                Toggle("Показывать обложку и волну по бокам выреза в свёрнутом виде", isOn: $m.showWings)
                Toggle("Окрашивать звуковую волну в доминирующий цвет обложки", isOn: $m.autoTintWaveform)
                Toggle("Закрепить остров в раскрытом состоянии", isOn: $m.pinned)
                Toggle("Запускать MyNotch при входе в систему", isOn: Binding(
                    get: { SMAppService.mainApp.status == .enabled },
                    set: { on in
                        if on { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
                        m.objectWillChange.send()
                    }))
            }

            Card("Тема, цвет и экран") {
                HStack {
                    Text("Тема поверхности").frame(width: 140, alignment: .leading)
                    Picker("", selection: $m.themeRaw) {
                        ForEach(IslandTheme.allCases) { t in Text(t.title).tag(t.rawValue) }
                    }
                }
                HStack {
                    Text("Акцентный цвет").frame(width: 140, alignment: .leading)
                    Picker("", selection: $m.accent) {
                        Text("Зелёный").tag("green")
                        Text("Синий").tag("blue")
                        Text("Оранжевый").tag("orange")
                        Text("Розовый").tag("pink")
                        Text("Фиолетовый").tag("purple")
                        Text("Красный").tag("red")
                        Text("Белый").tag("white")
                    }
                }
                HStack {
                    Text("Монитор").frame(width: 140, alignment: .leading)
                    Picker("", selection: $m.monitor) {
                        Text("Авто (экран с вырезом)").tag(-1)
                        ForEach(Array(NSScreen.screens.enumerated()), id: \.offset) { idx, scr in
                            Text("\(idx + 1): \(scr.localizedName) (\(Int(scr.frame.width))×\(Int(scr.frame.height)))").tag(idx)
                        }
                    }
                }
                HStack {
                    Text("Горячая клавиша").frame(width: 140, alignment: .leading)
                    Picker("", selection: $m.hotKeyRaw) {
                        ForEach(HotKeyPreset.allCases) { hk in Text(hk.title).tag(hk.rawValue) }
                    }
                }
            }

            Card("Габариты раскрытого острова") {
                HStack { Text("Ширина"); Slider(value: $m.width, in: 380...800); Text("\(Int(m.width)) pt").frame(width: 55, alignment: .trailing) }
                HStack { Text("Высота"); Slider(value: $m.height, in: 160...440); Text("\(Int(m.height)) pt").frame(width: 55, alignment: .trailing) }
                HStack {
                    Button("Сбросить (460×215)") { m.width = 460; m.height = 215 }
                    Text("Также тянется за ручку в правом нижнем углу острова.")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
        }
    }

    private var widgetsTab: some View {
        Group {
            Card("Элементы на острове") {
                HStack(spacing: 18) {
                    Toggle("Эквалайзер", isOn: $m.showEQ)
                    Toggle("Батарея Mac", isOn: $m.showBattery)
                    Toggle("Часы", isOn: $m.showClock)
                }
                HStack(spacing: 18) {
                    Toggle("Таймер Помодоро", isOn: $m.showPomodoro)
                    Toggle("Индикатор загрузок (~/Downloads)", isOn: $m.showDownloads)
                }
                Text("Активный плеер: \(m.nowPlaying.map { "\($0.playerName) (\($0.track))" } ?? "ожидание трека в Spotify, Apple Music или VOX")")
                    .font(.footnote).foregroundColor(.secondary)
            }

            Card("AirPods и Apple Watch") {
                Toggle("Показывать заряд подключённых наушников и часов", isOn: $m.devicesOn)
                if m.devicesOn {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(devices.info.airPodsLevel != nil ? "AirPods: \(devices.info.airPodsDetail)" : "AirPods: нет активного Bluetooth-маяка рядом")
                                .font(.footnote)
                            if let wl = devices.info.watchLevel {
                                Text("\(devices.info.watchName ?? "Apple Watch"): \(wl)% (\(devices.info.watchSource))")
                                    .font(.footnote)
                            } else {
                                Text("Apple Watch: для часов в паре с iPhone передайте процент командой `mynotch-sub watch 85` или через iCloud Drive `MyNotch/watch.json`.")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                        }
                        Spacer()
                        Button("Обновить") { devices.refresh() }
                    }
                    HStack {
                        TextField("Заряд Watch % (0..100)", text: $d.watchManual).frame(width: 170)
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
                    }
                }
            }

            Card("Календарь и Помодоро") {
                Toggle("Ближайшая встреча из Календаря (на 24 часа вперёд)", isOn: $m.calendarOn)
                if m.calendarOn {
                    Text(calendar.nextMeeting.map { "Следующая: \($0.badgeText())" } ?? (calendar.authorized ? "Событий на ближайшие 24 часа нет" : "Ожидается разрешение доступа к Календарю macOS"))
                        .font(.footnote).foregroundColor(.secondary)
                }
                Divider()
                HStack {
                    Text("Сессия Помодоро: \(pomo.workMinutes) мин / перерыв \(pomo.breakMinutes) мин")
                    Spacer()
                    Stepper("", value: $pomo.workMinutes, in: 5...90, step: 5).labelsHidden()
                    Button(pomo.running ? "Пауза (\(pomo.formatted))" : "Старт (\(pomo.formatted))") { pomo.toggle() }
                    Button("Сброс") { pomo.reset() }
                }
            }
        }
    }

    private var subscriptionsTab: some View {
        Group {
            Card("Месячный бюджет и уведомления") {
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
                        .tint(m.overBudget ? .red : m.accentColor)
                    Text("Расход: \(Int(m.spent.rounded())) из \(Int(m.budget.rounded())) \(m.budgetSymbol)/мес" + (m.overBudget ? " (превышен на \(Int((m.spent - m.budget).rounded())) \(m.budgetSymbol))" : ""))
                        .font(.footnote)
                        .foregroundColor(m.overBudget ? .orange : .secondary)
                }
                Divider()
                Toggle("Уведомлять за 1 день до списания подписки", isOn: $m.notifyEnabled)
                Toggle("Тихий режим (не будить ночью, доставить утром)", isOn: $m.quietEnabled)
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
                Button("Проверить системное уведомление") {
                    Notifier.send("MyNotch активен", "Уведомления о списаниях и таймере Помодоро работают.")
                }
            }

            Card("Список подписок (\(m.subs.count), от агентов: \(agentSubs))") {
                if m.subs.isEmpty {
                    Text("Подписок пока нет. Добавьте вручную ниже или поручите ИИ-агенту через `tools/mynotch-sub add`.")
                        .font(.footnote).foregroundColor(.secondary)
                }
                ForEach(m.subs.sorted { $0.nextCharge() < $1.nextCharge() }) { sub in
                    HStack {
                        Text(sub.name).frame(width: 120, alignment: .leading).help(sub.note)
                        Text("\(sub.price, specifier: "%.0f") \(sub.symbol)")
                        Text(sub.cycle == "week" ? "нед" : sub.cycle == "year" ? "год" : "мес").foregroundColor(.secondary)
                        Text(sub.source).font(.caption).padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(sub.source == "вручную" ? Color.gray.opacity(0.25) : Color.green.opacity(0.3)))
                        Spacer()
                        Text(sub.nextCharge(), style: .date).foregroundColor(.secondary)
                        Button { m.subs.removeAll { $0.id == sub.id } } label: { Image(systemName: "trash") }.buttonStyle(.plain)
                    }
                }
                if !m.subs.isEmpty {
                    let totals = Dictionary(grouping: m.subs, by: { $0.currency }).map { _, v in
                        "\(Int(v.reduce(0) { $0 + $1.perMonth })) \(v[0].symbol)"
                    }.sorted()
                    Text("Сумма по валютам в месяц: " + totals.joined(separator: " + ")).font(.footnote).foregroundColor(.secondary)
                }
                Divider()
                HStack {
                    TextField("Сервис", text: $d.name).frame(width: 120)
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
                        guard !d.name.isEmpty, let p = Double(d.price.replacingOccurrences(of: ",", with: ".")) else { return }
                        m.subs.append(Sub(name: d.name, price: p, currency: d.currency, next: d.date, cycle: d.cycle, note: d.note))
                        d.name = ""; d.price = ""; d.note = ""
                    }
                }
            }
        }
    }

    private var systemTab: some View {
        Group {
            Card("Резервная копия и обновления") {
                HStack {
                    Button("Экспорт настроек в JSON…") { exportBackup() }
                    Button("Импорт настроек из JSON…") { importBackup() }
                    if !d.backupMessage.isEmpty {
                        Text(d.backupMessage).font(.caption).foregroundColor(.secondary)
                    }
                }
                Divider()
                Toggle("Проверять выход новых релизов на GitHub при запуске", isOn: $m.updatesOn)
                HStack {
                    Button("Проверить обновления") { updater.check(userInitiated: true) }
                        .disabled(updater.installing)
                    if updater.updateAvailable {
                        Button("Установить \(updater.latestVersion ?? "") и перезапустить") {
                            updater.installUpdate()
                        }
                        .disabled(updater.installing)
                    }
                }
                if !updater.statusText.isEmpty {
                    Text(updater.statusText).font(.footnote).foregroundColor(updater.updateAvailable ? .green : .secondary)
                }
            }

            Card("Журнал изменений от ИИ-агентов") {
                if m.log.isEmpty {
                    Text("Записей от агентов пока нет. Файл журнала: ~/.mynotch/changelog.jsonl").font(.footnote).foregroundColor(.secondary)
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
