import Foundation
import AppKit
import Darwin

// MARK: - 1. Background AI Agent Status (Claude Code, Codex CLI, Gemini CLI)

public enum AgentRunState: String, Codable, Equatable {
    case idle
    case working
    case waiting
    case done

    public var badgeTitle: String {
        switch self {
        case .idle: return "свободен"
        case .working: return "работает"
        case .waiting: return "ждёт ответа"
        case .done: return "готово"
        }
    }

    public var isAttentionState: Bool {
        self == .waiting || self == .done
    }
}

public struct LiveAgentStatus: Codable, Equatable, Identifiable {
    public var id: String { agentName.lowercased() }
    public var agentName: String
    public var state: AgentRunState
    public var task: String
    public var previousStep: String
    public var nextHint: String
    public var updatedAt: Date
    public var tokensUsed: Int?
    public var estimatedCostUSD: Double?
    public var startedAt: Date?

    public init(
        agentName: String,
        state: AgentRunState,
        task: String = "",
        previousStep: String = "",
        nextHint: String = "",
        updatedAt: Date = Date(),
        tokensUsed: Int? = nil,
        estimatedCostUSD: Double? = nil,
        startedAt: Date? = nil
    ) {
        self.agentName = agentName
        self.state = state
        self.task = task
        self.previousStep = previousStep
        self.nextHint = nextHint
        self.updatedAt = updatedAt
        self.tokensUsed = tokensUsed
        self.estimatedCostUSD = estimatedCostUSD
        self.startedAt = startedAt
    }

    public var chipLabel: String {
        if task.isEmpty {
            return "\(agentName): \(state.badgeTitle)"
        }
        let shortTask = task.count > 22 ? (String(task.prefix(21)) + "…") : task
        return "\(agentName) · \(shortTask)"
    }

    public static func formatCompactTokens(_ tokens: Int) -> String {
        if tokens >= 1_000_000 {
            return String(format: "%.1fM tok", Double(tokens) / 1_000_000.0)
        }
        if tokens >= 1_000 {
            return String(format: "%.1fK tok", Double(tokens) / 1_000.0)
        }
        return "\(tokens) tok"
    }

