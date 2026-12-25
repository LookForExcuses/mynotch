import Foundation
import AppKit
import ImageIO
import UniformTypeIdentifiers
import PDFKit

// MARK: - 1. File Tray / Drop Shelf + Shake-to-Shelf Gesture + Image Compression + AirDrop

/// Чистый детектор горизонтального встряхивания перетаскиваемого файла/текста («Shake-to-Shelf»):
/// распознаёт >= 3 быстрых разворотов по оси X с амплитудой >= 26 pt за 0.68 сек, чтобы открыть Полку острова в любой точке 4K-экрана.
public struct DragShakeDetector {
    private var lastX: CGFloat?
    private var anchorX: CGFloat?
    private var direction: Int = 0 // +1 вправо, -1 влево
    private var reversalTimestamps: [TimeInterval] = []
    private var lastTriggerAt: TimeInterval = -10

    public var minSwingAmplitude: CGFloat = 26.0
    public var windowSeconds: TimeInterval = 0.68
    public var requiredReversals: Int = 3
    public var cooldownSeconds: TimeInterval = 1.4

    public init() {}

    public mutating func reset() {
        lastX = nil
        anchorX = nil
        direction = 0
        reversalTimestamps.removeAll()
    }

    public mutating func ingest(x: CGFloat, timestamp: TimeInterval) -> Bool {
        guard let prevX = lastX, let curAnchor = anchorX else {
            lastX = x
            anchorX = x
            return false
        }
        let step = x - prevX
        lastX = x
        guard abs(step) >= 1.5 else { return false }
        let newDir = step > 0 ? 1 : -1

        if direction == 0 {
            if abs(x - curAnchor) >= minSwingAmplitude {
                direction = newDir
                anchorX = x
            }
            return false
        }

        if newDir == direction {
            if (direction > 0 && x > curAnchor) || (direction < 0 && x < curAnchor) {
                anchorX = x
            }
            return false
        }

        // Смена направления: засчитываем разворот только если прошлый взмах прошёл порог амплитуды
        if abs(x - curAnchor) >= minSwingAmplitude {
            direction = newDir
            anchorX = x
            reversalTimestamps.append(timestamp)
            reversalTimestamps.removeAll { timestamp - $0 > windowSeconds }

            if reversalTimestamps.count >= requiredReversals && (timestamp - lastTriggerAt) >= cooldownSeconds {
                lastTriggerAt = timestamp
                reversalTimestamps.removeAll()
                return true
            }
        }
        return false
    }
}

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
        return ["png", "jpg", "jpeg", "heic", "heif", "webp", "tiff", "tif", "bmp"].contains(ext)
    }

    public var isConvertibleToPNG: Bool {
        let ext = url.pathExtension.lowercased()
        return ["heic", "heif", "webp", "jpg", "jpeg", "tiff", "tif", "bmp", "gif"].contains(ext)
    }

    public var isExifStrippableImage: Bool {
        let ext = url.pathExtension.lowercased()
        return ["jpg", "jpeg", "png", "heic", "heif", "webp", "tiff", "tif"].contains(ext)
    }

    public var isPDF: Bool {
        url.pathExtension.lowercased() == "pdf"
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
    public var shakeToShelfEnabled: Bool = true

    public let storageURL: URL
    private var dragMonitor: Any?
    private var upMonitor: Any?
    private var lastDragChangeCount: Int = -1
    private var shakeDetector = DragShakeDetector()
    private var shakeOpenedHold = false
    public var onDragNearNotchChanged: ((Bool) -> Void)?
    public var onShakeDetected: (() -> Void)?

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

        dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] ev in
            guard let self = self, let scr = screenProvider() else { return }
            let pb = NSPasteboard(name: .drag)
            let hasDragPayload = pb.changeCount != self.lastDragChangeCount
                || (pb.types?.contains(.fileURL) == true)
                || (pb.types?.contains(.string) == true)
            guard hasDragPayload else { return }

            let mouse = NSEvent.mouseLocation
            if self.shakeToShelfEnabled && !self.shakeOpenedHold {
                let ts = ev.timestamp > 0 ? ev.timestamp : ProcessInfo.processInfo.systemUptime
                if self.shakeDetector.ingest(x: mouse.x, timestamp: ts) {
                    self.shakeOpenedHold = true
                    DispatchQueue.main.async {
                        self.isDraggingNearNotch = true
                        self.onShakeDetected?()
                        self.onDragNearNotchChanged?(true)
                    }
                    return
                }
            }

            let f = scr.frame
            let nearTopCenter = self.shakeOpenedHold || (mouse.y >= (f.maxY - 96) && abs(mouse.x - f.midX) <= 300)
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
            self.shakeDetector.reset()
            let hadHold = self.isDraggingNearNotch || self.shakeOpenedHold
            self.shakeOpenedHold = false
            if hadHold {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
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
        shareURLViaAirDrop(item.url, label: item.name)
    }

    public func shareURLViaAirDrop(_ url: URL, label: String? = nil) {
        let name = label ?? url.lastPathComponent
        if let service = NSSharingService(named: .sendViaAirDrop) {
            service.perform(withItems: [url])
            statusText = "Открыт AirDrop для \(name)"
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([url])
            statusText = "AirDrop недоступен, показан файл в Finder"
        }
    }

    public func shareTextViaAirDrop(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let url = URL(string: trimmed), (url.scheme == "http" || url.scheme == "https"),
           let service = NSSharingService(named: .sendViaAirDrop) {
            service.perform(withItems: [url])
            statusText = "Открыт AirDrop для ссылки"
            return
        }
        if let service = NSSharingService(named: .sendViaAirDrop) {
            service.perform(withItems: [trimmed])
            statusText = "Открыт AirDrop для текста"
        } else if let tmp = addDroppedText(trimmed) {
            NSWorkspace.shared.activateFileViewerSelecting([tmp])
            statusText = "AirDrop недоступен, текст сохранён в файл"
        }
    }

    public func pickFileAndShareViaAirDrop() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = "Отправить по AirDrop"
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            _ = addFileURL(url)
            shareURLViaAirDrop(url)
        }
    }

    public func openFinderAirDropWindow() {
        let script = """
        tell application "Finder"
            activate
        end tell
        tell application "System Events"
            tell process "Finder"
                keystroke "R" using {command down, shift down}
            end tell
        end tell
        """
        DispatchQueue.global(qos: .userInitiated).async {
            if let appleScript = NSAppleScript(source: script) {
                var err: NSDictionary?
                appleScript.executeAndReturnError(&err)
            } else {
                DispatchQueue.main.async {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))
                }
            }
        }
        statusText = "Открыт приём AirDrop в Finder (⇧⌘R)"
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

    public var pdfItems: [TrayFileItem] {
        items.filter { $0.isPDF }
    }

    /// Конвертирует изображение (HEIC, WebP, JPEG, TIFF, BMP, GIF) в PNG рядом с исходным файлом.
    @discardableResult
    public static func convertImageToPNG(at sourceURL: URL) -> URL? {
        let cgImage: CGImage? = {
            if let src = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
               let img = CGImageSourceCreateImageAtIndex(src, 0, nil) {
                return img
            }
            if let nsImg = NSImage(contentsOf: sourceURL) {
                var rect = CGRect(origin: .zero, size: nsImg.size)
                return nsImg.cgImage(forProposedRect: &rect, context: nil, hints: nil)
            }
            return nil
        }()
        guard let cg = cgImage else { return nil }

        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let parentDir = sourceURL.deletingLastPathComponent()
        let isAlreadyPNG = sourceURL.pathExtension.lowercased() == "png"
        let outURL = parentDir.appendingPathComponent(isAlreadyPNG ? "\(baseName)-converted.png" : "\(baseName).png")

        guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cg, nil)
        return CGImageDestinationFinalize(dest) ? outURL : nil
    }

    /// Очищает камерные EXIF, GPS, TIFF и IPTC метаданные, перерисовывая пиксели в чистый буфер с запечённой ориентацией.
    @discardableResult
    public static func stripImageMetadata(at sourceURL: URL) -> (outputURL: URL, strippedDictionaries: Int)? {
        var strippedCount = 0
        if let src = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            let metaKeys: [CFString] = [
                kCGImagePropertyExifDictionary,
                kCGImagePropertyGPSDictionary,
                kCGImagePropertyTIFFDictionary,
                kCGImagePropertyIPTCDictionary,
                kCGImagePropertyExifAuxDictionary
            ]
            for key in metaKeys where props[key] != nil {
                strippedCount += 1
            }
        }

        guard let nsImg = NSImage(contentsOf: sourceURL) else { return nil }
        var proposed = CGRect(origin: .zero, size: nsImg.size)
        guard let srcCG = nsImg.cgImage(forProposedRect: &proposed, context: nil, hints: nil) else { return nil }

        let pxW = max(1, srcCG.width)
        let pxH = max(1, srcCG.height)
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: pxW,
            height: pxH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        // Рисуем через NSGraphicsContext, чтобы ориентация EXIF корректно применилась к чистым пикселям
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        nsImg.draw(in: NSRect(x: 0, y: 0, width: pxW, height: pxH))
        NSGraphicsContext.restoreGraphicsState()

        guard let cleanCG = ctx.makeImage() else { return nil }

        let ext = sourceURL.pathExtension.lowercased()
        let writeJPEG = ["jpg", "jpeg", "heic", "heif"].contains(ext)
        let outExt = writeJPEG ? "jpg" : "png"
        let uti = writeJPEG ? UTType.jpeg.identifier : UTType.png.identifier
        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let outURL = sourceURL.deletingLastPathComponent().appendingPathComponent("\(baseName)-clean.\(outExt)")

        guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, uti as CFString, 1, nil) else {
            return nil
        }
        let cleanOptions: [CFString: Any] = writeJPEG
            ? [kCGImageDestinationLossyCompressionQuality: 0.92]
            : [:]
        CGImageDestinationAddImage(dest, cleanCG, cleanOptions as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return (outURL, strippedCount)
    }

    /// Склеивает 2 и более PDF-файла в один документ в указанном порядке.
    @discardableResult
    public static func mergePDFs(urls: [URL], outputURL: URL? = nil) -> (outputURL: URL, totalPages: Int)? {
        guard urls.count >= 2 else { return nil }
        let combined = PDFDocument()
        var insertIndex = 0
        for u in urls {
            guard let doc = PDFDocument(url: u) else { continue }
            for pageIdx in 0..<doc.pageCount {
                if let page = doc.page(at: pageIdx) {
                    combined.insert(page, at: insertIndex)
                    insertIndex += 1
                }
            }
        }
        guard insertIndex > 0 else { return nil }
        let targetURL: URL = outputURL ?? {
            let parent = urls[0].deletingLastPathComponent()
            let stamp = Int(Date().timeIntervalSince1970)
            return parent.appendingPathComponent("merged-\(stamp).pdf")
        }()
        guard combined.write(to: targetURL) else { return nil }
        return (targetURL, insertIndex)
    }

    public func convertItemToPNG(_ item: TrayFileItem) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard let out = Self.convertImageToPNG(at: item.url) else {
                DispatchQueue.main.async { self.statusText = "Не удалось конвертировать \(item.name) в PNG" }
                return
            }
            DispatchQueue.main.async {
                self.addFileURL(out, badge: "PNG")
                self.statusText = "Готов PNG: \(out.lastPathComponent)"
            }
        }
    }

    public func stripMetadataItem(_ item: TrayFileItem) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard let res = Self.stripImageMetadata(at: item.url) else {
                DispatchQueue.main.async { self.statusText = "Не удалось очистить EXIF у \(item.name)" }
                return
            }
            DispatchQueue.main.async {
                self.addFileURL(res.outputURL, badge: "БЕЗ EXIF")
                self.statusText = "Очищены метаданные: \(res.outputURL.lastPathComponent)"
            }
        }
    }

    public func mergeShelfPDFs() {
        let pdfURLs = pdfItems.reversed().map { $0.url }
        guard pdfURLs.count >= 2 else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            guard let res = Self.mergePDFs(urls: pdfURLs) else {
                DispatchQueue.main.async { self.statusText = "Не удалось объединить PDF" }
                return
            }
            DispatchQueue.main.async {
                self.addFileURL(res.outputURL, badge: "\(res.totalPages) СТР")
                self.statusText = "Склеен PDF: \(res.outputURL.lastPathComponent) (\(res.totalPages) стр.)"
            }
        }
    }
}

