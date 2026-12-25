import Foundation
import Security

// MARK: - macOS Keychain Helper for API Keys

public enum QuotaKeychain {
    public static let service = "io.github.lookforexcuses.mynotch.apikeys"

    @discardableResult
    public static func save(key: String, accountID: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return false }
        delete(accountID: accountID)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountID,
            kSecValueData as String: data,
        ]
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    public static func load(accountID: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountID,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public static func delete(accountID: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountID,
        ]
        SecItemDelete(query as CFDictionary)
    }

    public static func mask(_ key: String) -> String {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count > 8 else { return "••••" }
        return "\(clean.prefix(6))…\(clean.suffix(4))"
    }
}

// MARK: - Real AI Usage & API Quota Service

public final class QuotaService: ObservableObject {
    public static let shared = QuotaService()

    @Published public var accounts: [QuotaAccount] = []
    @Published public var syncingIDs: Set<String> = []
    @Published public var statusMessage: String = ""

    public let quotasURL: URL
    private var fileMTime: Date = .distantPast
    private var refreshTimer: Timer?

    public static let defaultQuotasURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".mynotch/quotas.json")

    public init(quotasURL: URL = QuotaService.defaultQuotasURL, autoStart: Bool = true) {
        self.quotasURL = quotasURL
        reloadFromDiskIfChanged(force: true)
        if autoStart {
            startPeriodicSync()
        }
    }

    public func startPeriodicSync() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            self?.refreshAll()
        }
        if !accounts.isEmpty {
            refreshAll()
        }
    }

    public func reloadFromDiskIfChanged(force: Bool = false) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: quotasURL.path),
              let mt = (try? fm.attributesOfItem(atPath: quotasURL.path)[.modificationDate] as? Date) else {
            if force { accounts = [] }
            return
        }
        guard force || mt > fileMTime else { return }
        guard let data = try? Data(contentsOf: quotasURL),
              let decoded = try? JSONDecoder().decode([QuotaAccount].self, from: data) else {
            return
        }
        fileMTime = mt
        if Thread.isMainThread {
            accounts = decoded
        } else {
            DispatchQueue.main.async { self.accounts = decoded }
        }
    }

    public func saveToDisk() {
        let fm = FileManager.default
        try? fm.createDirectory(at: quotasURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(accounts) else { return }
        try? data.write(to: quotasURL, options: .atomic)
        fileMTime = (try? fm.attributesOfItem(atPath: quotasURL.path)[.modificationDate] as? Date) ?? Date()
    }

    public func connect(
        provider: QuotaProviderKind,
        customTitle: String,
        apiKey: String,
        limit: Double,
        initialUsed: Double = 0,
        unitOverride: String? = nil,
        source: String = "вручную"
    ) {
        let trimmedTitle = customTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = trimmedTitle.isEmpty ? provider.shortTitle : trimmedTitle
        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)

        if provider.requiresAPIKey && cleanKey.isEmpty {
            statusMessage = "Введите API-ключ для \(provider.shortTitle)"
            return
        }

        // Не создаём дублей локальных детекторов без пользовательского имени
        if (provider == .antigravityLocal || provider == .claudeCodeLocal || provider == .codexLocal),
           trimmedTitle.isEmpty,
           let existing = accounts.first(where: { $0.provider == provider }) {
            statusMessage = "\(existing.title): обновляю статистику"
            refreshAccount(id: existing.id)
            return
        }

        let accID = "\(provider.rawValue)-\(UUID().uuidString.prefix(8))"
        if provider.requiresAPIKey {
            let saved = QuotaKeychain.save(key: cleanKey, accountID: accID)
            if !saved {
                statusMessage = "Не удалось сохранить ключ в Связку ключей macOS"
                return
            }
        }

        let nowStr = Self.nowTimestamp()
        let acc = QuotaAccount(
            id: accID,
            provider: provider,
            title: finalTitle,
            used: initialUsed,
            limit: max(0, limit),
            unit: unitOverride ?? provider.defaultUnit,
            isBalanceMode: provider == .deepseek,
            keyHint: provider.requiresAPIKey ? QuotaKeychain.mask(cleanKey) : "локально",
            updatedAt: nowStr,
            status: provider == .agentManual ? "Активно" : "Проверяю…",
            source: source
        )
        accounts.append(acc)
        saveToDisk()
        statusMessage = "Подключено: \(finalTitle)"
        refreshAccount(id: accID)
    }

    public func adjustManualQuota(id: String, delta: Double) {
        guard let idx = accounts.firstIndex(where: { $0.id == id }) else { return }
        accounts[idx].used = max(0, accounts[idx].used + delta)
        accounts[idx].updatedAt = Self.nowTimestamp()
        accounts[idx].status = "Обновлено вручную (\(accounts[idx].updatedAt))"
        saveToDisk()
        statusMessage = "\(accounts[idx].title): \(accounts[idx].chipText)"
    }

    public func updateLimit(id: String, newLimit: Double) {
        guard let idx = accounts.firstIndex(where: { $0.id == id }) else { return }
        accounts[idx].limit = max(0, newLimit)
        accounts[idx].updatedAt = Self.nowTimestamp()
        saveToDisk()
        statusMessage = "\(accounts[idx].title): лимит обновлён"
    }

    public func remove(id: String) {
        QuotaKeychain.delete(accountID: id)
        accounts.removeAll { $0.id == id }
        saveToDisk()
        statusMessage = "Аккаунт квоты удалён"
    }

    public func refreshAll() {
        for acc in accounts {
            refreshAccount(id: acc.id)
        }
    }

    public func refreshAccount(id: String) {
        guard let acc = accounts.first(where: { $0.id == id }) else { return }
        if acc.provider == .agentManual { return }

        syncingIDs.insert(id)
        let savedKey = QuotaKeychain.load(accountID: id) ?? ""

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            self.fetchLiveQuota(for: acc, apiKey: savedKey) { updated in
                DispatchQueue.main.async {
                    self.syncingIDs.remove(id)
                    if let idx = self.accounts.firstIndex(where: { $0.id == id }) {
                        self.accounts[idx] = updated
                        self.saveToDisk()
                        self.statusMessage = "\(updated.title): \(updated.status)"
                    }
                }
            }
        }
    }

    private func fetchLiveQuota(for account: QuotaAccount, apiKey: String, completion: @escaping (QuotaAccount) -> Void) {
        var next = account
        let stamp = Self.nowTimestamp()

        switch account.provider {
        case .antigravityLocal:
            let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini/antigravity/brain")
            let since = Date().addingTimeInterval(-30 * 86400)
            let stats = Self.scanLocalAntigravityTokens(brainDir: dir, since: since)
            next.used = stats.tokens
            next.unit = "ток."
            next.updatedAt = stamp
            next.status = stats.sessions > 0 ? "30 дн.: \(stats.sessions) сессий" : "Логи ~/.gemini/antigravity/brain готовы"
            completion(next)

        case .claudeCodeLocal:
            let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
            let since = Date().addingTimeInterval(-30 * 86400)
            let stats = Self.scanLocalClaudeCodeTokens(rootDir: dir, since: since)
            next.used = stats.tokens
            next.unit = "ток."
            next.updatedAt = stamp
            next.status = stats.messages > 0 ? "30 дн.: \(stats.messages) сообщ." : "Логи ~/.claude/projects готовы"
            completion(next)

        case .codexLocal:
            let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/sessions")
            let since = Date().addingTimeInterval(-30 * 86400)
            let stats = Self.scanLocalCodexTokens(rootDir: dir, since: since)
            next.used = stats.tokens
            next.unit = "ток."
            next.updatedAt = stamp
            next.status = stats.sessions > 0 ? "30 дн.: \(stats.sessions) сессий" : "Логи ~/.codex/sessions готовы"
            completion(next)

        case .openrouter:
            guard !apiKey.isEmpty, let url = URL(string: "https://openrouter.ai/api/v1/key") else {
                next.status = "Не найден ключ в Связке ключей"
                completion(next)
                return
            }
            var req = URLRequest(url: url, timeoutInterval: 12)
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            URLSession.shared.dataTask(with: req) { data, resp, err in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if let err = err {
                    next.status = "Ошибка сети: \(err.localizedDescription)"
                } else if code == 401 || code == 403 {
                    next.status = "Ключ отклонён (HTTP \(code))"
                } else if let data = data, let parsed = Self.parseOpenRouterKeyJSON(data) {
                    next.used = parsed.used
                    if let remoteLimit = parsed.limit, remoteLimit > 0 {
                        next.limit = remoteLimit
                    }
                    next.unit = "$"
                    next.updatedAt = stamp
                    next.status = "Обновлено в \(stamp)"
                } else {
                    next.status = "Не удалось разобрать ответ (HTTP \(code))"
                }
                completion(next)
            }.resume()

        case .openai:
            let monthStart = Self.startOfCurrentMonthUnix()
            guard !apiKey.isEmpty,
                  let url = URL(string: "https://api.openai.com/v1/organization/costs?start_time=\(monthStart)&limit=31") else {
                next.status = "Не найден Admin-ключ"
                completion(next)
                return
            }
            var req = URLRequest(url: url, timeoutInterval: 12)
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            URLSession.shared.dataTask(with: req) { data, resp, err in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if let err = err {
                    next.status = "Ошибка сети: \(err.localizedDescription)"
                } else if code == 401 || code == 403 {
                    next.status = "Нужен Admin Key (sk-admin-...)"
                } else if let data = data, let spent = Self.parseOpenAICostsJSON(data) {
                    next.used = spent
                    next.unit = "$"
                    next.updatedAt = stamp
                    next.status = "Расход за месяц обновлён (\(stamp))"
                } else {
                    next.status = "Ответ OpenAI HTTP \(code)"
                }
                completion(next)
            }.resume()

        case .anthropic:
            let isoStart = Self.startOfCurrentMonthISO()
            guard !apiKey.isEmpty,
                  let url = URL(string: "https://api.anthropic.com/v1/organizations/cost_report?starting_at=\(isoStart)") else {
                next.status = "Не найден Admin-ключ"
                completion(next)
                return
            }
            var req = URLRequest(url: url, timeoutInterval: 12)
            req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            URLSession.shared.dataTask(with: req) { data, resp, err in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if let err = err {
                    next.status = "Ошибка сети: \(err.localizedDescription)"
                } else if code == 401 || code == 403 {
                    next.status = "Нужен Admin Key (sk-ant-admin...)"
                } else if let data = data, let spent = Self.parseAnthropicCostsJSON(data) {
                    next.used = spent
                    next.unit = "$"
                    next.updatedAt = stamp
                    next.status = "Расход за месяц обновлён (\(stamp))"
                } else {
                    next.status = "Ответ Anthropic HTTP \(code)"
                }
                completion(next)
            }.resume()

        case .deepseek:
            guard !apiKey.isEmpty, let url = URL(string: "https://api.deepseek.com/user/balance") else {
                next.status = "Не найден ключ"
                completion(next)
                return
            }
            var req = URLRequest(url: url, timeoutInterval: 12)
            req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            URLSession.shared.dataTask(with: req) { data, resp, err in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if let err = err {
                    next.status = "Ошибка сети: \(err.localizedDescription)"
                } else if code == 401 || code == 403 {
                    next.status = "Ключ отклонён (HTTP \(code))"
                } else if let data = data, let bal = Self.parseDeepSeekBalanceJSON(data) {
                    next.used = bal.balance
                    next.unit = bal.currency == "CNY" ? "¥" : "$"
                    next.isBalanceMode = true
                    next.updatedAt = stamp
                    next.status = "Баланс обновлён (\(stamp))"
                } else {
                    next.status = "Ответ DeepSeek HTTP \(code)"
                }
                completion(next)
            }.resume()

        case .agentManual:
            completion(next)
        }
    }

    // MARK: - Pure Parsers & Local Token Scanners (Unit-Tested)

    public static func parseOpenRouterKeyJSON(_ data: Data) -> (used: Double, limit: Double?)? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let d = (root["data"] as? [String: Any]) ?? root
        let usage = (d["usage_monthly"] as? NSNumber)?.doubleValue
            ?? (d["usage"] as? NSNumber)?.doubleValue
            ?? (d["total_usage"] as? NSNumber)?.doubleValue
        guard let used = usage else { return nil }
        let limit = (d["limit"] as? NSNumber)?.doubleValue ?? (d["total_credits"] as? NSNumber)?.doubleValue
        return (used, limit)
    }

    public static func parseOpenAICostsJSON(_ data: Data) -> Double? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let buckets = root["data"] as? [[String: Any]] else { return nil }
        var total = 0.0
        for b in buckets {
            if let results = b["results"] as? [[String: Any]] {
                for r in results {
                    if let amount = r["amount"] as? [String: Any] {
                        if let v = (amount["value"] as? NSNumber)?.doubleValue {
                            total += v
                        } else if let s = amount["value"] as? String, let v = Double(s) {
                            total += v
                        }
                    }
                }
            }
        }
        return total
    }

    public static func parseAnthropicCostsJSON(_ data: Data) -> Double? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let buckets = root["data"] as? [[String: Any]] else { return nil }
        var total = 0.0
        for b in buckets {
            if let results = b["results"] as? [[String: Any]] {
                for r in results {
                    if let s = r["amount"] as? String, let centsOrUsd = Double(s) {
                        // Anthropic cost_report returns decimal USD string (or cents if > 0, check currency)
                        total += centsOrUsd
                    } else if let n = (r["amount"] as? NSNumber)?.doubleValue {
                        total += n
                    } else if let n = (r["cost_usd"] as? NSNumber)?.doubleValue {
                        total += n
                    }
                }
            }
        }
        return total
    }

    public static func parseDeepSeekBalanceJSON(_ data: Data) -> (balance: Double, currency: String)? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let infos = root["balance_infos"] as? [[String: Any]],
              let first = infos.first else { return nil }
        let cur = (first["currency"] as? String) ?? "USD"
        if let s = first["total_balance"] as? String, let val = Double(s) {
            return (val, cur)
        }
        if let n = (first["total_balance"] as? NSNumber)?.doubleValue {
            return (n, cur)
        }
        return nil
    }

    /// Суммирует реальные токены из локальных сессий Antigravity (`~/.gemini/antigravity/brain/<id>/.system_generated/logs/transcript.jsonl`).
    public static func scanLocalAntigravityTokens(brainDir: URL, since: Date) -> (tokens: Double, sessions: Int) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: brainDir.path),
              let dirs = try? fm.contentsOfDirectory(
                at: brainDir,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
              ) else {
            return (0, 0)
        }

        var totalTokens: Double = 0
        var sessionCount = 0

        for sessionDir in dirs {
            let logURL = sessionDir
                .appendingPathComponent(".system_generated", isDirectory: true)
                .appendingPathComponent("logs", isDirectory: true)
                .appendingPathComponent("transcript.jsonl", isDirectory: false)
            guard let mtime = (try? fm.attributesOfItem(atPath: logURL.path)[.modificationDate] as? Date),
                  mtime >= since else {
                continue
            }
            guard let text = try? String(contentsOf: logURL, encoding: .utf8), !text.isEmpty else { continue }
            var sessionTokens: Double = 0
            for line in text.split(separator: "\n") where line.contains("_tokens") {
                guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
                let inp = (obj["input_tokens"] as? NSNumber)?.doubleValue ?? 0
                let out = (obj["output_tokens"] as? NSNumber)?.doubleValue ?? 0
                let cache = (obj["cache_read_tokens"] as? NSNumber)?.doubleValue ?? 0
                sessionTokens += (inp + out + cache)
            }
            if sessionTokens > 0 {
                totalTokens += sessionTokens
                sessionCount += 1
            }
        }
        return (totalTokens, sessionCount)
    }

    /// Суммирует реальные токены из локальных сессий Claude Code (`~/.claude/projects/**/*.jsonl`).
    public static func scanLocalClaudeCodeTokens(rootDir: URL, since: Date) -> (tokens: Double, messages: Int) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: rootDir.path),
              let enumerator = fm.enumerator(
                at: rootDir,
                includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                options: [.skipsHiddenFiles]
              ) else {
            return (0, 0)
        }

        var totalTokens: Double = 0
        var messageCount = 0

        for case let fileURL as URL in enumerator where fileURL.pathExtension == "jsonl" {
            let mtime = (try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            guard mtime >= since else { continue }
            guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else { continue }

            for line in content.split(separator: "\n") where line.contains("\"usage\"") {
                guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
                let msg = (obj["message"] as? [String: Any]) ?? obj
                guard let usage = msg["usage"] as? [String: Any] else { continue }
                let inp = (usage["input_tokens"] as? NSNumber)?.doubleValue ?? 0
                let out = (usage["output_tokens"] as? NSNumber)?.doubleValue ?? 0
                let cacheWrite = (usage["cache_creation_input_tokens"] as? NSNumber)?.doubleValue ?? 0
                if inp + out + cacheWrite > 0 {
                    totalTokens += inp + out + cacheWrite
                    messageCount += 1
                }
            }
        }
        return (totalTokens, messageCount)
    }

    /// Суммирует реальные токены из локальных сессий Codex CLI (`~/.codex/sessions/**/*.jsonl`).
    public static func scanLocalCodexTokens(rootDir: URL, since: Date) -> (tokens: Double, sessions: Int) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: rootDir.path),
              let enumerator = fm.enumerator(
                at: rootDir,
                includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                options: [.skipsHiddenFiles]
              ) else {
            return (0, 0)
        }

        var totalTokens: Double = 0
        var sessionCount = 0

        for case let fileURL as URL in enumerator where fileURL.pathExtension == "jsonl" {
            let mtime = (try? fileURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            guard mtime >= since else { continue }
            guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else { continue }

            var maxSessionTokens: Double = 0
            for line in content.split(separator: "\n") where line.contains("total_token_usage") {
                guard let obj = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                      let payload = obj["payload"] as? [String: Any],
                      let info = payload["info"] as? [String: Any],
                      let usage = info["total_token_usage"] as? [String: Any] else { continue }
                let tot = (usage["total_tokens"] as? NSNumber)?.doubleValue
                    ?? (((usage["input_tokens"] as? NSNumber)?.doubleValue ?? 0) + ((usage["output_tokens"] as? NSNumber)?.doubleValue ?? 0))
                if tot > maxSessionTokens {
                    maxSessionTokens = tot
                }
            }
            if maxSessionTokens > 0 {
                totalTokens += maxSessionTokens
                sessionCount += 1
            }
        }
        return (totalTokens, sessionCount)
    }

    private static func nowTimestamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: Date())
    }

    private static func startOfCurrentMonthUnix() -> Int {
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month], from: Date())
        let start = cal.date(from: comps) ?? Date()
        return Int(start.timeIntervalSince1970)
    }

    private static func startOfCurrentMonthISO() -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let comps = cal.dateComponents([.year, .month], from: Date())
        let start = cal.date(from: comps) ?? Date()
        let f = ISO8601DateFormatter()
        return f.string(from: start)
    }
}
