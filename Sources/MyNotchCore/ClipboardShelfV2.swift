import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Native AppKit Drag-Out for Text, URLs, #HEX Colors, Screenshots & Multi-Files

public enum UniversalClipPayload {
    case text(String)
    case imageFile(URL)
    case files([URL])
}

/// Нативный AppKit-источник перетаскивания (`NSDraggingSource`) для карточек Буфера обмена 2.0 и Полки:
/// позволяет вытащить мышью прямо из выреза текстовый фрагмент, ссылку, цвет `#HEX`, скриншот или файл
/// напрямую в Apple Notes, Figma, Telegram, Cursor, Safari или иконки приложений в macOS Dock.
public final class UniversalClipDragNSView: NSView, NSDraggingSource {
    public var payload: UniversalClipPayload = .text("")
    public var previewBadge: String = "Clip"
    public var onTap: (() -> Void)?

    private var downEvent: NSEvent?
    private var didStartDrag = false

    public func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .link, .generic, .move] : [.copy, .generic]
    }

    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    public override func resetCursorRects() {
        super.resetCursorRects()
        discardCursorRects()
        addCursorRect(bounds, cursor: .pointingHand)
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

        var dragItems: [NSDraggingItem] = []

        switch payload {
        case .text(let str):
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            let pbItem = NSPasteboardItem()
            pbItem.setString(str, forType: .string)
            if (trimmed.lowercased().hasPrefix("https://") || trimmed.lowercased().hasPrefix("http://")),
               !trimmed.contains(" "),
               let u = URL(string: trimmed) {
                pbItem.setString(u.absoluteString, forType: .URL)
            }
            let item = NSDraggingItem(pasteboardWriter: pbItem)
            let badgeImg = Self.renderTextDragImage(text: trimmed, label: previewBadge)
            let frame = NSRect(
                x: max(0, bounds.midX - badgeImg.size.width * 0.5),
                y: max(0, bounds.midY - badgeImg.size.height * 0.5),
                width: badgeImg.size.width,
                height: badgeImg.size.height
            )
            item.setDraggingFrame(frame, contents: badgeImg)
            dragItems.append(item)

        case .imageFile(let fileURL):
            guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
            let pbItem = NSPasteboardItem()
            pbItem.setString(fileURL.absoluteString, forType: .fileURL)
            if let data = try? Data(contentsOf: fileURL) {
                if fileURL.pathExtension.lowercased() == "png" {
                    pbItem.setData(data, forType: .png)
                } else if let img = NSImage(data: data), let tiff = img.tiffRepresentation {
                    pbItem.setData(tiff, forType: .tiff)
                }
            }
            let item = NSDraggingItem(pasteboardWriter: pbItem)
            let preview = (NSImage(contentsOf: fileURL) ?? NSWorkspace.shared.icon(forFile: fileURL.path))
            let previewCopy = (preview.copy() as? NSImage) ?? preview
            previewCopy.size = NSSize(width: 56, height: 42)
            let frame = NSRect(x: bounds.midX - 28, y: bounds.midY - 21, width: 56, height: 42)
            item.setDraggingFrame(frame, contents: previewCopy)
            dragItems.append(item)

        case .files(let urls):
            let valid = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
            guard !valid.isEmpty else { return }
            for (idx, fileURL) in valid.enumerated() {
                let item = NSDraggingItem(pasteboardWriter: fileURL as NSURL)
                let icon = NSWorkspace.shared.icon(forFile: fileURL.path)
                icon.size = NSSize(width: 32, height: 32)
                let offset = CGFloat(min(idx, 4)) * 3.0
                let frame = NSRect(x: bounds.midX - 16 + offset, y: bounds.midY - 16 - offset, width: 32, height: 32)
                item.setDraggingFrame(frame, contents: icon)
                dragItems.append(item)
            }
        }

        guard !dragItems.isEmpty else { return }
        didStartDrag = true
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

    private static func renderTextDragImage(text: String, label: String) -> NSImage {
        let size = NSSize(width: 148, height: 44)
        let img = NSImage(size: size)
        img.lockFocus()
        let rect = NSRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9)
        NSColor(srgbRed: 0.09, green: 0.10, blue: 0.13, alpha: 0.94).setFill()
        path.fill()
        NSColor(srgbRed: 0.55, green: 0.58, blue: 0.66, alpha: 0.75).setStroke()
        path.lineWidth = 1.0
        path.stroke()

        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 9.0, weight: .bold),
            .foregroundColor: NSColor(srgbRed: 0.72, green: 0.76, blue: 0.84, alpha: 1.0),
        ]
        NSString(string: label).draw(at: NSPoint(x: 9, y: 27), withAttributes: titleAttrs)

        let clean = text.replacingOccurrences(of: "\n", with: " ")
        let snippet = clean.count > 22 ? (String(clean.prefix(21)) + "…") : clean
        let bodyAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.5, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        NSString(string: snippet).draw(at: NSPoint(x: 9, y: 9), withAttributes: bodyAttrs)
        img.unlockFocus()
        return img
    }
}

public struct UniversalClipDragOverlay: NSViewRepresentable {
    public var payload: UniversalClipPayload
    public var previewBadge: String
    public var onTap: (() -> Void)?

    public init(payload: UniversalClipPayload, previewBadge: String = "Clip", onTap: (() -> Void)? = nil) {
        self.payload = payload
        self.previewBadge = previewBadge
        self.onTap = onTap
    }

    public func makeNSView(context: Context) -> UniversalClipDragNSView {
        let v = UniversalClipDragNSView()
        v.payload = payload
        v.previewBadge = previewBadge
        v.onTap = onTap
        return v
    }

    public func updateNSView(_ nsView: UniversalClipDragNSView, context: Context) {
        nsView.payload = payload
        nsView.previewBadge = previewBadge
        nsView.onTap = onTap
    }
}