// MARK: - 1B. Pinned Quick Launch Apps Strip (Пульт Home Mini-Dock)

public struct QuickLaunchAppItem: Identifiable, Equatable, Codable {
    public var id: String { path }
    public let path: String
    public let name: String
    public let bundleID: String

    public init(path: String, name: String, bundleID: String = "") {
        self.path = path
        self.name = name
        self.bundleID = bundleID
    }

    public var url: URL { URL(fileURLWithPath: path) }
}

public final class QuickLaunchService: ObservableObject {
    public static let shared = QuickLaunchService()

    @Published public var apps: [QuickLaunchAppItem] = []
    public let storageURL: URL
    public let maxPinnedApps: Int = 8

    public static let defaultStorageURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".mynotch/quick-apps.json")

    private static let candidateDefaultPaths: [String] = [
        "/Applications/Telegram.app",
        "/Applications/Cursor.app",
        "/Applications/Dia.app",
        "/Applications/Google Chrome.app",
        "/Applications/Safari.app",
        "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app",
        "/Applications/Visual Studio Code.app",
        "/System/Applications/Notes.app",
        "/System/Applications/Calendar.app",
        "/System/Applications/Utilities/Terminal.app",
        "/System/Library/CoreServices/Finder.app"
    ]

    public init(storageURL: URL = QuickLaunchService.defaultStorageURL, seedDefaultsIfMissing: Bool = true) {
        self.storageURL = storageURL
        let fm = FileManager.default
        if fm.fileExists(atPath: storageURL.path) {
            load()
        } else if seedDefaultsIfMissing {
            seedInstalledDefaults()
        }
    }

    public func load() {
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode([QuickLaunchAppItem].self, from: data) else {
            return
        }
        let fm = FileManager.default
        apps = decoded.filter { fm.fileExists(atPath: $0.path) }
    }

    public func save() {
        let fm = FileManager.default
        try? fm.createDirectory(at: storageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(apps) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }

    public func seedInstalledDefaults() {
        let fm = FileManager.default
        var discovered: [QuickLaunchAppItem] = []
        var seenNames = Set<String>()
        for p in Self.candidateDefaultPaths {
            guard discovered.count < 6, fm.fileExists(atPath: p) else { continue }
            let url = URL(fileURLWithPath: p)
            let displayName = url.deletingPathExtension().lastPathComponent
            guard !seenNames.contains(displayName) else { continue }
            seenNames.insert(displayName)
            let bid = Bundle(url: url)?.bundleIdentifier ?? ""
            discovered.append(QuickLaunchAppItem(path: p, name: displayName, bundleID: bid))
        }
        apps = discovered
        save()
    }

    @discardableResult
    public func addApp(at url: URL) -> Bool {
        let cleanURL = url.standardizedFileURL
        guard cleanURL.pathExtension.lowercased() == "app",
              FileManager.default.fileExists(atPath: cleanURL.path) else {
            return false
        }
        let cleanPath = cleanURL.path
        if apps.contains(where: { $0.path == cleanPath }) {
            return true
        }
        let name = cleanURL.deletingPathExtension().lastPathComponent
        let bid = Bundle(url: cleanURL)?.bundleIdentifier ?? ""
        apps.append(QuickLaunchAppItem(path: cleanPath, name: name, bundleID: bid))
        if apps.count > maxPinnedApps {
            apps = Array(apps.suffix(maxPinnedApps))
        }
        save()
        return true
    }

    public func removeApp(path: String) {
        apps.removeAll { $0.path == path }
        save()
    }

    public func launch(_ item: QuickLaunchAppItem) {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: item.url, configuration: cfg, completionHandler: nil)
    }

    public func pickAppInteractively() {
        let panel = NSOpenPanel()
        panel.title = "Добавить приложение в мини-док Пульта"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            _ = addApp(at: url)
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

    public var isImageFile: Bool {
        let ext = url.pathExtension.lowercased()
        return ["png", "jpg", "jpeg", "webp", "gif", "heic", "tiff", "bmp"].contains(ext)
    }

    public var sizeText: String {
        let sz = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) ?? 0
        return ByteCountFormatter.string(fromByteCount: sz, countStyle: .file)
    }
}

