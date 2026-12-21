import Foundation
import AppKit

// MARK: - 1. File Tray / Drop Shelf + Image Compression + AirDrop

public struct TrayFileItem: Identifiable, Equatable, Codable {
    public var id: String { path }
    public let path: String
    public let addedAt: Date
    public var badge: String

    public init(path: String, addedAt: Date = Date(), badge: String = "") {
        self.path = path
        self.addedAt = addedAt
        self.badge = badge
    }

    public var url: URL { URL(fileURLWithPath: path) }
    public var name: String { url.lastPathComponent }

    public var isCompressibleImage: Bool {
        let ext = url.pathExtension.lowercased()
        return ["png", "jpg", "jpeg", "heic", "tiff", "bmp"].contains(ext)
    }

    public var sizeText: String {
        let sz = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) ?? 0
        return ByteCountFormatter.string(fromByteCount: sz, countStyle: .file)
    }
}

public final class FileTrayService: ObservableObject {
    public static let shared = FileTrayService()

    @Published public var items: [TrayFileItem] = []
    @Published public var isDraggingNearNotch: Bool = false
    @Published public var statusText: String = ""

    public let storageURL: URL
    private var dragMonitor: Any?
    private var upMonitor: Any?
    private var lastDragChangeCount: Int = -1
    public var onDragNearNotchChanged: ((Bool) -> Void)?