// MARK: - Spatial Clipboard & Shelf 2.0 Workspace View

public struct SpatialShelfWorkspaceView: View {
    @ObservedObject var m: Model
    @ObservedObject var clip = ClipboardNotesService.shared
    @ObservedObject var tray = FileTrayService.shared
    @ObservedObject var snippets = SnippetsVaultService.shared

    public init(m: Model) {
        self.m = m
    }

    public var body: some View {
        let s = CGFloat(m.uiScale)
        let compactHeader = (m.effectiveExpandedWidth / max(0.85, s)) < 430
        let totalArchivedCount = clip.history.count + clip.files.count

        VStack(alignment: .leading, spacing: 5.5 * s) {
            // Строка 1: Поиск и быстрые действия (не сжимаются на узкой ширине)
            HStack(spacing: 5 * s) {
                HStack(spacing: 4 * s) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 9.5 * s, weight: .semibold))
                        .foregroundColor(IslandPalette.inkMuted)
                    TextField("Поиск клипов, ссылок, #HEX…", text: $clip.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 10 * s))
                        .foregroundColor(IslandPalette.inkPrimary)
                    if !clip.searchQuery.isEmpty {
                        Button {
                            clip.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 9.5 * s))
                                .foregroundColor(IslandPalette.inkMuted)
                        }
                        .buttonStyle(.plain)
                        .background(PointerCursorArea(.pointingHand))
                    }
                }
                .padding(.horizontal, 7 * s)
                .padding(.vertical, 3.8 * s)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 6.5 * s, style: .continuous)
                        .fill(m.theme.cellFillColor)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6.5 * s, style: .continuous)
                                .stroke(m.theme.rimColor.opacity(0.45), lineWidth: 0.75)
                        )
                )

                Button {
                    ClipboardArchiveWindowController.shared.present(model: m)
                } label: {
                    HStack(spacing: 3 * s) {
                        Image(systemName: "rectangle.grid.2x2.fill")
                        if !compactHeader {
                            Text("Весь (\(totalArchivedCount))")
                        } else {
                            Text("\(totalArchivedCount)")
                        }
                    }
                    .font(.system(size: 9.1 * s, weight: .bold))
                    .foregroundColor(IslandPalette.inkPrimary)
                    .padding(.horizontal, 6.5 * s)
                    .padding(.vertical, 3.5 * s)
                    .background(
                        RoundedRectangle(cornerRadius: 6 * s, style: .continuous)
                            .fill(m.theme.cellFillColor)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6 * s, style: .continuous)
                                    .stroke(m.theme.rimColor.opacity(0.55), lineWidth: 0.75)
                            )
                    )
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
                .fixedSize()
                .help("Открыть весь буфер обмена списком (\(totalArchivedCount) записей и файлов)")

                Button {
                    m.toggleDrawer("webdrop")
                } label: {
                    HStack(spacing: 2.5 * s) {
                        Image(systemName: "qrcode")
                        if !compactHeader {
                            Text("С iPhone")
                        }
                    }
                    .font(.system(size: 9.1 * s, weight: .bold))
                    .foregroundColor(m.activeInlineDrawer == "webdrop" ? .black : m.accentColor)
                    .padding(.horizontal, 6.5 * s)
                    .padding(.vertical, 3.5 * s)
                    .background(
                        RoundedRectangle(cornerRadius: 6 * s, style: .continuous)
                            .fill(m.activeInlineDrawer == "webdrop" ? m.accentColor : m.theme.cellFillColor)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6 * s, style: .continuous)
                                    .stroke(m.accentColor.opacity(0.55), lineWidth: 0.75)
                            )
                    )
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
                .fixedSize()
                .help("Приём фото, видео и текста с iPhone по локальному Wi-Fi (QR-код)")

                Button {
                    clip.forceCaptureCurrentPasteboard()
                } label: {
                    HStack(spacing: 2.5 * s) {
                        Image(systemName: "plus")
                        if !compactHeader {
                            Text("Захват")
                        }
                    }
                    .font(.system(size: 9.1 * s, weight: .semibold))
                    .foregroundColor(IslandPalette.inkPrimary)
                    .padding(.horizontal, 6.5 * s)
                    .padding(.vertical, 3.5 * s)
                    .background(
                        RoundedRectangle(cornerRadius: 6 * s, style: .continuous)
                            .fill(m.theme.cellFillColor)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6 * s, style: .continuous)
                                    .stroke(m.theme.rimColor.opacity(0.55), lineWidth: 0.75)
                            )
                    )
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
                .fixedSize()
                .help("Захватить текущий системный буфер обмена прямо сейчас")
            }

            // Строка 2: Полоса категорий без урезания на узком острове
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4 * s) {
                    ForEach(ClipboardFilterKind.allCases) { kind in
                        let active = !clip.showSnippetsTab && clip.filterKind == kind
                        Button {
                            clip.showSnippetsTab = false
                            clip.filterKind = kind
                        } label: {
                            HStack(spacing: 3 * s) {
                                Text(kind.title)
                                if kind == .shelf && !tray.items.isEmpty {
                                    Text(verbatim: String(tray.items.count))
                                        .font(.system(size: 8.5 * s, weight: .bold, design: .monospaced))
                                }
                            }
                            .font(.system(size: 9.4 * s, weight: active ? .bold : .medium))
                            .foregroundColor(active ? .black : IslandPalette.inkSecondary)
                            .padding(.horizontal, 7.5 * s)
                            .padding(.vertical, 3.2 * s)
                            .background(
                                Capsule()
                                    .fill(active ? m.accentColor : m.theme.cellFillColor)
                            )
                        }
                        .buttonStyle(.plain)
                        .background(PointerCursorArea(.pointingHand))
                    }

                    Button {
                        clip.showSnippetsTab.toggle()
                    } label: {
                        Text("Сниппеты")
                            .font(.system(size: 9.4 * s, weight: clip.showSnippetsTab ? .bold : .medium))
                            .foregroundColor(clip.showSnippetsTab ? .black : IslandPalette.inkSecondary)
                            .padding(.horizontal, 7.5 * s)
                            .padding(.vertical, 3.2 * s)
                            .background(
                                Capsule().fill(clip.showSnippetsTab ? m.accentColor : m.theme.cellFillColor)
                            )
                    }
                    .buttonStyle(.plain)
                    .background(PointerCursorArea(.pointingHand))
                }
            }

            if clip.showSnippetsTab {
                snippetsDeck(scale: s)
            } else if clip.filterKind == .shelf {
                trayDeck(scale: s)
            } else {
                cardsCarousel(scale: s)
            }

            // Нижний служебный подвал с действиями, статусом конвертера и подсказкой прямого Drag & Drop
            HStack(spacing: 6 * s) {
                Image(systemName: "hand.draw.fill")
                    .font(.system(size: 9 * s))
                    .foregroundColor(m.accentColor)
                Text(tray.isDraggingNearNotch
                     ? "Отпустите файл в остров, чтобы сохранить на Полку"
                     : (clip.filterKind == .shelf && !tray.statusText.isEmpty
                        ? tray.statusText
                        : "Тяните карточку мышью прямо в Notes, Figma, Telegram или Dock"))
                    .font(.system(size: 8.9 * s, weight: .medium))
                    .foregroundColor(tray.isDraggingNearNotch ? m.accentColor : IslandPalette.inkMuted)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if clip.filterKind == .shelf {
                    if tray.pdfItems.count >= 2 {
                        Button {
                            tray.mergeShelfPDFs()
                        } label: {
                            Text("Склеить PDF (\(tray.pdfItems.count))")
                                .font(.system(size: 8.7 * s, weight: .bold))
                                .foregroundColor(.black)
                                .padding(.horizontal, 6.5 * s)
                                .padding(.vertical, 2.2 * s)
                                .background(Capsule().fill(m.accentColor))
                        }
                        .buttonStyle(.plain)
                        .background(PointerCursorArea(.pointingHand))
                        .help("Объединить все PDF-файлы на Полке в один документ")
                    }
                    if !tray.items.isEmpty {
                        Button("Очистить полку") {
                            tray.clearAll()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 8.9 * s, weight: .semibold))
                        .foregroundColor(IslandPalette.inkSecondary)
                        .background(PointerCursorArea(.pointingHand))
                    }
                } else {
                    if !clip.history.isEmpty || !clip.files.isEmpty {
                        Button("Очистить кроме закреп") {
                            clip.clearHistory(includePinned: false)
                            clip.clearFiles()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 8.9 * s, weight: .semibold))
                        .foregroundColor(IslandPalette.inkSecondary)
                        .background(PointerCursorArea(.pointingHand))
                    }
                }
            }
        }
        .padding(.horizontal, 18 * s)
    }

    @ViewBuilder
    private func cardsCarousel(scale s: CGFloat) -> some View {
        let showImages = (clip.filterKind == .all || clip.filterKind == .images)
        let showOtherFiles = (clip.filterKind == .all)
        let images = showImages ? clip.filteredImageFiles : []
        let otherFiles = showOtherFiles ? clip.filteredNonImageFiles : []
        let texts = clip.filteredHistory

        if images.isEmpty && otherFiles.isEmpty && texts.isEmpty {
            HStack(spacing: 8 * s) {
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 15 * s))
                    .foregroundColor(IslandPalette.inkMuted)
                VStack(alignment: .leading, spacing: 2 * s) {
                    Text("В выбранной категории пока нет записей")
                        .font(.system(size: 10.2 * s, weight: .semibold))
                        .foregroundColor(IslandPalette.inkPrimary)
                    Text("Скопируйте текст, ссылку, цвет #HEX, скриншот ⌘⌃⇧4 или потрясите перетаскиваемый файл мышью")
                        .font(.system(size: 9.0 * s))
                        .foregroundColor(IslandPalette.inkMuted)
                        .lineLimit(2)
                }
                Spacer()
            }
            .padding(.horizontal, 12 * s)
            .padding(.vertical, 14 * s)
            .frame(height: 92 * s)
            .background(
                RoundedRectangle(cornerRadius: 9 * s, style: .continuous)
                    .fill(m.theme.dockFillColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 9 * s, style: .continuous)
                            .stroke(m.theme.rimColor.opacity(0.38), lineWidth: 0.8)
                    )
            )
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7 * s) {
                    ForEach(images) { imgItem in
                        imageClipCard(imgItem, scale: s)
                    }
                    ForEach(otherFiles) { fileItem in
                        fileClipCard(fileItem, scale: s)
                    }
                    ForEach(texts) { entry in
                        textClipCard(entry, scale: s)
                    }
                }
                .padding(.vertical, 2 * s)
            }
            .frame(height: 94 * s)
        }
    }

    private func imageClipCard(_ item: ClipboardFileItem, scale s: CGFloat) -> some View {
        let flashed = clip.copiedFilePathFlash == item.path
        return ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: 4 * s) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6 * s, style: .continuous)
                        .fill(Color.black.opacity(0.35))
                    if let nsImg = clip.thumbnail(for: item.path) {
                        Image(nsImage: nsImg)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 122 * s, height: 56 * s)
                            .clipped()
                            .clipShape(RoundedRectangle(cornerRadius: 6 * s, style: .continuous))
                    } else {
                        Image(systemName: "photo.fill")
                            .font(.system(size: 16 * s))
                            .foregroundColor(IslandPalette.inkMuted)
                    }
                }
                .frame(width: 122 * s, height: 56 * s)

                HStack(spacing: 4 * s) {
                    Image(systemName: flashed ? "checkmark.circle.fill" : "photo.fill")
                        .font(.system(size: 8.8 * s))
                        .foregroundColor(flashed ? IslandPalette.appleGreen : m.accentColor)
                    Text(flashed ? "В буфере" : item.name)
                        .font(.system(size: 9.0 * s, weight: .semibold))
                        .foregroundColor(IslandPalette.inkPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text(item.sizeText)
                        .font(.system(size: 8.2 * s, design: .monospaced))
                        .foregroundColor(IslandPalette.inkMuted)
                        .lineLimit(1)
                }
            }
            .padding(6 * s)
            .frame(width: 134 * s, height: 88 * s)
            .background(
                RoundedRectangle(cornerRadius: 8.5 * s, style: .continuous)
                    .fill(m.theme.cellFillColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8.5 * s, style: .continuous)
                            .stroke(flashed ? IslandPalette.appleGreen : m.theme.rimColor.opacity(0.46), lineWidth: flashed ? 1.2 : 0.8)
                    )
            )
            .overlay(
                UniversalClipDragOverlay(payload: .imageFile(item.url), previewBadge: "ФОТО") {
                    clip.copyFileToPasteboard(item)
                }
            )
            .contextMenu {
                Button("Отправить через AirDrop") { tray.shareURLViaAirDrop(item.url, label: item.name) }
                Button("Показать в Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                Divider()
                Button("Удалить снимок") { clip.removeFile(path: item.path) }
            }

            HStack(spacing: 4 * s) {
                Button {
                    tray.shareURLViaAirDrop(item.url, label: item.name)
                } label: {
                    Image(systemName: "airplayaudio")
                        .font(.system(size: 8.8 * s, weight: .bold))
                        .foregroundColor(m.accentColor)
                        .padding(3.5 * s)
                        .background(Circle().fill(Color.black.opacity(0.72)))
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
                .help("Отправить снимок через AirDrop")

                Button {
                    clip.removeFile(path: item.path)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11 * s))
                        .foregroundColor(IslandPalette.inkPrimary)
                        .background(Circle().fill(Color.black.opacity(0.65)))
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
                .help("Удалить снимок из буфера")
            }
            .padding(5 * s)
        }
    }

    private func fileClipCard(_ item: ClipboardFileItem, scale s: CGFloat) -> some View {
        let flashed = clip.copiedFilePathFlash == item.path
        let icon = AppIconCache.icon(forPath: item.path)
        return ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: 5 * s) {
                HStack(spacing: 6 * s) {
                    Image(nsImage: icon)
                        .resizable()
                        .frame(width: 24 * s, height: 24 * s)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("ФАЙЛ")
                            .font(.system(size: 8.0 * s, weight: .bold, design: .monospaced))
                            .foregroundColor(m.accentColor)
                        Text(item.sizeText)
                            .font(.system(size: 8.4 * s, design: .monospaced))
                            .foregroundColor(IslandPalette.inkMuted)
                    }
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 0)
                Text(flashed ? "Скопировано в буфер" : item.name)
                    .font(.system(size: 9.4 * s, weight: .semibold))
                    .foregroundColor(flashed ? IslandPalette.appleGreen : IslandPalette.inkPrimary)
                    .lineLimit(2)
            }
            .padding(8 * s)
            .frame(width: 132 * s, height: 88 * s, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 8.5 * s, style: .continuous)
                    .fill(m.theme.cellFillColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8.5 * s, style: .continuous)
                            .stroke(flashed ? IslandPalette.appleGreen : m.theme.rimColor.opacity(0.46), lineWidth: 0.8)
                    )
            )
            .overlay(
                UniversalClipDragOverlay(payload: .files([item.url]), previewBadge: "ФАЙЛ") {
                    clip.copyFileToPasteboard(item)
                }
            )
            .contextMenu {
                Button("Отправить через AirDrop") { tray.shareURLViaAirDrop(item.url, label: item.name) }
                Button("Показать в Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                Divider()
                Button("Удалить файл") { clip.removeFile(path: item.path) }
            }

            HStack(spacing: 3.5 * s) {
                Button {
                    tray.shareURLViaAirDrop(item.url, label: item.name)
                } label: {
                    Image(systemName: "airplayaudio")
                        .font(.system(size: 8.8 * s, weight: .bold))
                        .foregroundColor(m.accentColor)
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
                .help("Отправить файл через AirDrop")

                Button {
                    clip.removeFile(path: item.path)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10.5 * s))
                        .foregroundColor(IslandPalette.inkMuted)
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
            }
            .padding(5 * s)
        }
    }

    private func textClipCard(_ entry: ClipboardEntry, scale s: CGFloat) -> some View {
        let flashed = clip.copiedFlashID == entry.id
        let parsedColor = entry.parsedColor
        let badgeLabel: String = parsedColor != nil ? "ЦВЕТ" : (entry.isURL ? (entry.hostLabel ?? "ССЫЛКА") : "ТЕКСТ")
        let badgeIcon: String = parsedColor != nil ? "paintbrush.pointed.fill" : (entry.isURL ? "link" : "doc.text")

        return ZStack(alignment: .topTrailing) {
            VStack(alignment: .leading, spacing: 5 * s) {
                HStack(spacing: 4 * s) {
                    Image(systemName: flashed ? "checkmark.circle.fill" : badgeIcon)
                        .font(.system(size: 8.8 * s, weight: .semibold))
                        .foregroundColor(flashed ? IslandPalette.appleGreen : (entry.pinned ? m.accentColor : IslandPalette.inkMuted))
                    Text(flashed ? "Скопировано" : badgeLabel)
                        .font(.system(size: 8.3 * s, weight: .bold, design: .monospaced))
                        .foregroundColor(flashed ? IslandPalette.appleGreen : IslandPalette.inkMuted)
                        .lineLimit(1)
                    Spacer(minLength: 18 * s)
                }

                if let c = parsedColor {
                    HStack(spacing: 7 * s) {
                        RoundedRectangle(cornerRadius: 5.5 * s, style: .continuous)
                            .fill(Color(red: c.r, green: c.g, blue: c.b))
                            .frame(width: 34 * s, height: 34 * s)
                            .overlay(
                                RoundedRectangle(cornerRadius: 5.5 * s, style: .continuous)
                                    .stroke(Color.white.opacity(0.32), lineWidth: 0.8)
                            )
                        VStack(alignment: .leading, spacing: 2 * s) {
                            Text(c.hex)
                                .font(.system(size: 10.5 * s, weight: .bold, design: .monospaced))
                                .foregroundColor(IslandPalette.inkPrimary)
                            Text(entry.previewLine)
                                .font(.system(size: 8.5 * s, design: .monospaced))
                                .foregroundColor(IslandPalette.inkMuted)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                } else {
                    Text(entry.text.trimmingCharacters(in: .whitespacesAndNewlines))
                        .font(.system(size: 9.4 * s, weight: .medium))
                        .foregroundColor(IslandPalette.inkPrimary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
            }
            .padding(8 * s)
            .frame(width: 152 * s, height: 88 * s, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 8.5 * s, style: .continuous)
                    .fill(m.theme.cellFillColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8.5 * s, style: .continuous)
                            .stroke(
                                flashed ? IslandPalette.appleGreen : (entry.pinned ? m.accentColor.opacity(0.85) : m.theme.rimColor.opacity(0.46)),
                                lineWidth: (flashed || entry.pinned) ? 1.15 : 0.8
                            )
                    )
            )
            .overlay(
                UniversalClipDragOverlay(payload: .text(entry.text), previewBadge: badgeLabel) {
                    clip.copyEntry(entry)
                }
            )

            HStack(spacing: 3 * s) {
                Button {
                    tray.shareTextViaAirDrop(entry.text)
                } label: {
                    Image(systemName: "airplayaudio")
                        .font(.system(size: 8.8 * s, weight: .semibold))
                        .foregroundColor(IslandPalette.inkMuted)
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
                .help("Отправить через AirDrop")

                Button {
                    clip.togglePin(id: entry.id)
                } label: {
                    Image(systemName: entry.pinned ? "pin.fill" : "pin")
                        .font(.system(size: 9.2 * s, weight: .semibold))
                        .foregroundColor(entry.pinned ? m.accentColor : IslandPalette.inkMuted)
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
                .help(entry.pinned ? "Открепить" : "Закрепить карточку")

                Button {
                    clip.removeEntry(id: entry.id)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 9.8 * s))
                        .foregroundColor(IslandPalette.inkMuted)
                }
                .buttonStyle(.plain)
                .background(PointerCursorArea(.pointingHand))
                .help("Удалить запись")
            }
            .padding(6 * s)
        }
        .contextMenu {
            Button("Отправить через AirDrop") { tray.shareTextViaAirDrop(entry.text) }
            Button(entry.pinned ? "Открепить" : "Закрепить") { clip.togglePin(id: entry.id) }
            Divider()
            Button("Удалить запись") { clip.removeEntry(id: entry.id) }
        }
    }

    @ViewBuilder
    private func trayDeck(scale s: CGFloat) -> some View {
        if tray.items.isEmpty {
            HStack(spacing: 8 * s) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 15 * s))
                    .foregroundColor(m.accentColor)
                VStack(alignment: .leading, spacing: 2 * s) {
                    Text("Полка файлов и быстрый AirDrop")
                        .font(.system(size: 10.2 * s, weight: .semibold))
                        .foregroundColor(IslandPalette.inkPrimary)
                    Text("Перетащите файл сюда или выберите его вручную — отсюда он в 1 клик уходит по AirDrop, в PNG/JPG или PDF.")
                        .font(.system(size: 8.9 * s))
                        .foregroundColor(IslandPalette.inkMuted)
                        .lineLimit(2)
                }
                Spacer(minLength: 4 * s)
                VStack(spacing: 4 * s) {
                    Button("Отправить по AirDrop…") {
                        tray.pickFileAndShareViaAirDrop()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 8.7 * s, weight: .bold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 8 * s)
                    .padding(.vertical, 3.5 * s)
                    .background(Capsule().fill(m.accentColor))
                    .background(PointerCursorArea(.pointingHand))

                    Button("Приём AirDrop (Finder)") {
                        tray.openFinderAirDropWindow()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 8.4 * s, weight: .semibold))
                    .foregroundColor(IslandPalette.inkSecondary)
                    .padding(.horizontal, 7 * s)
                    .padding(.vertical, 2.5 * s)
                    .background(Capsule().fill(Color.white.opacity(0.11)))
                    .background(PointerCursorArea(.pointingHand))
                }
            }
            .padding(.horizontal, 12 * s)
            .padding(.vertical, 10 * s)
            .frame(height: 92 * s)
            .background(
                RoundedRectangle(cornerRadius: 9 * s, style: .continuous)
                    .fill(m.theme.dockFillColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 9 * s, style: .continuous)
                            .stroke(tray.isDraggingNearNotch ? m.accentColor : m.theme.rimColor.opacity(0.42), lineWidth: tray.isDraggingNearNotch ? 1.3 : 0.8)
                    )
            )
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7 * s) {
                    ForEach(tray.items) { item in
                        let icon = AppIconCache.icon(forPath: item.path)
                        ZStack(alignment: .topTrailing) {
                            VStack(alignment: .leading, spacing: 4 * s) {
                                HStack(spacing: 5 * s) {
                                    Image(nsImage: icon)
                                        .resizable()
                                        .frame(width: 22 * s, height: 22 * s)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.name)
                                            .font(.system(size: 9.2 * s, weight: .semibold))
                                            .foregroundColor(IslandPalette.inkPrimary)
                                            .lineLimit(1)
                                        Text(item.badge.isEmpty ? item.sizeText : "\(item.sizeText) · \(item.badge)")
                                            .font(.system(size: 8.2 * s, design: .monospaced))
                                            .foregroundColor(IslandPalette.inkMuted)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 10 * s)
                                }
                                .overlay(
                                    UniversalClipDragOverlay(payload: .files([item.url]), previewBadge: "ПОЛКА") {
                                        tray.revealInFinder(item)
                                    }
                                )

                                Spacer(minLength: 0)

                                HStack(spacing: 3.5 * s) {
                                    Button {
                                        tray.shareViaAirDrop(item)
                                    } label: {
                                        Text("AirDrop")
                                            .font(.system(size: 8.3 * s, weight: .semibold))
                                            .foregroundColor(.black)
                                            .padding(.horizontal, 6 * s)
                                            .padding(.vertical, 2.4 * s)
                                            .background(Capsule().fill(m.accentColor))
                                    }
                                    .buttonStyle(.plain)
                                    .background(PointerCursorArea(.pointingHand))

                                    if item.isConvertibleToPNG && item.url.pathExtension.lowercased() != "png" {
                                        Button {
                                            tray.convertItemToPNG(item)
                                        } label: {
                                            Text("PNG")
                                                .font(.system(size: 8.2 * s, weight: .semibold))
                                                .foregroundColor(IslandPalette.inkPrimary)
                                                .padding(.horizontal, 5.5 * s)
                                                .padding(.vertical, 2.4 * s)
                                                .background(Capsule().fill(Color.white.opacity(0.13)))
                                        }
                                        .buttonStyle(.plain)
                                        .background(PointerCursorArea(.pointingHand))
                                        .help("Конвертировать изображение в PNG")
                                    } else if item.isCompressibleImage {
                                        Button {
                                            tray.compressItem(item)
                                        } label: {
                                            Text("JPG")
                                                .font(.system(size: 8.2 * s, weight: .semibold))
                                                .foregroundColor(IslandPalette.inkPrimary)
                                                .padding(.horizontal, 5.5 * s)
                                                .padding(.vertical, 2.4 * s)
                                                .background(Capsule().fill(Color.white.opacity(0.13)))
                                        }
                                        .buttonStyle(.plain)
                                        .background(PointerCursorArea(.pointingHand))
                                        .help("Сжать изображение в компактный JPEG")
                                    }

                                    if item.isExifStrippableImage {
                                        Button {
                                            tray.stripMetadataItem(item)
                                        } label: {
                                            Text("Без EXIF")
                                                .font(.system(size: 8.1 * s, weight: .semibold))
                                                .foregroundColor(IslandPalette.inkPrimary)
                                                .padding(.horizontal, 5.5 * s)
                                                .padding(.vertical, 2.4 * s)
                                                .background(Capsule().fill(Color.white.opacity(0.13)))
                                        }
                                        .buttonStyle(.plain)
                                        .background(PointerCursorArea(.pointingHand))
                                        .help("Удалить EXIF, GPS-координаты и данные камеры")
                                    }
                                }
                            }
                            .padding(8 * s)
                            .frame(width: 178 * s, height: 88 * s, alignment: .topLeading)
                            .background(
                                RoundedRectangle(cornerRadius: 8.5 * s, style: .continuous)
                                    .fill(m.theme.cellFillColor)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8.5 * s, style: .continuous)
                                            .stroke(m.theme.rimColor.opacity(0.46), lineWidth: 0.8)
                                    )
                            )
                            .contextMenu {
                                Button("Отправить через AirDrop") { tray.shareViaAirDrop(item) }
                                if item.isConvertibleToPNG {
                                    Button("Конвертировать в PNG") { tray.convertItemToPNG(item) }
                                }
                                if item.isCompressibleImage {
                                    Button("Сжать в JPEG") { tray.compressItem(item) }
                                }
                                if item.isExifStrippableImage {
                                    Button("Очистить EXIF и GPS-метаданные") { tray.stripMetadataItem(item) }
                                }
                                if item.isPDF && tray.pdfItems.count >= 2 {
                                    Button("Склеить все PDF на Полке (\(tray.pdfItems.count))") { tray.mergeShelfPDFs() }
                                }
                                Divider()
                                Button("Показать в Finder") { tray.revealInFinder(item) }
                                Button("Убрать с полки") { tray.remove(path: item.path) }
                            }

                            Button {
                                tray.remove(path: item.path)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 10 * s))
                                    .foregroundColor(IslandPalette.inkMuted)
                            }
                            .buttonStyle(.plain)
                            .background(PointerCursorArea(.pointingHand))
                            .padding(5 * s)
                        }
                    }
                }
            }
            .frame(height: 94 * s)
        }
    }

    @ViewBuilder
    private func snippetsDeck(scale s: CGFloat) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7 * s) {
                ForEach(snippets.snippets) { sn in
                    snippetCard(sn, scale: s)
                }
            }
        }
        .frame(height: 94 * s)
    }

    private func snippetCard(_ sn: SnippetItem, scale s: CGFloat) -> some View {
        let badge = sn.keyword.isEmpty ? "SNIPPET" : sn.keyword
        return VStack(alignment: .leading, spacing: 4 * s) {
            HStack(spacing: 4 * s) {
                Text(badge)
                    .font(.system(size: 8.8 * s, weight: .bold, design: .monospaced))
                    .foregroundColor(m.accentColor)
                Text(sn.title)
                    .font(.system(size: 9.0 * s, weight: .semibold))
                    .foregroundColor(IslandPalette.inkSecondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            Text(sn.content)
                .font(.system(size: 9.0 * s))
                .foregroundColor(IslandPalette.inkPrimary)
                .lineLimit(3)
            Spacer(minLength: 0)
        }
        .padding(8 * s)
        .frame(width: 156 * s, height: 88 * s, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 8.5 * s, style: .continuous)
                .fill(m.theme.cellFillColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 8.5 * s, style: .continuous)
                        .stroke(m.theme.rimColor.opacity(0.46), lineWidth: 0.8)
                )
        )
        .overlay(
            UniversalClipDragOverlay(payload: .text(sn.content), previewBadge: badge) {
                snippets.copyToPasteboard(sn)
            }
        )
    }
}