    public func liveMetricsBadge(now: Date = Date()) -> String? {
        var parts: [String] = []
        if let tok = tokensUsed, tok > 0 {
            parts.append(Self.formatCompactTokens(tok))
        }
        if let cost = estimatedCostUSD, cost >= 0.01 {
            parts.append(String(format: "$%.2f", cost))
        }
        if let start = startedAt {
            let secs = max(1, Int(now.timeIntervalSince(start)))
            if secs < 60 {
                parts.append("\(secs)с")
            } else {
                parts.append("\(secs / 60)м")
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

public final class AgentStatusService: ObservableObject {
    public static let shared = AgentStatusService()

    @Published public var activeAgents: [LiveAgentStatus] = []

    public let statusURL: URL
    public var onAttentionTransition: ((LiveAgentStatus) -> Void)?

    private var previousStates: [String: AgentRunState] = [:]
    private var previousTasks: [String: String] = [:]
    private var rollingPreviousSteps: [String: String] = [:]
    private var lastAutoScanAt: Date = .distantPast
    private var sawRecentLogActivity: [String: Date] = [:]

    public static let defaultStatusURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".mynotch/agent_status.json")

    public init(statusURL: URL = AgentStatusService.defaultStatusURL) {
        self.statusURL = statusURL
    }

    public func poll(now: Date = Date()) {
        var combined: [String: LiveAgentStatus] = [:]

        // 1. Явные статусы из CLI (`mynotch-sub agent set ...`), актуальные 20 минут
        if let data = try? Data(contentsOf: statusURL),
           let rawArr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            let parsed = Self.parseAgentStatusJSONArray(rawArr, now: now)
            for item in parsed where item.state != .idle {
                combined[item.id] = item
            }
        }

        // 2. Автодетектор свежих сессий Claude Code, Codex CLI и Antigravity на диске (раз в 5 сек)
        if now.timeIntervalSince(lastAutoScanAt) >= 5.0 {
            lastAutoScanAt = now
            let home = FileManager.default.homeDirectoryForCurrentUser
            let claudeDir = home.appendingPathComponent(".claude/projects")
            let codexDir = home.appendingPathComponent(".codex/sessions")
            let agyDir = home.appendingPathComponent(".gemini/antigravity/brain")

            for (name, dir) in [("Claude Code", claudeDir), ("Codex", codexDir), ("Antigravity", agyDir)] {
                let key = name.lowercased()
                guard combined[key] == nil else { continue }
                if let match = Self.freshestJSONLFile(in: dir, withinSeconds: 120, now: now) {
                    let freshest = match.modDate
                    let age = now.timeIntervalSince(freshest)
                    let metrics = Self.parseSessionMetricsFromJSONL(at: match.url)
                    if age <= 16 {
                        sawRecentLogActivity[key] = now
                        combined[key] = LiveAgentStatus(
                            agentName: name,
                            state: .working,
                            task: "Выполняет шаг в активной сессии",
                            previousStep: rollingPreviousSteps[key] ?? "Сессия подключена к воркспейсу",
                            nextHint: "Обновлено только что",
                            updatedAt: freshest,
                            tokensUsed: metrics.tokens,
                            estimatedCostUSD: metrics.costUSD,
                            startedAt: metrics.startedAt
                        )
                    } else if age <= 85, sawRecentLogActivity[key] != nil {
                        combined[key] = LiveAgentStatus(
                            agentName: name,
                            state: .waiting,
                            task: "Ожидает подтверждения или следующего запроса",
                            previousStep: rollingPreviousSteps[key] ?? "Завершён предыдущий шаг",
                            nextHint: "Клик: перейти в окно IDE / терминала",
                            updatedAt: freshest,
                            tokensUsed: metrics.tokens,
                            estimatedCostUSD: metrics.costUSD,
                            startedAt: metrics.startedAt
                        )
                    }
                }
            }
        } else {
            for existing in activeAgents where combined[existing.id] == nil {
                if now.timeIntervalSince(existing.updatedAt) <= 85 {
                    combined[existing.id] = existing
                }
            }
        }

        let sorted = combined.values.sorted { a, b in
            if a.state.isAttentionState != b.state.isAttentionState {
                return a.state.isAttentionState
            }
            return a.updatedAt > b.updatedAt
        }

        var enriched: [LiveAgentStatus] = []
        for var item in sorted {
            if let oldTask = previousTasks[item.id], !oldTask.isEmpty, oldTask != item.task {
                rollingPreviousSteps[item.id] = oldTask
            }
            if item.previousStep.isEmpty, let prevStep = rollingPreviousSteps[item.id] {
                item.previousStep = prevStep
            }
            previousTasks[item.id] = item.task

            let prev = previousStates[item.id]
            if item.state.isAttentionState && prev != item.state {
                onAttentionTransition?(item)
            }
            previousStates[item.id] = item.state
            enriched.append(item)
        }

        if enriched != activeAgents {
            activeAgents = enriched
        }
    }

    /// Активирует окно IDE или терминала, где запущен выбранный агент (Antigravity, Cursor, Ghostty, Warp, iTerm2, Terminal).
    @discardableResult
    public func focusHostApplication(for agentName: String) -> Bool {
        let lower = agentName.lowercased()
        var preferredBundles: [String] = []
        if lower.contains("antigravity") {
            preferredBundles = ["com.google.antigravity", "com.todesktop.230313mzl4w4u92", "com.microsoft.VSCode"]
        } else if lower.contains("cursor") {
            preferredBundles = ["com.todesktop.230313mzl4w4u92", "com.microsoft.VSCode"]
        } else {
            preferredBundles = [
                "com.mitchellh.ghostty",
                "dev.warp.Warp-Stable",
                "com.googlecode.iterm2",
                "com.apple.Terminal",
                "com.todesktop.230313mzl4w4u92",
            ]
        }
        let running = NSWorkspace.shared.runningApplications
        for bid in preferredBundles {
            if let app = running.first(where: { $0.bundleIdentifier == bid }) {
                return app.activate(options: [.activateIgnoringOtherApps])
            }
        }
        if let byName = running.first(where: {
            let n = ($0.localizedName ?? "").lowercased()
            return n.contains("antigravity") || n.contains("cursor") || n.contains("iterm") || n.contains("terminal") || n.contains("warp") || n.contains("ghostty")
        }) {
            return byName.activate(options: [.activateIgnoringOtherApps])
        }
        return false
    }

    public func dismiss(id: String) {
        activeAgents.removeAll { $0.id == id }
        if let data = try? Data(contentsOf: statusURL),
           var arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            arr.removeAll { (($0["agent"] as? String) ?? "").lowercased() == id }
            if let out = try? JSONSerialization.data(withJSONObject: arr, options: [.prettyPrinted]) {
                try? out.write(to: statusURL, options: .atomic)
            }
        }
    }

    public static func parseAgentStatusJSONArray(_ arr: [[String: Any]], now: Date = Date(), maxAge: TimeInterval = 1200) -> [LiveAgentStatus] {
        let iso = ISO8601DateFormatter()
        var out: [LiveAgentStatus] = []
        for d in arr {
            guard let name = d["agent"] as? String, !name.isEmpty,
                  let stRaw = d["state"] as? String,
                  let st = AgentRunState(rawValue: stRaw.lowercased()) else { continue }
            let task = (d["task"] as? String) ?? ""
            let prevStep: String = {
                if let explicitPrev = d["prev"] as? String, !explicitPrev.isEmpty { return explicitPrev }
                if let steps = d["steps"] as? [String], steps.count >= 2 { return steps[steps.count - 2] }
                return ""
            }()
            let nextHint = (d["next"] as? String) ?? ""
            var ts = now
            if let atStr = d["at"] as? String, let parsedDate = iso.date(from: atStr) {
                ts = parsedDate
            } else if let unix = (d["unix"] as? NSNumber)?.doubleValue {
                ts = Date(timeIntervalSince1970: unix)
            }
            let tok = (d["tokens"] as? NSNumber)?.intValue
            let cost = (d["cost_usd"] as? NSNumber)?.doubleValue
            let startedAt: Date? = {
                if let sStr = d["started_at"] as? String { return iso.date(from: sStr) }
                if let sUnix = (d["started_unix"] as? NSNumber)?.doubleValue { return Date(timeIntervalSince1970: sUnix) }
                return nil
            }()
            if now.timeIntervalSince(ts) <= maxAge {
                out.append(LiveAgentStatus(
                    agentName: name,
                    state: st,
                    task: task,
                    previousStep: prevStep,
                    nextHint: nextHint,
                    updatedAt: ts,
                    tokensUsed: tok,
                    estimatedCostUSD: cost,
                    startedAt: startedAt
                ))
            }
        }
        return out
    }

    public struct SessionJSONLMetrics: Equatable {
        public let tokens: Int?
        public let costUSD: Double?
        public let startedAt: Date?
    }

    /// Извлекает суммарные токены и время старта из JSONL-лога сессии Claude Code / Codex CLI / Antigravity.
    public static func parseSessionMetricsFromJSONL(at url: URL) -> SessionJSONLMetrics {
        guard let text = try? String(contentsOf: url, encoding: .utf8), !text.isEmpty else {
            return SessionJSONLMetrics(tokens: nil, costUSD: nil, startedAt: nil)
        }
        let iso = ISO8601DateFormatter()
        let lines = text.split(separator: "\n")
        var startedAt: Date?
        if let first = lines.first,
           let obj = try? JSONSerialization.jsonObject(with: Data(first.utf8)) as? [String: Any],
           let tsStr = obj["timestamp"] as? String {
            startedAt = iso.date(from: tsStr)
        }

        var totalTokens = 0
        var totalCost = 0.0
        for line in lines.suffix(120) {
            guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
            if let cost = (obj["costUSD"] as? NSNumber)?.doubleValue {
                totalCost += cost
            }
            if let usage = (obj["usage"] as? [String: Any])
                ?? ((obj["message"] as? [String: Any])?["usage"] as? [String: Any])
                ?? ((obj["payload"] as? [String: Any])?["usage"] as? [String: Any]) {
                let input = (usage["input_tokens"] as? NSNumber)?.intValue ?? 0
                let output = (usage["output_tokens"] as? NSNumber)?.intValue ?? 0
                let cacheRead = (usage["cache_read_input_tokens"] as? NSNumber)?.intValue ?? 0
                let totalField = (usage["total_tokens"] as? NSNumber)?.intValue ?? 0
                let stepTokens = totalField > 0 ? totalField : (input + output + cacheRead)
                totalTokens += stepTokens
            }
        }

        return SessionJSONLMetrics(
            tokens: totalTokens > 0 ? totalTokens : nil,
            costUSD: totalCost >= 0.01 ? totalCost : nil,
            startedAt: startedAt
        )
    }

    private static func freshestJSONLFile(in dir: URL, withinSeconds: TimeInterval, now: Date) -> (url: URL, modDate: Date)? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: dir.path),
              let enumerator = fm.enumerator(
                at: dir,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
              ) else {
            return nil
        }
        var best: (URL, Date)?
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
            guard let mt = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { continue }
            if now.timeIntervalSince(mt) <= withinSeconds {
                if best == nil || mt > best!.1 {
                    best = (url, mt)
                }
            }
        }
        return best
    }
}

