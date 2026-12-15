import SwiftUI
import AppKit
import IOKit.ps
import ServiceManagement

let ud = UserDefaults.standard

let dayFmt: DateFormatter = {
    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f
}()

struct Sub: Codable, Identifiable {
    var id = UUID()
    var name: String
    var price: Double
    var currency: String
    var next: Date
    var cycle: String   // week / month / year
    var note: String = ""
    var source: String = "вручную"

    enum CodingKeys: String, CodingKey { case name, price, currency, next, cycle, note, source }
    init(name: String, price: Double, currency: String, next: Date, cycle: String, note: String = "", source: String = "вручную") {
        self.source = source
        self.name = name; self.price = price; self.currency = currency; self.next = next; self.cycle = cycle; self.note = note
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        price = try c.decode(Double.self, forKey: .price)
        currency = (try c.decodeIfPresent(String.self, forKey: .currency) ?? "USD").uppercased()
        cycle = try c.decodeIfPresent(String.self, forKey: .cycle) ?? "month"
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? "вручную"
        let ds = try c.decode(String.self, forKey: .next)
        guard let dt = dayFmt.date(from: ds) else {
            throw DecodingError.dataCorruptedError(forKey: .next, in: c, debugDescription: "expected YYYY-MM-DD")
        }
        next = dt
    }
    func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(name, forKey: .name); try c.encode(price, forKey: .price)
        try c.encode(currency, forKey: .currency); try c.encode(dayFmt.string(from: next), forKey: .next)
        try c.encode(cycle, forKey: .cycle); try c.encode(note, forKey: .note); try c.encode(source, forKey: .source)
    }
    var nextCharge: Date {
        let cal = Calendar.current
        var d = next
        let comp: Calendar.Component = cycle == "week" ? .weekOfYear : cycle == "year" ? .year : .month
        while d < cal.startOfDay(for: Date()) { d = cal.date(byAdding: comp, value: 1, to: d) ?? d.addingTimeInterval(86400 * 30) }
        return d
    }
    var perMonth: Double { cycle == "week" ? price * 52 / 12 : cycle == "year" ? price / 12 : price }
    var symbol: String { ["RUB": "₽", "USD": "$", "EUR": "€", "GBP": "£"][currency] ?? currency }
}