// MARK: - Full Clipboard Archive Window (All 200+ History Items, Images & Files)

public enum ClipboardArchiveSelection: Equatable {
    case text(UUID)
    case file(String)
}

public final class ClipboardArchiveState: ObservableObject {
    @Published public var selection: ClipboardArchiveSelection?
}

public final class ClipboardArchiveWindowController {
    public static let shared = ClipboardArchiveWindowController()

    private var window: NSWindow?
    private let archiveState = ClipboardArchiveState()

    public init() {}

    public func present(model: Model) {
        if let firstFile = ClipboardNotesService.shared.filteredImageFiles.first ?? ClipboardNotesService.shared.filteredNonImageFiles.first {
            if archiveState.selection == nil {
                archiveState.selection = .file(firstFile.path)
            }
        } else if let firstText = ClipboardNotesService.shared.filteredHistory.first {
            if archiveState.selection == nil {
                archiveState.selection = .text(firstText.id)
            }
        }

        if let existing = window {
            existing.contentView = NSHostingView(rootView: ClipboardArchiveView(m: model, state: archiveState, onClose: { [weak self] in
                self?.close()
            }))
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 560),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        w.title = "Весь буфер обмена MyNotch"
        w.minSize = NSSize(width: 600, height: 420)
        w.isReleasedWhenClosed = false
        w.center()
        w.contentView = NSHostingView(rootView: ClipboardArchiveView(m: model, state: archiveState, onClose: { [weak self] in
            self?.close()
        }))
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    public func close() {
        window?.orderOut(nil)
    }
}

public struct ClipboardArchiveView: View {
    @ObservedObject var m: Model
    @ObservedObject var state: ClipboardArchiveState
    @ObservedObject var clip = ClipboardNotesService.shared
    @ObservedObject var tray = FileTrayService.shared
    public let onClose: () -> Void

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "dd.MM HH:mm"
        return f
    }()

