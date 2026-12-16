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
    public var updatedAt: Date

    public init(agentName: String, state: AgentRunState, task: String = "", updatedAt: Date = Date()) {
        self.agentName = agentName
        self.state = state
        self.task = task
        self.updatedAt = updatedAt
    }

    public var chipLabel: String {
        if task.isEmpty {
            return "\(agentName): \(state.badgeTitle)"
        }
        let shortTask = task.count > 22 ? (String(task.prefix(21)) + "…") : task
        return "\(agentName) · \(shortTask)"
    }
}

public final class AgentStatusService: ObservableObject {
    public static let shared = AgentStatusService()

    @Published public var activeAgents: [LiveAgentStatus] = []

    public let statusURL: URL
    public var onAttentionTransition: ((LiveAgentStatus) -> Void)?

    private var previousStates: [String: AgentRunState] = [:]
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

        // 2. Автодетектор свежих сессий Claude Code и Codex CLI на диске (раз в 5 сек)
        if now.timeIntervalSince(lastAutoScanAt) >= 5.0 {
            lastAutoScanAt = now
            let claudeDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
            let codexDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")

            for (name, dir) in [("Claude Code", claudeDir), ("Codex", codexDir)] {
                let key = name.lowercased()
                guard combined[key] == nil else { continue }
                if let freshest = Self.freshestJSONLModDate(in: dir, withinSeconds: 120, now: now) {
                    let age = now.timeIntervalSince(freshest)
                    if age <= 16 {
                        sawRecentLogActivity[key] = now
                        combined[key] = LiveAgentStatus(agentName: name, state: .working, task: "активная сессия", updatedAt: freshest)
                    } else if age <= 85, sawRecentLogActivity[key] != nil {
                        combined[key] = LiveAgentStatus(agentName: name, state: .waiting, task: "ждёт ввода", updatedAt: freshest)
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

        for item in sorted {
            let prev = previousStates[item.id]
            if item.state.isAttentionState && prev != item.state {
                onAttentionTransition?(item)
            }
            previousStates[item.id] = item.state
        }

        if sorted != activeAgents {
            activeAgents = sorted
        }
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
            var ts = now
            if let atStr = d["at"] as? String, let parsedDate = iso.date(from: atStr) {
                ts = parsedDate
            } else if let unix = (d["unix"] as? NSNumber)?.doubleValue {
                ts = Date(timeIntervalSince1970: unix)
            }
            if now.timeIntervalSince(ts) <= maxAge {
                out.append(LiveAgentStatus(agentName: name, state: st, task: task, updatedAt: ts))
            }
        }
        return out
    }

    private static func freshestJSONLModDate(in dir: URL, withinSeconds: TimeInterval, now: Date) -> Date? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: dir.path),
              let enumerator = fm.enumerator(
                at: dir,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
              ) else {
            return nil
        }
        var best: Date?
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
            guard let mt = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { continue }
            if now.timeIntervalSince(mt) <= withinSeconds {
                if best == nil || mt > best! {
                    best = mt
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

    public init(port: Int, pid: Int32, processName: String) {
        self.port = port
        self.pid = pid
        self.processName = processName
    }

    public var url: URL { URL(string: "http://localhost:\(port)")! }
    public var chipText: String { ":\(port) \(processName)" }
}

public final class LocalServersService: ObservableObject {
    public static let shared = LocalServersService()

    @Published public var servers: [LocalServerPort] = []
    private var timer: Timer?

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
            let parsed = Self.parseLsofOutput(raw)
            DispatchQueue.main.async {
                if self.servers != parsed {
                    self.servers = parsed
                }
            }
        }
    }

    public func openInBrowser(_ srv: LocalServerPort) {
        NSWorkspace.shared.open(srv.url)
    }

    public func stopServer(_ srv: LocalServerPort) {
        _ = kill(srv.pid, SIGTERM)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            self?.refresh()
        }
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