final class Model: ObservableObject {
    @Published var expanded = false { didSet { if oldValue != expanded { onChange?() } } }
    @Published var hover = false { didSet { refresh() } }
    @Published var pinned = ud.bool(forKey: "pinned") { didSet { ud.set(pinned, forKey: "pinned"); refresh() } }
    @Published var width: Double = min(800, max(380, ud.object(forKey: "width") as? Double ?? 440)) {
        didSet { ud.set(width, forKey: "width"); onChange?() } }
    @Published var height: Double = min(420, max(160, ud.object(forKey: "height") as? Double ?? 190)) {
        didSet { ud.set(height, forKey: "height"); onChange?() } }
    @Published var showEQ: Bool = ud.object(forKey: "showEQ") as? Bool ?? true {
        didSet { ud.set(showEQ, forKey: "showEQ") } }
    @Published var resizing = false
    @Published var showBattery: Bool = ud.object(forKey: "showBattery") as? Bool ?? true { didSet { ud.set(showBattery, forKey: "showBattery") } }
    @Published var showClock: Bool = ud.object(forKey: "showClock") as? Bool ?? true { didSet { ud.set(showClock, forKey: "showClock") } }
    @Published var log: [String] = []
    static let logURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".mynotch/changelog.jsonl")
    func loadLog() {
        guard let t = try? String(contentsOf: Model.logURL, encoding: .utf8) else { log = []; return }
        log = t.split(separator: "\n").suffix(30).reversed().compactMap { line in
            guard let o = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { return nil }
            let at = (o["at"] as? String ?? "").prefix(16).replacingOccurrences(of: "T", with: " ")
            return "\(at)  \(o["by"] as? String ?? "?"): \(o["action"] as? String ?? "") \(o["name"] as? String ?? "")"
        }
    }
    // Источник правды — файл ~/.mynotch/subscriptions.json (его могут править агенты через tools/mynotch-sub)
    static let subsURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".mynotch/subscriptions.json")
    var loading = false
    var subsMTime = Date.distantPast
    @Published var subs: [Sub] = [] { didSet { if !loading { saveSubs() } } }

    func loadSubs() {
        let url = Model.subsURL
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !fm.fileExists(atPath: url.path) {
            // разовая миграция из старого хранилища
            if let d = ud.data(forKey: "subs") { try? d.write(to: url) } else { try? "[]".write(to: url, atomically: true, encoding: .utf8) }
        }
        let mt = (try? fm.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? nil
        guard let mt = mt, mt > subsMTime, let data = try? Data(contentsOf: url),
              let v = try? JSONDecoder().decode([Sub].self, from: data) else { return }
        subsMTime = mt
        loading = true; subs = v; loading = false
        loadLog()
    }
    func saveSubs() {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let d = try? enc.encode(subs) {
            try? d.write(to: Model.subsURL, options: .atomic)
            subsMTime = (try? FileManager.default.attributesOfItem(atPath: Model.subsURL.path)[.modificationDate] as? Date) ?? Date()
        }
    }

    var upcoming: String {
        guard let s = subs.min(by: { $0.nextCharge < $1.nextCharge }) else { return "" }
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: s.nextCharge).day ?? 0
        let when = days <= 0 ? "сегодня" : days == 1 ? "завтра" : "через \(days) дн."
        return "\(s.name) · \(Int(s.price))\(s.symbol) · \(when)"
    }

    @Published var battery = "—"
    @Published var time = ""
    @Published var track = ""
    @Published var artist = ""
    @Published var playing = false
    @Published var artURL: URL?
    @Published var spotifyRunning = false

    var onChange: (() -> Void)?
    var startW = 0.0, startH = 0.0, startMouse = CGPoint.zero
    private var timer: Timer?

    init() {
        loadSubs(); refresh(); update()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.update() }
    }
    func refresh() { expanded = hover || pinned || resizing }

    func update() {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        time = f.string(from: Date())
        updateSpotify()
        loadSubs()
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
           let first = list.first,
           let d = IOPSGetPowerSourceDescription(info, first)?.takeUnretainedValue() as? [String: Any],
           let cap = d[kIOPSCurrentCapacityKey] as? Int {
            let charging = (d[kIOPSIsChargingKey] as? Bool) == true
            battery = "\(charging ? "⚡︎ " : "")\(cap)%"
        }
    }

    static func osa(_ src: String) -> String? {
        var err: NSDictionary?
        return NSAppleScript(source: src)?.executeAndReturnError(&err).stringValue
    }
    func updateSpotify() {
        spotifyRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty
        guard spotifyRunning else { track = ""; playing = false; return }
        guard expanded || track.isEmpty || playing else { return }
        let src = """
        tell application id "com.spotify.client"
            if player state is stopped then return ""
            return (player state as string) & "|||" & (name of current track) & "|||" & (artist of current track) & "|||" & (artwork url of current track)
        end tell
        """
        DispatchQueue.global().async { [weak self] in
            let p = (Model.osa(src) ?? "").components(separatedBy: "|||")
            DispatchQueue.main.async {
                guard let self = self else { return }
                guard p.count >= 4 else { self.track = ""; self.playing = false; return }
                self.playing = p[0] == "playing"
                self.track = p[1]; self.artist = p[2]
                self.artURL = URL(string: p[3])
            }
        }
    }
    func control(_ cmd: String) {
        DispatchQueue.global().async {
            _ = Model.osa("tell application id \"com.spotify.client\" to \(cmd)")
            DispatchQueue.main.async { self.updateSpotify() }
        }
    }
}

struct NotchShape: Shape {
    var r: CGFloat
    var animatableData: CGFloat { get { r } set { r = newValue } }
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: .zero)
        p.addLine(to: CGPoint(x: rect.maxX, y: 0))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: 0, y: rect.maxY - r), control: CGPoint(x: 0, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct EqualizerView: View {
    let active: Bool
    var body: some View {
        TimelineView(.animation(minimumInterval: 1/30, paused: !active)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(0..<9, id: \.self) { i in
                    let v = active ? (0.5 + 0.5 * sin(t * (3.0 + Double(i) * 0.9) + Double(i) * 1.7)) * (0.55 + 0.45 * sin(t * 1.3 + Double(i))) : 0.08
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Color.green)
                        .frame(width: 4, height: max(3, 22 * CGFloat(abs(v))))
                }
            }
            .frame(height: 24, alignment: .bottom)
        }
    }
}

struct IslandView: View {
    @ObservedObject var m: Model
    let notchW: CGFloat, notchH: CGFloat

