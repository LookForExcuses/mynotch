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
    private let scanQueue = DispatchQueue(label: "io.github.lookforexcuses.mynotch.agent-poll", qos: .utility)
    private var isAsyncScanRunning = false
    private var cachedAutoStatuses: [String: LiveAgentStatus] = [:]
    private var explicitStatusMTime: Date = .distantPast
    private var cachedExplicitStatuses: [String: LiveAgentStatus] = [:]

    public static let defaultStatusURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".mynotch/agent_status.json")

    public init(statusURL: URL = AgentStatusService.defaultStatusURL) {
        self.statusURL = statusURL
    }

    public func poll(now: Date = Date()) {
        // 1. Явные статусы из CLI (`mynotch-sub agent set ...`) перечитываем только при изменении файла
        let fm = FileManager.default
        if let mt = (try? fm.attributesOfItem(atPath: statusURL.path)[.modificationDate] as? Date) {
            if mt > explicitStatusMTime {
                explicitStatusMTime = mt
                if let data = try? Data(contentsOf: statusURL),
                   let rawArr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                    var parsedMap: [String: LiveAgentStatus] = [:]
                    for item in Self.parseAgentStatusJSONArray(rawArr, now: now) where item.state != .idle {
                        parsedMap[item.id] = item
                    }
                    cachedExplicitStatuses = parsedMap
                }
            }
        } else if !cachedExplicitStatuses.isEmpty {
            explicitStatusMTime = .distantPast
            cachedExplicitStatuses = [:]
        }

        // 2. Автодетектор Claude Code, Codex CLI и Antigravity на фоновой очереди (раз в 4 сек, никогда не блокирует UI)
        if now.timeIntervalSince(lastAutoScanAt) >= 4.0 && !isAsyncScanRunning {
            lastAutoScanAt = now
            isAsyncScanRunning = true
            let prevStepsSnapshot = rollingPreviousSteps
            let recentSnapshot = sawRecentLogActivity
            scanQueue.async { [weak self] in
                guard let self = self else { return }
                let scanNow = Date()
                let discovered = Self.scanLocalAgentSessions(
                    now: scanNow,
                    previousSteps: prevStepsSnapshot,
                    recentActivity: recentSnapshot
                )
                DispatchQueue.main.async {
                    self.isAsyncScanRunning = false
                    self.cachedAutoStatuses = discovered.statuses
                    for key in discovered.activeKeys {
                        self.sawRecentLogActivity[key] = scanNow
                    }
                    self.applyCombinedStatuses(now: scanNow)
                }
            }
        } else {
            applyCombinedStatuses(now: now)
        }
    }

    private func applyCombinedStatuses(now: Date) {
        var combined: [String: LiveAgentStatus] = [:]
        for (id, item) in cachedExplicitStatuses where now.timeIntervalSince(item.updatedAt) <= 1200 {
            combined[id] = item
        }
        for (id, item) in cachedAutoStatuses where combined[id] == nil && now.timeIntervalSince(item.updatedAt) <= 90 {
            combined[id] = item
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

    public static func scanLocalAgentSessions(
        now: Date = Date(),
        homeDir: URL = FileManager.default.homeDirectoryForCurrentUser,
        previousSteps: [String: String] = [:],
        recentActivity: [String: Date] = [:]
    ) -> (statuses: [String: LiveAgentStatus], activeKeys: [String]) {
        let claudeDir = homeDir.appendingPathComponent(".claude/projects")
        let codexDir = homeDir.appendingPathComponent(".codex/sessions")
        let agyBrainDir = homeDir.appendingPathComponent(".gemini/antigravity/brain")

        var out: [String: LiveAgentStatus] = [:]
        var activeKeys: [String] = []

        for (name, dir, isAgy) in [
            ("Claude Code", claudeDir, false),
            ("Codex", codexDir, false),
            ("Antigravity", agyBrainDir, true),
        ] {
            let key = name.lowercased()
            let match: (url: URL, modDate: Date)? = isAgy
                ? Self.freshestAntigravityTranscript(in: dir, withinSeconds: 120, now: now)
                : Self.freshestJSONLFileFast(in: dir, withinSeconds: 120, now: now)

            guard let match = match else { continue }
            let freshest = match.modDate
            let age = now.timeIntervalSince(freshest)
            let metrics = Self.parseSessionMetricsFromJSONL(at: match.url)
            let liveTask = metrics.lastStepSummary ?? "Выполняет шаг в активной сессии"

            if age <= 20 || (isAgy && metrics.isInProgress) {
                activeKeys.append(key)
                out[key] = LiveAgentStatus(
                    agentName: name,
                    state: .working,
                    task: liveTask,
                    previousStep: previousSteps[key] ?? "Сессия подключена к воркспейсу",
                    nextHint: "Обновлено только что",
                    updatedAt: freshest,
                    tokensUsed: metrics.tokens,
                    estimatedCostUSD: metrics.costUSD,
                    startedAt: metrics.startedAt
                )
            } else if age <= 85, (recentActivity[key] != nil || isAgy) {
                out[key] = LiveAgentStatus(
                    agentName: name,
                    state: .waiting,
                    task: metrics.lastStepSummary ?? "Ожидает подтверждения или следующего запроса",
                    previousStep: previousSteps[key] ?? "Завершён предыдущий шаг",
                    nextHint: "Клик «В IDE» переключает в \(name)",
                    updatedAt: freshest,
                    tokensUsed: metrics.tokens,
                    estimatedCostUSD: metrics.costUSD,
                    startedAt: metrics.startedAt
                )
            }
        }
        return (out, activeKeys)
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
        public let lastStepSummary: String?
        public let isInProgress: Bool

        public init(
            tokens: Int?,
            costUSD: Double?,
            startedAt: Date?,
            lastStepSummary: String? = nil,
            isInProgress: Bool = false
        ) {
            self.tokens = tokens
            self.costUSD = costUSD
            self.startedAt = startedAt
            self.lastStepSummary = lastStepSummary
            self.isInProgress = isInProgress
        }
    }

    private static func readHeadAndTailLines(at url: URL) -> (firstLine: Substring?, tailLines: [Substring]) {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return (nil, []) }
        defer { try? fh.close() }
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? UInt64) ?? 0
        if fileSize <= 256_000 {
            let full = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            let lines = full.split(separator: "\n")
            return (lines.first, Array(lines.suffix(120)))
        }

        let headData = (try? fh.read(upToCount: 4096)) ?? Data()
        let firstLine = String(data: headData, encoding: .utf8)?.split(separator: "\n").first

        let tailOffset = fileSize - 131_072
        try? fh.seek(toOffset: tailOffset)
        let tailData = (try? fh.readToEnd()) ?? Data()
        let tailStr = String(data: tailData, encoding: .utf8) ?? ""
        var tailLines = tailStr.split(separator: "\n")
        if tailLines.count > 1 {
            tailLines.removeFirst() // первая строка может быть обрезана по границе байтов
        }
        return (firstLine, Array(tailLines.suffix(120)))
    }

    /// Извлекает суммарные токены, длительность и последний шаг из JSONL-лога Claude Code, Codex CLI или Antigravity.
    public static func parseSessionMetricsFromJSONL(at url: URL) -> SessionJSONLMetrics {
        let (firstLine, tailLines) = readHeadAndTailLines(at: url)
        guard !tailLines.isEmpty || firstLine != nil else {
            return SessionJSONLMetrics(tokens: nil, costUSD: nil, startedAt: nil)
        }
        let iso = ISO8601DateFormatter()
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        func parseISODate(_ str: String?) -> Date? {
            guard let str = str, !str.isEmpty else { return nil }
            return iso.date(from: str) ?? isoFrac.date(from: str)
        }

        var startedAt: Date?
        if let first = firstLine,
           let obj = try? JSONSerialization.jsonObject(with: Data(first.utf8)) as? [String: Any] {
            startedAt = parseISODate((obj["timestamp"] as? String) ?? (obj["created_at"] as? String))
        }

        var totalTokens = 0
        var totalCost = 0.0
        var lastStepSummary: String?
        var isInProgress = false

        for line in tailLines {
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
            } else if obj["input_tokens"] != nil || obj["output_tokens"] != nil || obj["cache_read_tokens"] != nil {
                // Формат Antigravity transcript.jsonl (поля токенов на верхнем уровне)
                let input = (obj["input_tokens"] as? NSNumber)?.intValue ?? 0
                let output = (obj["output_tokens"] as? NSNumber)?.intValue ?? 0
                let cacheRead = (obj["cache_read_tokens"] as? NSNumber)?.intValue ?? 0
                totalTokens += (input + output + cacheRead)
            }

            if let tCalls = obj["tool_calls"] as? [[String: Any]], let lastTool = tCalls.last,
               let toolName = lastTool["name"] as? String, !toolName.isEmpty {
                lastStepSummary = "Инструмент: \(toolName)"
            } else if let typ = obj["type"] as? String, typ == "PLANNER_RESPONSE" {
                lastStepSummary = "Генерирует решение"
            }

            if let status = (obj["status"] as? String)?.uppercased() {
                isInProgress = (status == "RUNNING" || status == "PENDING" || status == "IN_PROGRESS")
            }
        }

        return SessionJSONLMetrics(
            tokens: totalTokens > 0 ? totalTokens : nil,
            costUSD: totalCost >= 0.01 ? totalCost : nil,
            startedAt: startedAt,
            lastStepSummary: lastStepSummary,
            isInProgress: isInProgress
        )
    }

    /// Быстрый прямой поиск живого лога Antigravity в `brain/<id>/.system_generated/logs/transcript.jsonl`
    /// (не пропускает скрытую папку `.system_generated` и не обходит 22K картинок/артефактов!).
    public static func freshestAntigravityTranscript(in brainDir: URL, withinSeconds: TimeInterval, now: Date) -> (url: URL, modDate: Date)? {
        let fm = FileManager.default
        guard let sessionDirs = try? fm.contentsOfDirectory(
            at: brainDir,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        // Проверяем только свежие директории (до 18 штук), чтобы не тратить IO на сотни старых чатов
        let sortedDirs = sessionDirs.sorted { a, b in
            let ma = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let mb = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return ma > mb
        }.prefix(18)

        var best: (URL, Date)?
        for dir in sortedDirs {
            let logURL = dir
                .appendingPathComponent(".system_generated", isDirectory: true)
                .appendingPathComponent("logs", isDirectory: true)
                .appendingPathComponent("transcript.jsonl", isDirectory: false)
            guard let mt = (try? fm.attributesOfItem(atPath: logURL.path)[.modificationDate] as? Date) else { continue }
            if now.timeIntervalSince(mt) <= withinSeconds {
                if best == nil || mt > best!.1 {
                    best = (logURL, mt)
                }
            }
        }
        return best
    }

    /// Быстрый поиск свежего JSONL в `.claude/projects` / `.codex/sessions` без обхода тысяч старых файлов.
    private static func freshestJSONLFileFast(in dir: URL, withinSeconds: TimeInterval, now: Date) -> (url: URL, modDate: Date)? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: dir.path),
              let topItems = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
              ) else {
            return nil
        }
        let sortedTop = topItems.sorted { a, b in
            let ma = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let mb = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return ma > mb
        }.prefix(8)

        var best: (URL, Date)?
        for item in sortedTop {
            let rv = try? item.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
            if rv?.isDirectory != true {
                if item.pathExtension == "jsonl", let mt = rv?.contentModificationDate, now.timeIntervalSince(mt) <= withinSeconds {
                    if best == nil || mt > best!.1 { best = (item, mt) }
                }
                continue
            }
            if let subItems = try? fm.contentsOfDirectory(
                at: item,
                includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) {
                let sortedSub = subItems.sorted { a, b in
                    let ma = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    let mb = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    return ma > mb
                }.prefix(8)
                for sub in sortedSub {
                    if sub.pathExtension == "jsonl" {
                        if let mt = (try? sub.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate),
                           now.timeIntervalSince(mt) <= withinSeconds {
                            if best == nil || mt > best!.1 { best = (sub, mt) }
                        }
                    } else if let leafItems = try? fm.contentsOfDirectory(
                        at: sub,
                        includingPropertiesForKeys: [.contentModificationDateKey],
                        options: [.skipsHiddenFiles]
                    ) {
                        for leaf in leafItems where leaf.pathExtension == "jsonl" {
                            if let mt = (try? leaf.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate),
                               now.timeIntervalSince(mt) <= withinSeconds {
                                if best == nil || mt > best!.1 { best = (leaf, mt) }
                            }
                        }
                    }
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