    public static let defaultStorageURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".mynotch/tray.json")

    public init(storageURL: URL = FileTrayService.defaultStorageURL) {
        self.storageURL = storageURL
        load()
    }

    public func load() {
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode([TrayFileItem].self, from: data) else {
            return
        }
        let fm = FileManager.default
        items = decoded.filter { fm.fileExists(atPath: $0.path) }
    }

    public func save() {
        let fm = FileManager.default
        try? fm.createDirectory(at: storageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }

    /// Следит за перетаскиванием файлов мышью к верхней центральной зоне экрана (автоматически раскрывает полку острова).
    public func startGlobalDragMonitor(screenProvider: @escaping () -> NSScreen?) {
        stopGlobalDragMonitor()
        lastDragChangeCount = NSPasteboard(name: .drag).changeCount

        dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] _ in
            guard let self = self, let scr = screenProvider() else { return }
            let pb = NSPasteboard(name: .drag)
            let hasDragPayload = pb.changeCount != self.lastDragChangeCount || (pb.types?.contains(.fileURL) == true)
            guard hasDragPayload else { return }

            let mouse = NSEvent.mouseLocation
            let f = scr.frame
            let nearTopCenter = mouse.y >= (f.maxY - 96) && abs(mouse.x - f.midX) <= 300
            if nearTopCenter != self.isDraggingNearNotch {
                DispatchQueue.main.async {
                    self.isDraggingNearNotch = nearTopCenter
                    self.onDragNearNotchChanged?(nearTopCenter)
                }
            }
        }

        upMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in
            guard let self = self else { return }
            self.lastDragChangeCount = NSPasteboard(name: .drag).changeCount
            if self.isDraggingNearNotch {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    self.isDraggingNearNotch = false
                    self.onDragNearNotchChanged?(false)
                }
            }
        }
    }

    public func stopGlobalDragMonitor() {
        if let m = dragMonitor { NSEvent.removeMonitor(m); dragMonitor = nil }
        if let u = upMonitor { NSEvent.removeMonitor(u); upMonitor = nil }
    }

    @discardableResult
    public func addFileURL(_ url: URL, badge: String = "") -> Bool {
        let cleanPath = url.standardizedFileURL.path
        guard FileManager.default.fileExists(atPath: cleanPath) else { return false }
        items.removeAll { $0.path == cleanPath }
        items.insert(TrayFileItem(path: cleanPath, badge: badge), at: 0)
        if items.count > 12 {
            items = Array(items.prefix(12))
        }
        save()
        statusText = "Добавлено на полку: \(url.lastPathComponent)"
        return true
    }

    /// Сохраняет перетащенный на полку текстовый фрагмент во временный `.txt` файл в `~/.mynotch/drops/`.
    @discardableResult
    public func addDroppedText(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let dropsDir = storageURL.deletingLastPathComponent().appendingPathComponent("drops")
        try? FileManager.default.createDirectory(at: dropsDir, withIntermediateDirectories: true)
        let stamp = Int(Date().timeIntervalSince1970)
        let fileURL = dropsDir.appendingPathComponent("snippet-\(stamp).txt")
        try? trimmed.write(to: fileURL, atomically: true, encoding: .utf8)
        _ = addFileURL(fileURL, badge: "TXT")
        return fileURL
    }

    public func remove(path: String) {
        items.removeAll { $0.path == path }
        save()
    }

    public func clearAll() {
        items.removeAll()
        save()
        statusText = "Полка очищена"
    }

    public func shareViaAirDrop(_ item: TrayFileItem) {
        if let service = NSSharingService(named: .sendViaAirDrop) {
            service.perform(withItems: [item.url])
            statusText = "Открыт AirDrop для \(item.name)"
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([item.url])
            statusText = "AirDrop недоступен, показан файл в Finder"
        }
    }

    public func revealInFinder(_ item: TrayFileItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    /// Сжимает изображение (PNG/JPEG/TIFF/HEIC) в оптимизированный JPEG (качество 0.76) рядом с оригиналом.
    @discardableResult
    public static func compressImage(at sourceURL: URL, quality: CGFloat = 0.76) -> (outputURL: URL, savedPercent: Int)? {
        guard let img = NSImage(contentsOf: sourceURL),
              let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let jpegData = rep.representation(using: .jpeg, properties: [.compressionFactor: quality]) else {
            return nil
        }

        let origSize = (try? FileManager.default.attributesOfItem(atPath: sourceURL.path)[.size] as? Int64) ?? Int64(tiff.count)
        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let parentDir = sourceURL.deletingLastPathComponent()
        let outURL = parentDir.appendingPathComponent("\(baseName)-compressed.jpg")

        do {
            try jpegData.write(to: outURL, options: .atomic)
            let newSize = Int64(jpegData.count)
            let pct = origSize > 0 ? max(0, Int(round((1.0 - Double(newSize) / Double(origSize)) * 100.0))) : 0
            return (outURL, pct)
        } catch {
            return nil
        }
    }

    public func compressItem(_ item: TrayFileItem) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard let res = Self.compressImage(at: item.url) else {
                DispatchQueue.main.async { self.statusText = "Не удалось сжать \(item.name)" }
                return
            }
            DispatchQueue.main.async {
                let badge = res.savedPercent > 0 ? "-\(res.savedPercent)%" : "JPG"
                self.addFileURL(res.outputURL, badge: badge)
                self.statusText = "Сжато: \(res.outputURL.lastPathComponent) (\(badge))"
            }
        }
    }
}

// MARK: - 2. Secure Clipboard History (Files + Text + Dock Drag-Out) & Quick Scratchpad Notes

public struct ClipboardFileItem: Identifiable, Equatable, Codable {
    public var id: String { path }
    public let path: String
    public let capturedAt: Date

    public init(path: String, capturedAt: Date = Date()) {
        self.path = path
        self.capturedAt = capturedAt
    }

    public var url: URL { URL(fileURLWithPath: path) }
    public var name: String { url.lastPathComponent }

    public var sizeText: String {
        let sz = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) ?? 0
        return ByteCountFormatter.string(fromByteCount: sz, countStyle: .file)
    }
}

public struct ClipboardEntry: Identifiable, Equatable, Codable {
    public let id: UUID
    public let text: String
    public let capturedAt: Date
    public var pinned: Bool

    public init(id: UUID = UUID(), text: String, capturedAt: Date = Date(), pinned: Bool = false) {
        self.id = id
        self.text = text
        self.capturedAt = capturedAt
        self.pinned = pinned
    }