public struct ClipboardParsedColor: Equatable {
    public let hex: String
    public let r: Double
    public let g: Double
    public let b: Double

    public init(hex: String, r: Double, g: Double, b: Double) {
        self.hex = hex
        self.r = min(1, max(0, r))
        self.g = min(1, max(0, g))
        self.b = min(1, max(0, b))
    }
}

public enum ClipboardColorParser {
    /// Распознаёт цветовые коды `#RGB`, `#RRGGBB`, `#RRGGBBAA` и `rgb(r, g, b)` в скопированном тексте для визуальной карточки цвета.
    public static func parse(_ raw: String) -> ClipboardParsedColor? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count >= 4, s.count <= 36 else { return nil }

        if s.hasPrefix("#") {
            let hexPart = String(s.dropFirst())
            guard hexPart.allSatisfy({ $0.isHexDigit }) else { return nil }
            if hexPart.count == 3 {
                let chars = Array(hexPart)
                let rHex = String([chars[0], chars[0]])
                let gHex = String([chars[1], chars[1]])
                let bHex = String([chars[2], chars[2]])
                guard let rv = UInt8(rHex, radix: 16),
                      let gv = UInt8(gHex, radix: 16),
                      let bv = UInt8(bHex, radix: 16) else { return nil }
                return ClipboardParsedColor(
                    hex: "#\(rHex.uppercased())\(gHex.uppercased())\(bHex.uppercased())",
                    r: Double(rv) / 255.0,
                    g: Double(gv) / 255.0,
                    b: Double(bv) / 255.0
                )
            } else if hexPart.count == 6 || hexPart.count == 8 {
                let rHex = String(hexPart.prefix(2))
                let gHex = String(hexPart.dropFirst(2).prefix(2))
                let bHex = String(hexPart.dropFirst(4).prefix(2))
                guard let rv = UInt8(rHex, radix: 16),
                      let gv = UInt8(gHex, radix: 16),
                      let bv = UInt8(bHex, radix: 16) else { return nil }
                return ClipboardParsedColor(
                    hex: "#\(rHex.uppercased())\(gHex.uppercased())\(bHex.uppercased())",
                    r: Double(rv) / 255.0,
                    g: Double(gv) / 255.0,
                    b: Double(bv) / 255.0
                )
            }
        }