// MARK: - 2. Localhost Dev Servers Scanner & 1-Click Open / Stop

public struct LocalServerPort: Identifiable, Equatable {
    public var id: Int { port }
    public let port: Int
    public let pid: Int32
    public let processName: String
    public let appName: String
    public let appBundlePath: String?
    public let iconSourcePath: String?
    public let executablePath: String?
    public let workingDirectory: String?

    public init(
        port: Int,
        pid: Int32,
        processName: String,
        appName: String = "",
        appBundlePath: String? = nil,
        iconSourcePath: String? = nil,
        executablePath: String? = nil,
        workingDirectory: String? = nil
    ) {
        self.port = port
        self.pid = pid
        self.processName = processName
        self.appName = appName
        self.appBundlePath = appBundlePath
        self.iconSourcePath = iconSourcePath
        self.executablePath = executablePath
        self.workingDirectory = workingDirectory
    }

    public var portString: String { String(port) }
    public var portBadgeText: String { ":" + String(port) }
    public var localhostURLString: String { "http://localhost:" + String(port) }

    public var url: URL { URL(string: localhostURLString)! }

    public var displayName: String {
        let trimmed = appName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? processName : trimmed
    }

    public var compactDisplayName: String {
        let name = displayName
        return name.count > 16 ? (String(name.prefix(15)) + "…") : name
    }