    public var isURL: Bool {
        let lower = text.lowercased()
        return (lower.hasPrefix("https://") || lower.hasPrefix("http://")) && !text.contains(" ")
    }

    public var previewLine: String {
        let single = text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if single.count <= 58 { return single }
        return String(single.prefix(57)) + "…"
    }
}

public final class ClipboardNotesService: ObservableObject {
    public static let shared = ClipboardNotesService()
    public static let maxHistoryItems = 200

    @Published public var files: [ClipboardFileItem] = []
    @Published public var history: [ClipboardEntry] = []
    @Published public var searchQuery: String = ""
    @Published public var showSnippetsTab: Bool = false
    @Published public var scratchpad: String {
        didSet {
            if !loadingNotes { saveNotes() }
        }
    }
    @Published public var copiedFlashID: UUID?
    @Published public var copiedFilePathFlash: String?

    public let notesURL: URL
    public let filesStorageURL: URL
    public let historyStorageURL: URL
    public let shotsDirectoryURL: URL
    private var lastChangeCount: Int = -1
    private var lastCapturedImageSignature: Int = 0
    private var loadingNotes = false
    public var onFilesCountChange: (() -> Void)?

    /// Типы менеджеров паролей (1Password, Keychain, Bitwarden), которые нельзя сохранять в историю буфера.
    public static let concealedPasteboardTypes: Set<String> = [
        "org.nspasteboard.ConcealedType",
        "org.nspasteboard.TransientType",
        "org.nspasteboard.AutoGeneratedType",
        "com.agilebits.onepassword",
    ]

