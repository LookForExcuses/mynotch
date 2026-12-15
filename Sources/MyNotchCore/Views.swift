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
            .padding(.horizontal, 8)
            .padding(.vertical, verticalPad)
            .background(
                Capsule().fill((accent ?? Color.white).opacity(accent == nil ? 0.12 : 0.24))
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
                    HStack(spacing: 4) {
                        Button { pomo.toggle() } label: {
                            HStack(spacing: 4) {
                                Image(systemName: pomo.running ? "pause.circle.fill" : "timer")
                                    .foregroundColor(pomo.isBreak ? .orange : m.accentColor)
                                Text(pomo.formatted)
                                    .font(.system(size: fontSize, weight: .semibold, design: .monospaced))
                            }
                        }
                        .buttonStyle(.plain)
                        .help(pomo.isBreak ? "Перерыв (клик — старт/пауза)" : "Помодоро (клик — старт/пауза)")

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
                    .padding(.horizontal, 8)
                    .padding(.vertical, verticalPad)
                    .background(Capsule().fill(Color.white.opacity(0.12)))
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
                .stroke(Color.white.opacity(0.16), lineWidth: 0.6)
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
        let botR: CGFloat = m.expanded ? 24 : (wings ? min(14, notchH * 0.44) : 10)
        let shape = NotchShape(topRadius: topR, bottomRadius: botR)

        ZStack(alignment: .top) {
            shape
                .fill(m.expanded ? m.theme.fillColor : .black)
                .overlay(shape.stroke(m.expanded ? m.theme.borderColor : .clear, lineWidth: 1))
                .frame(width: W, height: H)

            // Свёрнутый режим с музыкой по бокам выреза — как Dynamic Island на iPhone 16 Pro Max
            if wings, let np = m.nowPlaying {
                let thumbSize = min(max(notchH - 10, 18), 23)
                HStack(spacing: 0) {
                    HStack(spacing: 0) {
                        ArtworkThumb(track: np, size: thumbSize, cornerRadius: 5.5)
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 10)
                    .frame(width: Model.wingWidth, height: notchH)

                    // Центральная область под физическим вырезом камеры MacBook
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
                        // Верхняя полоса строго обходит физический вырез камеры по центру (notchW)
                        HStack(spacing: 0) {
                            HStack(spacing: 0) {
                                if lay.showSubInHeader && !m.subs.isEmpty {
                                    Text((m.overBudget ? "⚠︎ " : "") + m.upcoming)
                                        .font(.system(size: 11))
                                        .foregroundColor(m.overBudget ? .orange : .gray)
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

                            HStack(spacing: 8) {
                                Spacer(minLength: 0)
                                if updater.updateAvailable {
                                    Button { onOpenSettings() } label: {
                                        Image(systemName: "arrow.down.circle.fill").foregroundColor(m.accentColor)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Доступно обновление \(updater.latestVersion ?? "")")
                                }
                                Button { onOpenSettings() } label: {
                                    Image(systemName: "gearshape.fill").foregroundColor(.gray)
                                }
                                .buttonStyle(.plain)
                                .help("Настройки")
                                Button { m.pinned.toggle() } label: {
                                    Image(systemName: m.pinned ? "pin.fill" : "pin")
                                        .foregroundColor(m.pinned ? m.accentColor : .gray)
                                }
                                .buttonStyle(.plain)
                                .help(m.pinned ? "Открепить (\(m.hotKeyPreset.title))" : "Закрепить (\(m.hotKeyPreset.title))")
                            }
                            .font(.system(size: 12))
                            .padding(.leading, 6)
                            .padding(.trailing, 14)
                            .frame(width: lay.sideSlotWidth, height: notchH)
                        }
                        .frame(width: lay.innerWidth, height: notchH)

                        if let np = m.nowPlaying {
                            HStack(spacing: lay.isCompactWidth ? 9 : 12) {
                                ArtworkThumb(track: np, size: lay.artworkSize, cornerRadius: lay.isCompactHeight ? 7 : 9)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(np.track)
                                        .font(.system(size: lay.isCompactHeight ? 12 : 13, weight: .semibold))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    HStack(spacing: 5) {
                                        Text(np.artist)
                                            .font(.system(size: lay.isCompactHeight ? 10.5 : 11))
                                            .foregroundColor(.gray)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                        if lay.showPlayerBadge {
                                            Text(np.playerName)
                                                .font(.system(size: 9, weight: .medium))
                                                .foregroundColor(m.waveformColor)
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Capsule().fill(m.waveformColor.opacity(0.18)))
                                                .fixedSize()
                                        }
                                    }
                                }
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity, alignment: .leading)

                                HStack(spacing: lay.isCompactWidth ? 11 : 14) {
                                    Button { m.controlMusic("previous track") } label: { Image(systemName: "backward.fill") }
                                    Button { m.controlMusic("playpause") } label: { Image(systemName: np.playing ? "pause.fill" : "play.fill") }
                                    Button { m.controlMusic("next track") } label: { Image(systemName: "forward.fill") }
                                }
                                .buttonStyle(.plain)
                                .foregroundColor(.white)
                                .font(.system(size: lay.isCompactHeight ? 13.5 : 15))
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
                                    .foregroundColor(.white)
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
                                    .font(.system(size: lay.isCompactHeight ? 13 : 14.5, weight: .medium, design: .monospaced))
                                    .foregroundColor(.white)
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                        }
                        .padding(.leading, 18)
                        .padding(.trailing, lay.bottomTrailingForHandle)
                        .padding(.bottom, lay.bottomPadding)
                    }
                    .frame(width: lay.innerWidth, height: H, alignment: .top)

                    // Ручка изменения размера внутри внутренней границы острова, не перекрывает часы
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(.white.opacity(0.75))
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
        .animation(m.resizing ? nil : .spring(response: 0.36, dampingFraction: 0.78), value: m.expanded)
        .animation(.spring(response: 0.36, dampingFraction: 0.78), value: m.wingsVisible)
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

// MARK: - Settings Window

public final class SettingsFormState: ObservableObject {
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
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))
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
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Card("Состояние (v\(updater.currentVersion))") {
                    Text("Подписок: \(m.subs.count) (от агентов: \(agentSubs), вручную: \(m.subs.count - agentSubs))")
                    if m.budget > 0 {
                        Text("Расход в месяц: \(Int(m.spent.rounded())) из \(Int(m.budget.rounded())) \(m.budgetSymbol)" + (m.overBudget ? " — ПРЕВЫШЕН!" : ""))
                            .foregroundColor(m.overBudget ? .orange : .primary)
                    }
                    Text("Остров: \(Int(m.width))×\(Int(m.height)), ушки iPhone: \(m.showWings ? "вкл" : "выкл"), хоткей \(m.hotKeyPreset.title)")
                    Text("Плеер: \(m.nowPlaying.map { "\($0.playerName) — \($0.track)" } ?? "нет активного трека (Spotify / Apple Music / VOX)")")
                    Text("Автозапуск: \(SMAppService.mainApp.status == .enabled ? "вкл" : "выкл")")
                }

                Card("Остров, стиль iPhone и монитор") {
                    Toggle("Музыка по бокам выреза в свёрнутом виде (как на iPhone 16 Pro Max)", isOn: $m.showWings)
                    Toggle("Окрашивать звуковую волну в цвет обложки трека", isOn: $m.autoTintWaveform)
                    Toggle("Закрепить в раскрытом виде", isOn: $m.pinned)
                    Toggle("Запускать при входе в систему", isOn: Binding(
                        get: { SMAppService.mainApp.status == .enabled },
                        set: { on in
                            if on { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
                            m.objectWillChange.send()
                        }))

                    HStack {
                        Text("Тема фона").frame(width: 130, alignment: .leading)
                        Picker("", selection: $m.themeRaw) {
                            ForEach(IslandTheme.allCases) { t in Text(t.title).tag(t.rawValue) }
                        }
                    }
                    HStack {
                        Text("Цвет акцента").frame(width: 130, alignment: .leading)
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
                        Text("Монитор").frame(width: 130, alignment: .leading)
                        Picker("", selection: $m.monitor) {
                            Text("Авто (экран с вырезом)").tag(-1)
                            ForEach(Array(NSScreen.screens.enumerated()), id: \.offset) { idx, scr in
                                Text("\(idx + 1): \(scr.localizedName) (\(Int(scr.frame.width))×\(Int(scr.frame.height)))").tag(idx)
                            }
                        }
                    }
                    HStack {
                        Text("Горячая клавиша").frame(width: 130, alignment: .leading)
                        Picker("", selection: $m.hotKeyRaw) {
                            ForEach(HotKeyPreset.allCases) { hk in Text(hk.title).tag(hk.rawValue) }
                        }
                    }

                    Divider()
                    HStack(spacing: 16) {
                        Toggle("Эквалайзер", isOn: $m.showEQ)
                        Toggle("Батарея Mac", isOn: $m.showBattery)
                        Toggle("Часы", isOn: $m.showClock)
                    }
                    HStack(spacing: 16) {
                        Toggle("Помодоро", isOn: $m.showPomodoro)
                        Toggle("Прогресс загрузок", isOn: $m.showDownloads)
                    }

                    HStack { Text("Ширина"); Slider(value: $m.width, in: 380...800); Text("\(Int(m.width))").frame(width: 40) }
                    HStack { Text("Высота"); Slider(value: $m.height, in: 160...440); Text("\(Int(m.height))").frame(width: 40) }
                    Button("Сбросить размер") { m.width = 460; m.height = 215 }
                }

                Card("Гаджеты, Календарь и Помодоро") {
                    Toggle("Заряд AirPods и Apple Watch", isOn: $m.devicesOn)
                    if m.devicesOn {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(devices.info.airPodsLevel != nil ? "🎧 \(devices.info.airPodsDetail)" : "🎧 AirPods: не обнаружены рядом")
                                    .font(.footnote)
                                if let wl = devices.info.watchLevel {
                                    Text("⌚︎ \(devices.info.watchName ?? "Apple Watch"): \(wl)% (\(devices.info.watchSource))")
                                        .font(.footnote)
                                } else {
                                    Text("⌚︎ Apple Watch: если часы привязаны к iPhone, передайте заряд через CLI (`mynotch-sub watch 85`) или Команду iOS в iCloud Drive `MyNotch/watch.json`.")
                                        .font(.caption).foregroundColor(.secondary)
                                }
                            }
                            Spacer()
                            Button("Обновить") { devices.refresh() }
                        }
                        HStack {
                            TextField("Заряд Watch % (вручную / тест)", text: $d.watchManual).frame(width: 190)
                            Button("Задать Watch %") {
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

                    Divider()
                    Toggle("Календарь: ближайшая встреча (за 24 ч)", isOn: $m.calendarOn)
                    if m.calendarOn {
                        Text(calendar.nextMeeting.map { "📅 \($0.badgeText())" } ?? (calendar.authorized ? "📅 Встреч на ближайшие 24 ч нет" : "📅 Разрешите доступ к Календарю в запросе macOS"))
                            .font(.footnote).foregroundColor(.secondary)
                    }

                    Divider()
                    HStack {
                        Text("Помодоро: фокус \(pomo.workMinutes) мин / перерыв \(pomo.breakMinutes) мин")
                        Spacer()
                        Stepper("", value: $pomo.workMinutes, in: 5...90, step: 5).labelsHidden()
                        Button(pomo.running ? "Пауза (\(pomo.formatted))" : "Старт (\(pomo.formatted))") { pomo.toggle() }
                        Button("Сброс") { pomo.reset() }
                    }
                }

                Card("Бюджет и уведомления о списаниях") {
                    HStack {
                        Text("Месячный бюджет:")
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
                        Text("В месяц: \(Int(m.spent.rounded())) из \(Int(m.budget.rounded())) \(m.budgetSymbol)" + (m.overBudget ? " — превышение на \(Int((m.spent - m.budget).rounded())) \(m.budgetSymbol)" : ""))
                            .font(.footnote)
                            .foregroundColor(m.overBudget ? .orange : .secondary)
                    }

                    Divider()
                    Toggle("Уведомлять за 1 день до списания подписки", isOn: $m.notifyEnabled)
                    Toggle("Тихий режим (откладывать ночные уведомления до утра)", isOn: $m.quietEnabled)
                    if m.quietEnabled {
                        HStack {
                            Text("Не беспокоить с")
                            Picker("", selection: $m.quietFrom) {
                                ForEach(0..<24, id: \.self) { h in Text(String(format: "%02d:00", h)).tag(h) }
                            }.frame(width: 85)
                            Text("до")
                            Picker("", selection: $m.quietTo) {
                                ForEach(0..<24, id: \.self) { h in Text(String(format: "%02d:00", h)).tag(h) }
                            }.frame(width: 85)
                        }
                    }
                    Button("Отправить тестовое уведомление") {
                        Notifier.send("MyNotch работает", "Уведомления о списаниях и Помодоро активны.")
                    }
                }

                Card("Подписки") {
                    if m.subs.isEmpty { Text("Пока пусто").foregroundColor(.secondary) }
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
                        Text("По валютам в месяц: " + totals.joined(separator: " + ")).font(.footnote).foregroundColor(.secondary)
                    }
                    Divider()
                    HStack {
                        TextField("Название", text: $d.name).frame(width: 120)
                        TextField("Цена", text: $d.price).frame(width: 65)
                        Picker("", selection: $d.currency) {
                            Text("₽").tag("RUB"); Text("$").tag("USD"); Text("€").tag("EUR"); Text("£").tag("GBP")
                        }.frame(width: 65)
                        Picker("", selection: $d.cycle) {
                            Text("мес").tag("month"); Text("год").tag("year"); Text("нед").tag("week")
                        }.frame(width: 75)
                    }
                    HStack {
                        DatePicker("Следующий платёж", selection: $d.date, displayedComponents: .date)
                        Button("Добавить") {
                            guard !d.name.isEmpty, let p = Double(d.price.replacingOccurrences(of: ",", with: ".")) else { return }
                            m.subs.append(Sub(name: d.name, price: p, currency: d.currency, next: d.date, cycle: d.cycle, note: d.note))
                            d.name = ""; d.price = ""; d.note = ""
                        }
                    }
                }

                Card("Резервная копия и автообновление") {
                    HStack {
                        Button("Экспорт настроек…") { exportBackup() }
                        Button("Импорт настроек…") { importBackup() }
                        if !d.backupMessage.isEmpty {
                            Text(d.backupMessage).font(.caption).foregroundColor(.secondary)
                        }
                    }
                    Divider()
                    Toggle("Проверять новые релизы на GitHub при запуске", isOn: $m.updatesOn)
                    HStack {
                        Button("Проверить обновления") { updater.check(userInitiated: true) }
                            .disabled(updater.installing)
                        if updater.updateAvailable {
                            Button("Обновить до \(updater.latestVersion ?? "") и перезапустить") {
                                updater.installUpdate()
                            }
                            .disabled(updater.installing)
                        }
                    }
                    if !updater.statusText.isEmpty {
                        Text(updater.statusText).font(.footnote).foregroundColor(updater.updateAvailable ? .green : .secondary)
                    }
                }

                Card("Активность агентов") {
                    if m.log.isEmpty { Text("Агенты ещё ничего не меняли").foregroundColor(.secondary) }
                    ForEach(Array(m.log.prefix(10).enumerated()), id: \.offset) { _, line in
                        Text(line).font(.system(size: 11, design: .monospaced)).foregroundColor(.secondary)
                    }
                    HStack {
                        Button("Показать файлы в Finder") { NSWorkspace.shared.activateFileViewerSelecting([m.subsURL]) }
                        Button("Инструкция для агентов") {
                            NSWorkspace.shared.open(URL(string: "https://github.com/LookForExcuses/mynotch/blob/main/AGENTS.md")!)
                        }
                    }
                }
            }
            .padding(20)
        }
        .frame(width: 600, height: 700)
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