    public var chipText: String { "\(displayName) · \(portBadgeText)" }
}

public final class LocalServersService: ObservableObject {
    public static let shared = LocalServersService()

    @Published public var servers: [LocalServerPort] = []
    private var timer: Timer?
    private var iconCache: [String: NSImage] = [:]

    private static let allowedRuntimePrefixes: [String] = [
        "node", "bun", "deno", "python", "uvicorn", "gunicorn",
        "vite", "next", "ruby", "go", "cargo", "php", "java",
        "dotnet", "caddy", "hugo", "astro", "webpack", "esbuild",
    ]

    private static let ignoredSystemPrefixes: [String] = [
        "controlce", "rapportd", "airplay", "mdns", "spotify",
        "antigravi", "language_", "code", "cursor", "chrome",
        "safari", "firefox", "webkit", "figma", "slack", "telegram",
        "discord", "raycast", "docker", "orbstack", "postgres", "redis", "mysqld",
    ]

    public init() {}

    public func start() {
        stop()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 8, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        servers = []
    }

    public func refresh() {
        DispatchQueue.global(qos: .utility).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
            p.arguments = ["-nP", "-iTCP", "-sTCP:LISTEN", "-F", "pcn"]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = Pipe()
            var raw = ""
            do {
                try p.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                raw = String(data: data, encoding: .utf8) ?? ""
            } catch {
                raw = ""
            }
            let parsed = Self.parseLsofOutput(raw).map { Self.enrichWithKernelMetadata($0) }
            DispatchQueue.main.async {
                if self.servers != parsed {
                    self.servers = parsed
                }
            }
        }
    }

    /// Возвращает реальную macOS-иконку приложения или бинарника процесса (с кэшированием).
    public func icon(for srv: LocalServerPort) -> NSImage? {
        if let path = srv.iconSourcePath, !path.isEmpty {
            if let cached = iconCache[path] {
                return cached
            }
            if FileManager.default.fileExists(atPath: path) {
                let img = NSWorkspace.shared.icon(forFile: path)
                img.size = NSSize(width: 32, height: 32)
                iconCache[path] = img
                return img
            }
        }
        if srv.pid > 0, let runningIcon = NSRunningApplication(processIdentifier: srv.pid)?.icon {
            return runningIcon
        }
        return nil
    }

    public func openInBrowser(_ srv: LocalServerPort) {
        NSWorkspace.shared.open(srv.url)
    }

    public func activateApplication(_ srv: LocalServerPort) {
        if let bundlePath = srv.appBundlePath, FileManager.default.fileExists(atPath: bundlePath) {
            NSWorkspace.shared.open(URL(fileURLWithPath: bundlePath))
            return
        }
        NSRunningApplication(processIdentifier: srv.pid)?.activate()
    }

    public func copyServerURL(_ srv: LocalServerPort) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(srv.url.absoluteString, forType: .string)
    }

    public func stopServer(_ srv: LocalServerPort) {
        _ = kill(srv.pid, SIGTERM)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            self?.refresh()
        }
    }

    // MARK: - Kernel PID Inspection & App/Icon Metadata Resolution

    /// Находит внешний `.app`-бандл по пути исполняемого файла (даже для вложенных Helper.app внутри Contents/Frameworks).
    public static func extractOutermostAppBundlePath(from executablePath: String) -> String? {
        let trimmed = executablePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let range = trimmed.range(of: ".app/") {
            return String(trimmed[..<range.upperBound].dropLast())
        }
        if trimmed.hasSuffix(".app") {
            return trimmed
        }
        return nil
    }

    public static func isMeaningfulProjectDirectory(_ cwd: String?, homeDirectory: String = NSHomeDirectory()) -> Bool {
        guard let raw = cwd?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return false
        }
        let clean = (raw.count > 1 && raw.hasSuffix("/")) ? String(raw.dropLast()) : raw
        let cleanHome = (homeDirectory.count > 1 && homeDirectory.hasSuffix("/")) ? String(homeDirectory.dropLast()) : homeDirectory
        let systemRoots: Set<String> = ["/", "/tmp", "/private/tmp", "/var", "/private/var", "/usr", "/bin", "/sbin", "/etc", "/Applications", "/System"]
        if systemRoots.contains(clean) || clean == cleanHome {
            return false
        }
        return URL(fileURLWithPath: clean).lastPathComponent.count >= 2
    }

    public static func friendlyRuntimeLabel(rawCommand: String, executablePath: String?, directoryFiles: Set<String>) -> String? {
        let execBase = executablePath.map { URL(fileURLWithPath: $0).lastPathComponent.lowercased() } ?? ""
        let cmdLower = rawCommand.lowercased()
        let token = !execBase.isEmpty && allowedRuntimePrefixes.contains(where: { execBase.hasPrefix($0) }) ? execBase : cmdLower

        guard allowedRuntimePrefixes.contains(where: { token.hasPrefix($0) }) else {
            return nil
        }

        if !directoryFiles.isDisjoint(with: ["next.config.js", "next.config.mjs", "next.config.ts", "next.config.cjs", ".next"]) || token.hasPrefix("next") {
            return "Next.js"
        }
        if !directoryFiles.isDisjoint(with: ["vite.config.ts", "vite.config.js", "vite.config.mjs", "vite.config.mts"]) || token.hasPrefix("vite") {
            return "Vite"
        }
        if !directoryFiles.isDisjoint(with: ["astro.config.mjs", "astro.config.ts", "astro.config.js"]) || token.hasPrefix("astro") {
            return "Astro"
        }
        if !directoryFiles.isDisjoint(with: ["nuxt.config.ts", "nuxt.config.js"]) {
            return "Nuxt"
        }
        if directoryFiles.contains("svelte.config.js") {
            return "SvelteKit"
        }

        if token.hasPrefix("node") { return "Node.js" }
        if token.hasPrefix("bun") { return "Bun" }
        if token.hasPrefix("deno") { return "Deno" }
        if token.hasPrefix("uvicorn") || token.hasPrefix("gunicorn") { return "FastAPI" }
        if token.hasPrefix("python") { return "Python" }
        if token.hasPrefix("ruby") { return "Ruby" }
        if token.hasPrefix("go") { return "Go" }
        if token.hasPrefix("cargo") { return "Rust" }
        if token.hasPrefix("php") { return "PHP" }
        if token.hasPrefix("java") { return "Java" }
        if token.hasPrefix("dotnet") { return ".NET" }
        if token.hasPrefix("caddy") { return "Caddy" }
        if token.hasPrefix("hugo") { return "Hugo" }
        if token.hasPrefix("webpack") { return "Webpack" }
        if token.hasPrefix("esbuild") { return "esbuild" }
        return nil
    }

    public static func readAppDisplayName(at bundlePath: String) -> String? {
        if let bundle = Bundle(path: bundlePath) {
            if let display = (bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String)
                ?? (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String),
               !display.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return display.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let name = (bundle.localizedInfoDictionary?["CFBundleName"] as? String)
                ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String),
               !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return name.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        let fallback = URL(fileURLWithPath: bundlePath).deletingPathExtension().lastPathComponent
        return fallback.isEmpty ? nil : fallback
    }

    /// Чистая детерминированная функция определения имени приложения/проекта и пути к иконке (покрыта автотестами).
    public static func resolveDisplayMetadata(
        rawCommand: String,
        executablePath: String?,
        workingDirectory: String?,
        ancestorAppBundlePaths: [String] = [],
        homeDirectory: String = NSHomeDirectory(),
        bundleNameLookup: (String) -> String? = { readAppDisplayName(at: $0) },
        directoryFilesLookup: (String) -> Set<String> = { dir in
            let list = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
            return Set(list)
        }
    ) -> (appName: String, appBundlePath: String?, iconSourcePath: String?) {
        // 1. Сам процесс находится внутри macOS .app-бандла (например, Dolphin Anty.app на :3001)
        if let exec = executablePath, let directApp = extractOutermostAppBundlePath(from: exec) {
            let name = bundleNameLookup(directApp)
                ?? URL(fileURLWithPath: directApp).deletingPathExtension().lastPathComponent
            return (name, directApp, directApp)
        }

        // 2. Известный CLI dev-сервер (node, python, bun, vite, next, go, cargo...)
        let dirFiles: Set<String> = isMeaningfulProjectDirectory(workingDirectory, homeDirectory: homeDirectory)
            ? directoryFilesLookup(workingDirectory!)
            : []
        if let runtime = friendlyRuntimeLabel(rawCommand: rawCommand, executablePath: executablePath, directoryFiles: dirFiles) {
            let hostApp = ancestorAppBundlePaths.first
            var label = runtime
            if isMeaningfulProjectDirectory(workingDirectory, homeDirectory: homeDirectory),
               let cwd = workingDirectory {
                let project = URL(fileURLWithPath: cwd).lastPathComponent
                if !project.isEmpty, project.lowercased() != runtime.lowercased() {
                    let shortRuntime = (runtime == "Node.js") ? "Node" : runtime
                    label = "\(shortRuntime) · \(project)"
                }
            }
            return (label, hostApp, hostApp ?? executablePath)
        }

        // 3. Внешний дочерний бинарник macOS-приложения вне .app/ (например, ~/Library/Application Support/dolphin_anty/...)
        if let parentApp = ancestorAppBundlePaths.first {
            let name = bundleNameLookup(parentApp)
                ?? URL(fileURLWithPath: parentApp).deletingPathExtension().lastPathComponent
            return (name, parentApp, parentApp)
        }

        // 4. Обычный системный/пользовательский бинарник: берём полное имя исполняемого файла без обрезки lsof до 9 символов
        if let exec = executablePath, !exec.isEmpty {
            let base = URL(fileURLWithPath: exec).lastPathComponent
            if !base.isEmpty {
                return (base, nil, exec)
            }
        }
        return (rawCommand, nil, nil)
    }

    public static func kernelExecutablePath(pid: Int32) -> String? {
        guard pid > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let len = proc_pidpath(pid, &buf, UInt32(buf.count))
        guard len > 0 else { return nil }
        return String(cString: buf)
    }

    public static func kernelWorkingDirectory(pid: Int32) -> String? {
        guard pid > 0 else { return nil }
        var vnode = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.stride)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &vnode, size) == size else {
            return nil
        }
        let path = withUnsafePointer(to: &vnode.pvi_cdir.vip_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
        }
        return path.isEmpty ? nil : path
    }

    public static func kernelParentPID(pid: Int32) -> Int32? {
        guard pid > 1 else { return nil }
        var bsd = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, size) == size else {
            return nil
        }
        let ppid = Int32(bsd.pbi_ppid)
        return ppid > 0 ? ppid : nil
    }

    public static func enrichWithKernelMetadata(_ item: LocalServerPort) -> LocalServerPort {
        guard item.pid > 0 else { return item }
        let execPath = kernelExecutablePath(pid: item.pid)
        let cwd = kernelWorkingDirectory(pid: item.pid)

        var ancestors: [String] = []
        var visited: Set<Int32> = [item.pid]
        var cur = item.pid
        for _ in 0..<8 {
            guard let ppid = kernelParentPID(pid: cur), ppid > 1, !visited.contains(ppid) else {
                break
            }
            visited.insert(ppid)
            if let pExec = kernelExecutablePath(pid: ppid),
               let appPath = extractOutermostAppBundlePath(from: pExec),
               !ancestors.contains(appPath) {
                ancestors.append(appPath)
            }
            cur = ppid
        }

        var resolved = resolveDisplayMetadata(
            rawCommand: item.processName,
            executablePath: execPath,
            workingDirectory: cwd,
            ancestorAppBundlePaths: ancestors
        )

        if resolved.appBundlePath == nil,
           let running = NSRunningApplication(processIdentifier: item.pid) {
            if let locName = running.localizedName, !locName.isEmpty, resolved.appName == item.processName {
                resolved.appName = locName
            }
            if let bURL = running.bundleURL {
                resolved.appBundlePath = bURL.path
                if resolved.iconSourcePath == nil {
                    resolved.iconSourcePath = bURL.path
                }
            }
        }

        return LocalServerPort(
            port: item.port,
            pid: item.pid,
            processName: item.processName,
            appName: resolved.appName,
            appBundlePath: resolved.appBundlePath,
            iconSourcePath: resolved.iconSourcePath,
            executablePath: execPath,
            workingDirectory: cwd
        )
    }

    /// Чистый парсер вывода `lsof -nP -iTCP -sTCP:LISTEN -F pcn` (покрыт автотестами).
    public static func parseLsofOutput(_ text: String) -> [LocalServerPort] {
        var curPID: Int32 = 0
        var curCmd: String = ""
        var byPort: [Int: LocalServerPort] = [:]

        for rawLine in text.split(separator: "\n") {
            guard let prefix = rawLine.first else { continue }
            let val = String(rawLine.dropFirst())
            switch prefix {
            case "p":
                curPID = Int32(val) ?? 0
            case "c":
                curCmd = val.replacingOccurrences(of: "\\x20", with: " ").trimmingCharacters(in: .whitespaces)
            case "n":
                // Формат: *:3000 или 127.0.0.1:5173 или [::1]:8000
                guard curPID > 0, !curCmd.isEmpty,
                      let colonIdx = val.lastIndex(of: ":"),
                      let port = Int(val[val.index(after: colonIdx)...]),
                      port >= 1024, port <= 65535 else { continue }

                let lowerCmd = curCmd.lowercased()
                if ignoredSystemPrefixes.contains(where: { lowerCmd.hasPrefix($0) }) {
                    continue
                }
                let isKnownRuntime = allowedRuntimePrefixes.contains(where: { lowerCmd.hasPrefix($0) })
                let isCommonWebPort = (3000...3999).contains(port)
                    || (4000...4399).contains(port)
                    || (5000...5999).contains(port)
                    || (8000...8899).contains(port)

                guard isKnownRuntime || isCommonWebPort else { continue }
                if byPort[port] == nil {
                    byPort[port] = LocalServerPort(port: port, pid: curPID, processName: curCmd)
                }
            default:
                break
            }
        }

        return byPort.values.sorted { $0.port < $1.port }
    }
}