        let lower = s.lowercased()
        if (lower.hasPrefix("rgb(") || lower.hasPrefix("rgba(")) && lower.hasSuffix(")") {
            guard let openIdx = lower.firstIndex(of: "("),
                  let closeIdx = lower.lastIndex(of: ")") else { return nil }
            let inside = lower[lower.index(after: openIdx)..<closeIdx]
            let parts = inside.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count >= 3,
                  let rv = Int(parts[0]), (0...255).contains(rv),
                  let gv = Int(parts[1]), (0...255).contains(gv),
                  let bv = Int(parts[2]), (0...255).contains(bv) else { return nil }
            return ClipboardParsedColor(
                hex: String(format: "#%02X%02X%02X", rv, gv, bv),
                r: Double(rv) / 255.0,
                g: Double(gv) / 255.0,
                b: Double(bv) / 255.0
            )
        }
        return nil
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

    public var parsedColor: ClipboardParsedColor? {
        ClipboardColorParser.parse(text)
    }

    public var hostLabel: String? {
        guard isURL, let u = URL(string: text), let host = u.host else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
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
    @Published public var filterKind: ClipboardFilterKind = .all
    @Published public var showSnippetsTab: Bool = false
    private var thumbCache: [String: NSImage] = [:]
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
        return history.filter { item in
            let matchesQuery = q.isEmpty || item.text.lowercased().contains(q)
            guard matchesQuery else { return false }
            switch filterKind {
            case .all:
                return true
            case .pinned:
                return item.pinned
            case .text:
                return !item.isURL && item.parsedColor == nil
            case .colors:
                return item.parsedColor != nil
            case .links:
                return item.isURL
            case .images, .shelf:
                return false
            }
        }
    }

    public var filteredImageFiles: [ClipboardFileItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return files.filter { f in
            f.isImageFile && (q.isEmpty || f.name.lowercased().contains(q))
        }
    }

    public var filteredNonImageFiles: [ClipboardFileItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return files.filter { f in
            !f.isImageFile && (q.isEmpty || f.name.lowercased().contains(q))
        }
    }

    public func thumbnail(for path: String) -> NSImage? {
        if let cached = thumbCache[path] { return cached }
        guard let img = NSImage(contentsOfFile: path) else { return nil }
        if thumbCache.count > 36 { thumbCache.removeAll() }
        thumbCache[path] = img
        return img
    }

    /// Принудительный захват текущего содержимого системного буфера по кнопке «+ Захват».
    public func forceCaptureCurrentPasteboard(_ pb: NSPasteboard = .general) {
        lastChangeCount = -1
        lastCapturedImageSignature = 0
        pollGeneralPasteboard(pb)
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
        if files.count > 40 {
            files = Array(files.prefix(40))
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