    var body: some View {
        let W = m.expanded ? CGFloat(m.width) : notchW
        let H = m.expanded ? CGFloat(m.height) : notchH
        let bw = m.expanded ? W : notchW
        let bh = m.expanded ? H : notchH
        ZStack(alignment: .top) {
            NotchShape(r: m.expanded ? 24 : 10).fill(.black).frame(width: bw, height: bh)
            if m.expanded {
                VStack(spacing: 10) {
                    HStack {
                        if !m.subs.isEmpty {
                            Text(m.upcoming).font(.system(size: 11)).foregroundColor(.gray).lineLimit(1)
                                .frame(maxWidth: 140, alignment: .leading)
                        }
                        Spacer()
                        Button { (NSApp.delegate as? AppDelegate)?.showSettings() } label: {
                            Image(systemName: "gearshape.fill").foregroundColor(.gray)
                        }.buttonStyle(.plain).help("Настройки")
                        Button { m.pinned.toggle() } label: {
                            Image(systemName: m.pinned ? "pin.fill" : "pin")
                                .foregroundColor(m.pinned ? .green : .gray)
                        }.buttonStyle(.plain).help(m.pinned ? "Открепить" : "Закрепить")
                    }.frame(height: notchH).padding(.horizontal, 22)

                    if m.spotifyRunning && !m.track.isEmpty {
                        HStack(spacing: 12) {
                            AsyncImage(url: m.artURL) { $0.resizable() } placeholder: { Color.gray.opacity(0.3) }
                                .frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 8))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.track).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                                Text(m.artist).font(.system(size: 12)).foregroundColor(.gray).lineLimit(1)
                            }.foregroundColor(.white)
                            Spacer()
                            HStack(spacing: 14) {
                                Button { m.control("previous track") } label: { Image(systemName: "backward.fill") }
                                Button { m.control("playpause") } label: { Image(systemName: m.playing ? "pause.fill" : "play.fill") }
                                Button { m.control("next track") } label: { Image(systemName: "forward.fill") }
                            }.buttonStyle(.plain).foregroundColor(.white).font(.system(size: 16))
                        }.padding(.horizontal, 28)
                    }
                    Spacer(minLength: 0)
                    HStack {
                        if m.showBattery { Label(m.battery, systemImage: "battery.100").foregroundColor(.white) }
                        Spacer()
                        if m.showEQ && m.spotifyRunning && !m.track.isEmpty { EqualizerView(active: m.playing) }
                        Spacer()
                        if m.showClock { Text(m.time).font(.system(.title3, design: .monospaced)).foregroundColor(.white) }
                    }.padding(.horizontal, 28).padding(.bottom, 12)
                }
                .frame(width: W, height: H, alignment: .top)
                .clipped()
                .transition(.opacity)

                // ручка изменения размера
                VStack { Spacer(); HStack { Spacer()
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11, weight: .bold)).foregroundColor(.white.opacity(0.8))
                        .padding(10).contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                            .onChanged { _ in
                                let mouse = NSEvent.mouseLocation
                                if !m.resizing {
                                    m.resizing = true
                                    m.startW = m.width; m.startH = m.height
                                    m.startMouse = mouse
                                }
                                m.width = min(800, max(380, m.startW + 2 * (mouse.x - m.startMouse.x)))
                                m.height = min(420, max(160, m.startH + (m.startMouse.y - mouse.y)))
                            }
                            .onEnded { _ in m.resizing = false })
                } }
            }
        }
        .frame(width: W, height: H, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .animation(m.resizing ? nil : .spring(response: 0.35, dampingFraction: 0.75), value: m.expanded)
        .onHover { m.hover = $0 }
        .contextMenu {
            Button(m.pinned ? "Открепить" : "Закрепить") { m.pinned.toggle() }
            Button("Настройки…") { (NSApp.delegate as? AppDelegate)?.showSettings() }
            Divider()
            Button("Выйти") { NSApp.terminate(nil) }
        }
    }
}

final class Draft: ObservableObject {
    @Published var name = ""
    @Published var price = ""
    @Published var currency = "RUB"
    @Published var date = Date()
    @Published var cycle = "month"
}

struct Card<Content: View>: View {
    let title: String
    let content: Content
    init(_ title: String, @ViewBuilder _ content: () -> Content) { self.title = title; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))
    }
}