    public static let defaultNotesURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".mynotch/scratchpad.txt")

    public static let defaultFilesStorageURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".mynotch/clipboard-files.json")

    public static let defaultHistoryStorageURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".mynotch/clipboard-history.json")

    public init(
        notesURL: URL = ClipboardNotesService.defaultNotesURL,
        filesStorageURL: URL? = nil,
        historyStorageURL: URL? = nil
    ) {
        self.notesURL = notesURL
        let baseDir = notesURL.deletingLastPathComponent()
        self.filesStorageURL = filesStorageURL ?? baseDir.appendingPathComponent("clipboard-files.json")
        self.historyStorageURL = historyStorageURL ?? baseDir.appendingPathComponent("clipboard-history.json")
        self.shotsDirectoryURL = baseDir.appendingPathComponent("clipboard-shots")
        self.loadingNotes = true
        self.scratchpad = (try? String(contentsOf: notesURL, encoding: .utf8)) ?? ""
        self.loadingNotes = false
        loadFiles()
        loadHistory()
    }

    public var filteredHistory: [ClipboardEntry] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return history }
        return history.filter { $0.text.lowercased().contains(q) }
    }

    /// Склонение счётчика файлов для чипа и заголовка («1 файл», «2 файла», «5 файлов»).
    public static func filesCountLabel(_ count: Int) -> String {
        let mod100 = abs(count) % 100
        let mod10 = abs(count) % 10
        let word: String
        if mod100 >= 11 && mod100 <= 19 {
            word = "файлов"
        } else if mod10 == 1 {
            word = "файл"
        } else if mod10 >= 2 && mod10 <= 4 {
            word = "файла"
        } else {
            word = "файлов"
        }
        return "\(count) \(word)"
    }

    public var fileCount: Int { files.count }

    public var fileURLs: [URL] { files.map(\.url) }

    public func loadFiles() {
        guard let data = try? Data(contentsOf: filesStorageURL),
              let decoded = try? JSONDecoder().decode([ClipboardFileItem].self, from: data) else {
            return
        }
        let fm = FileManager.default
        files = decoded.filter { fm.fileExists(atPath: $0.path) }
    }

    public func saveFiles() {
        let fm = FileManager.default
        try? fm.createDirectory(at: filesStorageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(files) {
            try? data.write(to: filesStorageURL, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: filesStorageURL.path)
        }
    }

    public func loadHistory() {
        guard let data = try? Data(contentsOf: historyStorageURL),
              let decoded = try? JSONDecoder().decode([ClipboardEntry].self, from: data) else {
            return
        }
        let pinned = decoded.filter(\.pinned)
        let unpinned = decoded.filter { !$0.pinned }
        history = Array((pinned + unpinned).prefix(Self.maxHistoryItems))
    }

    public func saveHistory() {
        let fm = FileManager.default
        try? fm.createDirectory(at: historyStorageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(history) {
            try? data.write(to: historyStorageURL, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: historyStorageURL.path)
        }
    }

    /// Если после перезагрузки Mac системный NSPasteboard пуст, автоматически восстанавливает в него последний элемент для мгновенного ⌘V.
    @discardableResult
    public func restoreLatestToSystemPasteboardIfEmpty(_ pb: NSPasteboard = .general) -> Bool {
        let hasItems = !(pb.pasteboardItems ?? []).isEmpty
        if hasItems {
            if let str = pb.string(forType: .string), !str.isEmpty { return false }
            if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
                return false
            }
        }

        let latestFileDate = files.first?.capturedAt ?? .distantPast
        let latestTextDate = history.first?.capturedAt ?? .distantPast

        if !files.isEmpty && latestFileDate >= latestTextDate {
            copyAllFilesToPasteboard(pb)
            return true
        }
        if let topText = history.first {
            pb.clearContents()
            pb.setString(topText.text, forType: .string)
            lastChangeCount = pb.changeCount
            return true
        }
        return false
    }

    public func saveNotes() {
        let fm = FileManager.default
        try? fm.createDirectory(at: notesURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? scratchpad.write(to: notesURL, atomically: true, encoding: .utf8)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: notesURL.path)
    }

    /// Проверяет системный буфер обмена (подхватывает файлы ⌘C, скриншоты ⌘⌃⇧4 и текст до 100 записей с сохранением на диск, пропуская пароли).
    public func pollGeneralPasteboard(_ pb: NSPasteboard = .general) {
        guard pb.changeCount != lastChangeCount else { return }
        lastChangeCount = pb.changeCount

        let rawTypes = Set((pb.types ?? []).map { $0.rawValue })
        guard !Self.shouldIgnorePasteboardTypes(rawTypes) else { return }

        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            _ = recordFileURLs(urls)
            return
        }

        if let str = pb.string(forType: .string), !str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            recordText(str)
            return
        }

        // Скриншот в буфер (⌘⌃⇧4): сохраняем PNG в ~/.mynotch/clipboard-shots/, чтобы он пережил перезагрузку и тянулся в Dock!
        if let imgData = pb.data(forType: .png) ?? pb.data(forType: .tiff) {
            _ = recordPasteboardImageData(imgData)
        }
    }

    @discardableResult
    public func recordPasteboardImageData(_ rawData: Data) -> URL? {
        let sig = rawData.hashValue
        guard sig != lastCapturedImageSignature,
              let rep = NSBitmapImageRep(data: rawData),
              let pngData = rep.representation(using: .png, properties: [:]) else {
            return nil
        }
        lastCapturedImageSignature = sig
        let fm = FileManager.default
        try? fm.createDirectory(at: shotsDirectoryURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyyMMdd-HHmmss"
        let filename = "screenshot-\(fmt.string(from: Date()))-\(UUID().uuidString.prefix(4)).png"
        let outURL = shotsDirectoryURL.appendingPathComponent(filename)
        do {
            try pngData.write(to: outURL, options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: outURL.path)
            _ = recordFileURLs([outURL])
            return outURL
        } catch {
            return nil
        }
    }

    public static func shouldIgnorePasteboardTypes(_ typeNames: Set<String>) -> Bool {
        !concealedPasteboardTypes.isDisjoint(with: typeNames)
    }

    /// Регистрирует файлы в буфере обмена острова (сохраняя порядок и счётчик без дубликатов).
    @discardableResult
    public func recordFileURLs(_ urls: [URL]) -> Int {
        let fm = FileManager.default
        let prevCount = files.count
        var added = 0
        for u in urls.reversed() {
            let cleanPath = u.standardizedFileURL.path
            guard fm.fileExists(atPath: cleanPath) else { continue }
            files.removeAll { $0.path == cleanPath }
            files.insert(ClipboardFileItem(path: cleanPath), at: 0)
            added += 1
        }
        if files.count > 16 {
            files = Array(files.prefix(16))
        }
        if added > 0 {
            saveFiles()
            if files.count != prevCount {
                onFilesCountChange?()
            }
        }
        return added
    }

    /// Добавляет перетащенные мышкой файлы в буфер обмена острова и одновременно кладёт их в системный NSPasteboard (для ⌘V и переноса в Dock).
    @discardableResult
    public func addDroppedFile(_ url: URL, syncToSystemPasteboard: Bool = true) -> Bool {
        let added = recordFileURLs([url])
        guard added > 0 else { return false }
        if syncToSystemPasteboard {
            copyAllFilesToPasteboard()
        }
        return true
    }

    public func copyFileToPasteboard(_ item: ClipboardFileItem, pb: NSPasteboard = .general) {
        pb.clearContents()
        pb.writeObjects([item.url as NSURL])
        lastChangeCount = pb.changeCount
        copiedFilePathFlash = item.path
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            if self?.copiedFilePathFlash == item.path {
                self?.copiedFilePathFlash = nil
            }
        }
    }

    public func copyAllFilesToPasteboard(_ pb: NSPasteboard = .general) {
        let nsURLs = files.map { $0.url as NSURL }
        guard !nsURLs.isEmpty else { return }
        pb.clearContents()
        pb.writeObjects(nsURLs)
        lastChangeCount = pb.changeCount
    }

    public func removeFile(path: String) {
        let prev = files.count
        files.removeAll { $0.path == path }
        saveFiles()
        if files.count != prev {
            onFilesCountChange?()
        }
    }

    public func clearFiles() {
        guard !files.isEmpty else { return }
        files.removeAll()
        saveFiles()
        onFilesCountChange?()
    }

    public func recordText(_ raw: String) {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, clean.count <= 50_000 else { return }
        let wasPinned = history.first(where: { $0.text == clean })?.pinned ?? false
        history.removeAll { $0.text == clean }
        let entry = ClipboardEntry(text: clean, pinned: wasPinned)
        if wasPinned {
            history.insert(entry, at: 0)
        } else {
            let firstUnpinnedIdx = history.firstIndex(where: { !$0.pinned }) ?? history.endIndex
            history.insert(entry, at: firstUnpinnedIdx)
        }
        let pinnedItems = history.filter(\.pinned)
        let unpinnedItems = history.filter { !$0.pinned }
        let remainingSlots = max(0, Self.maxHistoryItems - pinnedItems.count)
        history = pinnedItems + Array(unpinnedItems.prefix(remainingSlots))
        saveHistory()
    }

    public func togglePin(id: UUID) {
        guard let idx = history.firstIndex(where: { $0.id == id }) else { return }
        var item = history.remove(at: idx)
        item.pinned.toggle()
        if item.pinned {
            history.insert(item, at: 0)
        } else {
            let firstUnpinnedIdx = history.firstIndex(where: { !$0.pinned }) ?? history.endIndex
            history.insert(item, at: firstUnpinnedIdx)
        }
        saveHistory()
    }

    public func removeEntry(id: UUID) {
        history.removeAll { $0.id == id }
        saveHistory()
    }

    public func copyEntry(_ entry: ClipboardEntry, pb: NSPasteboard = .general) {
        pb.clearContents()
        pb.setString(entry.text, forType: .string)
        lastChangeCount = pb.changeCount
        copiedFlashID = entry.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            if self?.copiedFlashID == entry.id {
                self?.copiedFlashID = nil
            }
        }
    }

    public func clearHistory(includePinned: Bool = false) {
        if includePinned {
            history.removeAll()
        } else {
            history.removeAll { !$0.pinned }
        }
        saveHistory()
    }
}