    public init(m: Model, state: ClipboardArchiveState, onClose: @escaping () -> Void) {
        self.m = m
        self.state = state
        self.onClose = onClose
    }

    public var body: some View {
        let showImages = (clip.filterKind == .all || clip.filterKind == .images)
        let showOtherFiles = (clip.filterKind == .all)
        let images = showImages ? clip.filteredImageFiles : []
        let otherFiles = showOtherFiles ? clip.filteredNonImageFiles : []
        let texts = (clip.filterKind == .shelf) ? [] : clip.filteredHistory
        let allFiles = images + otherFiles
        let totalShown = allFiles.count + texts.count

        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                    TextField("Поиск по всему буферу обмена (до 200 записей и файлов)…", text: $clip.searchQuery)
                        .textFieldStyle(.plain)
                    if !clip.searchQuery.isEmpty {
                        Button {
                            clip.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                        .background(PointerCursorArea(.pointingHand))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.06))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(Color.primary.opacity(0.14), lineWidth: 0.8))
                )

                Button("Захватить буфер") {
                    clip.forceCaptureCurrentPasteboard()
                }
                .background(PointerCursorArea(.pointingHand))

                Button("Очистить кроме закреп") {
                    clip.clearHistory(includePinned: false)
                    clip.clearFiles()
                }
                .background(PointerCursorArea(.pointingHand))
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            HStack(spacing: 6) {
                ForEach(ClipboardFilterKind.allCases.filter { $0 != .shelf }) { kind in
                    let active = clip.filterKind == kind
                    Button {
                        clip.filterKind = kind
                    } label: {
                        Text(kind.title)
                            .font(.system(size: 11.5, weight: active ? .bold : .medium))
                            .foregroundColor(active ? .white : .primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(active ? m.settingsAccentColor : Color.primary.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .background(PointerCursorArea(.pointingHand))
                }
                Spacer()
                Text("Показано: \(totalShown)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            Divider()

            if totalShown == 0 {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 28))
                        .foregroundColor(.secondary)
                    Text("В выбранной категории записей нет")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Скопируйте текст, ссылку, цвет #HEX или скриншот, чтобы они появились в архиве.")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    ScrollView {
                        LazyVStack(spacing: 5) {
                            ForEach(allFiles) { fileItem in
                                archiveFileRow(fileItem)
                            }
                            ForEach(texts) { entry in
                                archiveTextRow(entry)
                            }
                        }
                        .padding(12)
                    }
                    .frame(width: 340)

                    Divider()

                    inspectorPane(texts: texts, files: allFiles)
                }
            }
        }
        .frame(minWidth: 640, minHeight: 440)
    }

    private func archiveFileRow(_ item: ClipboardFileItem) -> some View {
        let selected = state.selection == .file(item.path)
        let isImg = item.isImageFile
        let icon = isImg ? (clip.thumbnail(for: item.path) ?? AppIconCache.icon(forPath: item.path)) : AppIconCache.icon(forPath: item.path)
        return HStack(spacing: 8) {
            Image(nsImage: icon)
                .resizable()
                .scaledToFill()
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                    .lineLimit(1)
                Text("\(isImg ? "ФОТО" : "ФАЙЛ") · \(item.sizeText) · \(Self.dateFormatter.string(from: item.capturedAt))")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? m.settingsAccentColor.opacity(0.15) : Color.primary.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(selected ? m.settingsAccentColor : Color.primary.opacity(0.08), lineWidth: selected ? 1.2 : 0.7)
                )
        )
        .overlay(
            UniversalClipDragOverlay(
                payload: isImg ? .imageFile(item.url) : .files([item.url]),
                previewBadge: isImg ? "ФОТО" : "ФАЙЛ"
            ) {
                state.selection = .file(item.path)
                clip.copyFileToPasteboard(item)
            }
        )
    }

    private func archiveTextRow(_ entry: ClipboardEntry) -> some View {
        let selected = state.selection == .text(entry.id)
        let colorMatch = entry.parsedColor
        let tag = colorMatch != nil ? "ЦВЕТ" : (entry.isURL ? (entry.hostLabel ?? "ССЫЛКА") : "ТЕКСТ")
        return HStack(spacing: 8) {
            if let c = colorMatch {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color(red: c.r, green: c.g, blue: c.b))
                    .frame(width: 24, height: 24)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.primary.opacity(0.25), lineWidth: 0.7))
            } else {
                Image(systemName: entry.isURL ? "link" : "doc.text")
                    .font(.system(size: 12))
                    .foregroundColor(entry.pinned ? m.settingsAccentColor : .secondary)
                    .frame(width: 24, height: 24)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    if entry.pinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9))
                            .foregroundColor(m.settingsAccentColor)
                    }
                    Text(entry.previewLine)
                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                        .lineLimit(2)
                }
                Text("\(tag) · \(Self.dateFormatter.string(from: entry.capturedAt)) · \(entry.text.count) симв.")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? m.settingsAccentColor.opacity(0.15) : Color.primary.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(selected ? m.settingsAccentColor : Color.primary.opacity(0.08), lineWidth: selected ? 1.2 : 0.7)
                )
        )
        .overlay(
            UniversalClipDragOverlay(payload: .text(entry.text), previewBadge: tag) {
                state.selection = .text(entry.id)
                clip.copyEntry(entry)
            }
        )
    }

    @ViewBuilder
    private func inspectorPane(texts: [ClipboardEntry], files: [ClipboardFileItem]) -> some View {
        let selectedFile: ClipboardFileItem? = {
            if case .file(let p) = state.selection { return files.first(where: { $0.path == p }) }
            return nil
        }()
        let selectedText: ClipboardEntry? = {
            if case .text(let id) = state.selection { return texts.first(where: { $0.id == id }) }
            return nil
        }()

        if let f = selectedFile {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(f.name).font(.system(size: 14, weight: .bold)).lineLimit(1)
                    Spacer()
                    Text(f.sizeText).font(.system(size: 11.5, design: .monospaced)).foregroundColor(.secondary)
                }

                if f.isImageFile, let img = clip.thumbnail(for: f.path) ?? NSImage(contentsOfFile: f.path) {
                    Image(nsImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 300)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    Text(f.path)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                }

                Spacer()

                HStack(spacing: 8) {
                    Button(clip.copiedFilePathFlash == f.path ? "Скопировано" : "Копировать") {
                        clip.copyFileToPasteboard(f)
                    }
                    .buttonStyle(.borderedProminent)
                    .background(PointerCursorArea(.pointingHand))

                    Button("AirDrop") {
                        tray.shareURLViaAirDrop(f.url, label: f.name)
                    }
                    .background(PointerCursorArea(.pointingHand))

                    Button("Показать в Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([f.url])
                    }
                    .background(PointerCursorArea(.pointingHand))

                    Spacer()

                    Button("Удалить") {
                        clip.removeFile(path: f.path)
                        state.selection = nil
                    }
                    .background(PointerCursorArea(.pointingHand))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else if let entry = selectedText ?? texts.first {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Запись от \(Self.dateFormatter.string(from: entry.capturedAt))")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(.secondary)
                    Spacer()
                    Text("\(entry.text.count) симв.")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                }

                if let c = entry.parsedColor {
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(red: c.r, green: c.g, blue: c.b))
                            .frame(width: 44, height: 44)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.25), lineWidth: 1))
                        Text(c.hex)
                            .font(.system(size: 16, weight: .bold, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }

                ScrollView {
                    Text(verbatim: entry.text)
                        .font(.system(size: 12.5, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.primary.opacity(0.045))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.primary.opacity(0.11), lineWidth: 0.8))
                )

                HStack(spacing: 8) {
                    Button(clip.copiedFlashID == entry.id ? "Скопировано" : "Копировать") {
                        clip.copyEntry(entry)
                    }
                    .buttonStyle(.borderedProminent)
                    .background(PointerCursorArea(.pointingHand))

                    Button(entry.pinned ? "Открепить" : "Закрепить") {
                        clip.togglePin(id: entry.id)
                    }
                    .background(PointerCursorArea(.pointingHand))

                    Button("AirDrop") {
                        tray.shareTextViaAirDrop(entry.text)
                    }
                    .background(PointerCursorArea(.pointingHand))

                    Spacer()

                    Button("Удалить") {
                        clip.removeEntry(id: entry.id)
                        state.selection = nil
                    }
                    .background(PointerCursorArea(.pointingHand))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            VStack {
                Spacer()
                Text("Выберите запись слева, чтобы увидеть полный текст и действия")
                    .font(.system(size: 12.5))
                    .foregroundColor(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