struct SettingsView: View {
    @ObservedObject var m: Model
    @StateObject var d = Draft()
    var agentSubs: Int { m.subs.filter { $0.source != "вручную" }.count }
    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 14) {
            Card("Состояние") {
                Text("Подписок: \(m.subs.count) (от агентов: \(agentSubs), вручную: \(m.subs.count - agentSubs))")
                Text("Остров: \(Int(m.width))×\(Int(m.height)), \(m.pinned ? "закреплён" : "раскрывается при наведении")")
                Text("Эквалайзер: \(m.showEQ ? "вкл" : "выкл") · Батарея: \(m.showBattery ? "вкл" : "выкл") · Часы: \(m.showClock ? "вкл" : "выкл")")
                Text("Автозапуск: \(SMAppService.mainApp.status == .enabled ? "вкл" : "выкл")")
            }.foregroundColor(.primary)

            Card("Остров") {
                Toggle("Закрепить (всегда раскрыт)", isOn: $m.pinned)
                Toggle("Запускать при входе в систему", isOn: Binding(
                    get: { SMAppService.mainApp.status == .enabled },
                    set: { on in
                        if on { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
                        m.objectWillChange.send()
                    }))
                Toggle("Эквалайзер", isOn: $m.showEQ)
                Toggle("Заряд батареи", isOn: $m.showBattery)
                Toggle("Часы", isOn: $m.showClock)
                HStack { Text("Ширина"); Slider(value: $m.width, in: 380...800); Text("\(Int(m.width))").frame(width: 40) }
                HStack { Text("Высота"); Slider(value: $m.height, in: 160...420); Text("\(Int(m.height))").frame(width: 40) }
                Button("Сбросить размер") { m.width = 440; m.height = 190 }
            }

            Card("Подписки") {
                if m.subs.isEmpty { Text("Пока пусто").foregroundColor(.secondary) }
                ForEach(m.subs.sorted { $0.nextCharge < $1.nextCharge }) { sub in
                    HStack {
                        Text(sub.name).frame(width: 110, alignment: .leading).help(sub.note)
                        Text("\(sub.price, specifier: "%.0f") \(sub.symbol)")
                        Text(sub.cycle == "week" ? "нед" : sub.cycle == "year" ? "год" : "мес").foregroundColor(.secondary)
                        Text(sub.source).font(.caption).padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(sub.source == "вручную" ? Color.gray.opacity(0.25) : Color.green.opacity(0.3)))
                        Spacer()
                        Text(sub.nextCharge, style: .date).foregroundColor(.secondary)
                        Button { m.subs.removeAll { $0.id == sub.id } } label: { Image(systemName: "trash") }.buttonStyle(.plain)
                    }
                }
                if !m.subs.isEmpty {
                    let totals = Dictionary(grouping: m.subs, by: { $0.currency }).map { k, v in
                        "\(Int(v.reduce(0) { $0 + $1.perMonth })) \(v[0].symbol)" }
                    Text("В месяц: " + totals.joined(separator: " + ")).font(.footnote).foregroundColor(.secondary)
                }
                Divider()
                HStack {
                    TextField("Название", text: $d.name).frame(width: 110)
                    TextField("Цена", text: $d.price).frame(width: 60)
                    Picker("", selection: $d.currency) { Text("₽").tag("RUB"); Text("$").tag("USD"); Text("€").tag("EUR") }.frame(width: 60)
                    Picker("", selection: $d.cycle) { Text("мес").tag("month"); Text("год").tag("year"); Text("нед").tag("week") }.frame(width: 70)
                }
                HStack {
                    DatePicker("Следующий платёж", selection: $d.date, displayedComponents: .date)
                    Button("Добавить") {
                        guard !d.name.isEmpty, let p = Double(d.price.replacingOccurrences(of: ",", with: ".")) else { return }
                        m.subs.append(Sub(name: d.name, price: p, currency: d.currency, next: d.date, cycle: d.cycle))
                        d.name = ""; d.price = ""
                    }
                }
            }

            Card("Активность агентов") {
                if m.log.isEmpty { Text("Агенты ещё ничего не меняли").foregroundColor(.secondary) }
                ForEach(Array(m.log.prefix(10).enumerated()), id: \.offset) { _, line in
                    Text(line).font(.system(size: 11, design: .monospaced)).foregroundColor(.secondary)
                }
                HStack {
                    Button("Показать файлы в Finder") { NSWorkspace.shared.activateFileViewerSelecting([Model.subsURL]) }
                    Button("Инструкция для агентов") { NSWorkspace.shared.open(URL(string: "https://github.com/LookForExcuses/mynotch/blob/main/AGENTS.md")!) }
                }
            }
        }
        .padding(20)
        }
        .frame(width: 560, height: 640)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    var panel: NSPanel!
    var settingsWindow: NSWindow?
    let model = Model()
    var screen: NSScreen!
    var small = NSSize.zero

    func rectFor(_ size: NSSize) -> NSRect {
        let f = screen.frame
        return NSRect(x: f.midX - size.width/2, y: f.maxY - size.height, width: size.width, height: size.height)
    }
    func applyFrame() {
        if model.expanded {
            panel.setFrame(rectFor(NSSize(width: model.width, height: model.height)), display: true)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                if !self.model.expanded { self.panel.setFrame(self.rectFor(self.small), display: true) }
            }
        }
    }
    func showSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentRect: .init(x: 0, y: 0, width: 560, height: 640),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Настройки MyNotch"
            model.loadLog()
            w.contentView = NSHostingView(rootView: SettingsView(m: model))
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.setActivationPolicy(.accessory)
        screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main!
        let notchH = max(screen.safeAreaInsets.top, 32)
        var notchW: CGFloat = 200
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea { notchW = r.minX - l.maxX }
        small = NSSize(width: notchW + 4, height: notchH)
        panel = NSPanel(contentRect: rectFor(small), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar + 1
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = NSHostingView(rootView: IslandView(m: model, notchW: notchW, notchH: notchH))
        model.onChange = { [weak self] in self?.applyFrame() }
        applyFrame()
        panel.orderFrontRegardless()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
