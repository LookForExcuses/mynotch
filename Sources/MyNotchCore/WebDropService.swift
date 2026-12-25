import Foundation
import SwiftUI
import AppKit
import Network
import CoreImage
import Darwin

// MARK: - WebDrop Arrival Animation Styles

public enum WebDropArrivalStyle: String, CaseIterable, Identifiable, Codable {
    case slide = "slide"
    case plane = "plane"
    case rainbow = "rainbow"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .slide: return "Слайдер"
        case .plane: return "Ракета"
        case .rainbow: return "Радуга"
        }
    }
}

public enum WebDropPayloadKind: Equatable {
    case file(URL)
    case text(String)
}

// MARK: - Pure Testable HTTP / Multipart Parser

public struct WebDropParsedUpload: Equatable {
    public let filename: String
    public let contentType: String
    public let data: Data
}

public enum WebDropHTTPParser {
    public struct RequestHead: Equatable {
        public let method: String
        public let path: String
        public let queryToken: String?
        public let headerToken: String?
        public let contentType: String
        public let contentLength: Int
        public let headerEndOffset: Int
    }

    public static func parseRequestHead(from buffer: Data) -> RequestHead? {
        let delimiter = Data("\r\n\r\n".utf8)
        guard let range = buffer.range(of: delimiter) else { return nil }
        guard let headerString = String(data: buffer.subdata(in: 0..<range.lowerBound), encoding: .utf8) else {
            return nil
        }
        let lines = headerString.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else { return nil }

        let method = String(parts[0]).uppercased()
        let rawTarget = String(parts[1])
        let comps = URLComponents(string: "http://localhost" + rawTarget)
        let path = comps?.path ?? rawTarget
        let queryToken = comps?.queryItems?.first(where: { $0.name == "token" })?.value

        var contentType = ""
        var contentLength = 0
        var headerToken: String? = nil

        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            switch key {
            case "content-type":
                contentType = val
            case "content-length":
                contentLength = Int(val) ?? 0
            case "x-webdrop-token":
                headerToken = val
            default:
                break
            }
        }

        return RequestHead(
            method: method,
            path: path,
            queryToken: queryToken,
            headerToken: headerToken,
            contentType: contentType,
            contentLength: max(0, contentLength),
            headerEndOffset: range.upperBound
        )
    }

    public static func extractBoundary(from contentType: String) -> String? {
        for segment in contentType.split(separator: ";") {
            let trimmed = segment.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("boundary=") {
                var value = String(trimmed.dropFirst("boundary=".count))
                if value.hasPrefix("\"") && value.hasSuffix("\"") && value.count >= 2 {
                    value = String(value.dropFirst().dropLast())
                }
                return value.isEmpty ? nil : value
            }
        }
        return nil
    }

    public static func parseMultipartFiles(body: Data, boundary: String) -> [WebDropParsedUpload] {
        let marker = Data(("--" + boundary).utf8)
        let headerSep = Data("\r\n\r\n".utf8)
        let crlf = Data("\r\n".utf8)

        var results: [WebDropParsedUpload] = []
        var cursor = 0

        while let start = body.range(of: marker, options: [], in: cursor..<body.count) {
            let afterMarker = start.upperBound
            if afterMarker + 2 <= body.count,
               body[afterMarker] == 45, body[afterMarker + 1] == 45 {
                break // "--" end boundary
            }
            var partHeaderStart = afterMarker
            if partHeaderStart + 2 <= body.count,
               body[partHeaderStart] == 13, body[partHeaderStart + 1] == 10 {
                partHeaderStart += 2
            }
            guard let hdrEnd = body.range(of: headerSep, options: [], in: partHeaderStart..<body.count) else {
                break
            }
            let partHeaderStr = String(data: body.subdata(in: partHeaderStart..<hdrEnd.lowerBound), encoding: .utf8) ?? ""
            let partBodyStart = hdrEnd.upperBound

            guard let nextBoundary = body.range(of: marker, options: [], in: partBodyStart..<body.count) else {
                break
            }
            var partBodyEnd = nextBoundary.lowerBound
            if partBodyEnd >= partBodyStart + 2,
               body.subdata(in: (partBodyEnd - 2)..<partBodyEnd) == crlf {
                partBodyEnd -= 2
            }

            if let filename = parseFilename(fromPartHeaders: partHeaderStr), partBodyEnd >= partBodyStart {
                let ctype = parsePartContentType(fromPartHeaders: partHeaderStr) ?? "application/octet-stream"
                let fileData = body.subdata(in: partBodyStart..<partBodyEnd)
                if !fileData.isEmpty {
                    results.append(WebDropParsedUpload(filename: sanitizeFilename(filename), contentType: ctype, data: fileData))
                }
            }
            cursor = nextBoundary.lowerBound
        }
        return results
    }

    public static func sanitizeFilename(_ raw: String) -> String {
        let last = URL(fileURLWithPath: raw).lastPathComponent
        let cleaned = last.replacingOccurrences(of: #"[^\w\.\-\+\(\) ]"#, with: "_", options: .regularExpression)
        return cleaned.isEmpty ? "drop-\(Int(Date().timeIntervalSince1970)).bin" : cleaned
    }

    private static func parseFilename(fromPartHeaders headers: String) -> String? {
        for line in headers.components(separatedBy: "\r\n") {
            let low = line.lowercased()
            if low.contains("content-disposition:"), let range = line.range(of: "filename=\"") {
                let rest = line[range.upperBound...]
                if let endQuote = rest.firstIndex(of: "\"") {
                    return String(rest[..<endQuote])
                }
            }
        }
        return nil
    }

    private static func parsePartContentType(fromPartHeaders headers: String) -> String? {
        for line in headers.components(separatedBy: "\r\n") {
            if line.lowercased().hasPrefix("content-type:") {
                return line.dropFirst("content-type:".count).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }
}

// MARK: - Local Wi-Fi WebDrop Server & QR Generator

public final class WebDropService: ObservableObject {
    public static let shared = WebDropService()

    @Published public private(set) var isRunning: Bool = false
    @Published public private(set) var port: UInt16 = 0
    @Published public private(set) var localIP: String = "127.0.0.1"
    @Published public private(set) var sessionToken: String = ""
    @Published public private(set) var qrImage: NSImage?
    @Published public private(set) var statusText: String = "Остановлен"
    @Published public private(set) var receivedCount: Int = 0
    @Published public private(set) var lastReceivedLabel: String = ""

    public var arrivalStyle: WebDropArrivalStyle = .slide
    public var hapticStrength: HapticStrength = .light
    public var onFileReceived: ((URL) -> Void)?
    public var onTextReceived: ((String) -> Void)?

    public let dropDirectoryURL: URL
    private var listener: NWListener?
    private let serverQueue = DispatchQueue(label: "io.github.lookforexcuses.mynotch.webdrop")

    public static let defaultDropDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".mynotch/webdrop")

    public init(dropDirectoryURL: URL = WebDropService.defaultDropDirectoryURL) {
        self.dropDirectoryURL = dropDirectoryURL
    }

    public var shareURLString: String {
        guard isRunning, port > 0 else { return "" }
        return "http://\(localIP):\(port)/?token=\(sessionToken)"
    }

    public func toggle() {
        if isRunning { stop() } else { start() }
    }

    public func start() {
        guard !isRunning else { return }
        sessionToken = Self.generateToken()
        localIP = Self.detectLocalWiFiIPv4() ?? "127.0.0.1"
        try? FileManager.default.createDirectory(at: dropDirectoryURL, withIntermediateDirectories: true)

        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params, on: .any)
            l.stateUpdateHandler = { [weak self] state in
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    switch state {
                    case .ready:
                        self.port = l.port?.rawValue ?? 0
                        self.isRunning = self.port > 0
                        self.qrImage = self.isRunning ? Self.makeQRCode(from: self.shareURLString) : nil
                        self.statusText = self.isRunning ? "Готов к приёму с iPhone" : "Порт недоступен"
                    case .failed(let err):
                        self.isRunning = false
                        self.statusText = "Ошибка: \(err.localizedDescription)"
                    case .cancelled:
                        self.isRunning = false
                        self.statusText = "Остановлен"
                    default:
                        break
                    }
                }
            }
            l.newConnectionHandler = { [weak self] conn in
                self?.handleConnection(conn)
            }
            l.start(queue: serverQueue)
            listener = l
        } catch {
            statusText = "Не удалось запустить сервер: \(error.localizedDescription)"
        }
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        port = 0
        qrImage = nil
        statusText = "Остановлен"
    }

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: serverQueue)
        var buffer = Data()

        func receiveMore() {
            conn.receive(minimumIncompleteLength: 1, maximumLength: 262_144) { [weak self] chunk, _, isComplete, error in
                guard let self = self else { conn.cancel(); return }
                if let chunk = chunk, !chunk.isEmpty {
                    buffer.append(chunk)
                }

                if let head = WebDropHTTPParser.parseRequestHead(from: buffer) {
                    let expectedTotal = head.headerEndOffset + head.contentLength
                    if buffer.count >= expectedTotal || head.method == "GET" {
                        let body = buffer.count > head.headerEndOffset
                            ? buffer.subdata(in: head.headerEndOffset..<min(buffer.count, expectedTotal))
                            : Data()
                        self.processHTTPRequest(head: head, body: body, on: conn)
                        return
                    }
                }

                if isComplete || error != nil || buffer.count > 64 * 1024 * 1024 {
                    self.sendResponse(on: conn, status: "400 Bad Request", contentType: "text/plain", body: Data("Bad request".utf8))
                    return
                }
                receiveMore()
            }
        }
        receiveMore()
    }

    private func processHTTPRequest(head: WebDropHTTPParser.RequestHead, body: Data, on conn: NWConnection) {
        let suppliedToken = head.queryToken ?? head.headerToken ?? ""
        guard suppliedToken == sessionToken else {
            sendResponse(on: conn, status: "403 Forbidden", contentType: "text/plain; charset=utf-8", body: Data("Invalid session token".utf8))
            return
        }

        switch (head.method, head.path) {
        case ("GET", "/"):
            let html = Self.mobilePortalHTML(token: sessionToken, macHost: Host.current().localizedName ?? "MacBook")
            sendResponse(on: conn, status: "200 OK", contentType: "text/html; charset=utf-8", body: Data(html.utf8))

        case ("POST", "/upload"):
            guard let boundary = WebDropHTTPParser.extractBoundary(from: head.contentType) else {
                sendResponse(on: conn, status: "400 Bad Request", contentType: "application/json", body: Data("{\"ok\":false}".utf8))
                return
            }
            let files = WebDropHTTPParser.parseMultipartFiles(body: body, boundary: boundary)
            guard !files.isEmpty else {
                sendResponse(on: conn, status: "400 Bad Request", contentType: "application/json", body: Data("{\"ok\":false}".utf8))
                return
            }
            var savedURLs: [URL] = []
            for file in files {
                let target = uniqueTargetURL(filename: file.filename)
                try? file.data.write(to: target, options: .atomic)
                savedURLs.append(target)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.receivedCount += savedURLs.count
                self.lastReceivedLabel = savedURLs.last?.lastPathComponent ?? "Файл"
                for url in savedURLs {
                    self.onFileReceived?(url)
                }
                if let last = savedURLs.last {
                    self.hapticStrength.performTick()
                    WebDropArrivalOverlayController.shared.showArrival(
                        payload: .file(last),
                        style: self.arrivalStyle
                    )
                }
            }
            let json = "{\"ok\":true,\"count\":\(savedURLs.count)}"
            sendResponse(on: conn, status: "200 OK", contentType: "application/json", body: Data(json.utf8))

        case ("POST", "/clipboard"):
            let text = String(data: body, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !text.isEmpty else {
                sendResponse(on: conn, status: "400 Bad Request", contentType: "application/json", body: Data("{\"ok\":false}".utf8))
                return
            }
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.receivedCount += 1
                self.lastReceivedLabel = String(text.prefix(28))
                self.onTextReceived?(text)
                self.hapticStrength.performTick()
                WebDropArrivalOverlayController.shared.showArrival(
                    payload: .text(text),
                    style: self.arrivalStyle
                )
            }
            sendResponse(on: conn, status: "200 OK", contentType: "application/json", body: Data("{\"ok\":true}".utf8))

        default:
            sendResponse(on: conn, status: "404 Not Found", contentType: "text/plain", body: Data("Not found".utf8))
        }
    }

    private func sendResponse(on conn: NWConnection, status: String, contentType: String, body: Data) {
        let header = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n"
        var full = Data(header.utf8)
        full.append(body)
        conn.send(content: full, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    private func uniqueTargetURL(filename: String) -> URL {
        let base = dropDirectoryURL.appendingPathComponent(filename)
        if !FileManager.default.fileExists(atPath: base.path) { return base }
        let stem = base.deletingPathExtension().lastPathComponent
        let ext = base.pathExtension
        let stamp = Int(Date().timeIntervalSince1970)
        let suffix = ext.isEmpty ? "" : ".\(ext)"
        return dropDirectoryURL.appendingPathComponent("\(stem)-\(stamp)\(suffix)")
    }

    public static func makeQRCode(from string: String, scale: CGFloat = 6) -> NSImage? {
        guard !string.isEmpty,
              let data = string.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let transformed = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let rep = NSCIImageRep(ciImage: transformed)
        let img = NSImage(size: rep.size)
        img.addRepresentation(rep)
        return img
    }

    public static func detectLocalWiFiIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var fallback: String?
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0 && (flags & IFF_LOOPBACK) == 0
            if isUp, let addr = current.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: hostname)
                    let ifName = String(cString: current.pointee.ifa_name)
                    if ifName == "en0" { return ip }
                    if fallback == nil && !ip.hasPrefix("169.254.") { fallback = ip }
                }
            }
            ptr = current.pointee.ifa_next
        }
        return fallback
    }

    private static func generateToken() -> String {
        let chars = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        return String((0..<6).map { _ in chars.randomElement()! })
    }

    private static func mobilePortalHTML(token: String, macHost: String) -> String {
        """
        <!doctype html>
        <html lang="ru">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
        <title>MyNotch WebDrop → \(macHost)</title>
        <style>
          body{margin:0;font-family:-apple-system,BlinkMacSystemFont,sans-serif;background:#07080a;color:#f4f4f6;display:flex;min-height:100vh;align-items:center;justify-content:center;padding:20px;box-sizing:border-box}
          .card{width:100%;max-width:400px;background:#111216;border:1px solid #2b2e38;border-radius:22px;padding:22px;box-sizing:border-box}
          h1{margin:0 0 6px;font-size:20px}
          p{margin:0 0 18px;color:#9da3b0;font-size:14px}
          .btn{display:block;width:100%;padding:15px;border-radius:14px;border:0;font-size:16px;font-weight:700;cursor:pointer;text-align:center;box-sizing:border-box}
          .primary{background:#3ae36b;color:#050608;margin-bottom:12px}
          .secondary{background:#1d2028;color:#f4f4f6;margin-top:8px}
          textarea{width:100%;min-height:84px;background:#0b0c10;color:#f4f4f6;border:1px solid #2b2e38;border-radius:12px;padding:12px;font-size:15px;box-sizing:border-box;resize:vertical}
          #status{margin-top:14px;font-size:14px;color:#3ae36b;min-height:20px;text-align:center}
          input[type=file]{display:none}
        </style>
        </head>
        <body>
        <div class="card">
          <h1>MyNotch WebDrop</h1>
          <p>Локальная отправка фото, видео и текста прямо на <b>\(macHost)</b> по Wi-Fi (без AirDrop и iCloud)</p>
          <label class="btn primary">Выбрать фото или файл
            <input id="files" type="file" multiple accept="image/*,video/*,*/*">
          </label>
          <textarea id="clip" placeholder="Вставьте текст или ссылку для буфера обмена Mac…"></textarea>
          <button class="btn secondary" onclick="sendText()">Отправить в буфер Mac</button>
          <div id="status"></div>
        </div>
        <script>
        const tok = "\(token)";
        const st = document.getElementById('status');
        document.getElementById('files').addEventListener('change', async (e) => {
          const fl = e.target.files;
          if (!fl || !fl.length) return;
          st.textContent = 'Отправка (' + fl.length + ')…';
          const fd = new FormData();
          for (const f of fl) fd.append('file', f, f.name);
          const r = await fetch('/upload?token=' + tok, { method: 'POST', body: fd });
          st.textContent = r.ok ? 'Доставлено на Полку MyNotch' : 'Ошибка отправки';
          e.target.value = '';
        });
        async function sendText() {
          const v = document.getElementById('clip').value.trim();
          if (!v) return;
          st.textContent = 'Отправка текста…';
          const r = await fetch('/clipboard?token=' + tok, { method: 'POST', body: v });
          st.textContent = r.ok ? 'Скопировано в буфер Mac' : 'Ошибка отправки';
          if (r.ok) document.getElementById('clip').value = '';
        }
        </script>
        </body>
        </html>
        """
    }
}

// MARK: - Right-Edge Arrival Animation Overlay (Canopy Portal Style)

public final class WebDropArrivalOverlayController {
    public static let shared = WebDropArrivalOverlayController()

    private var panel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?

    private init() {}

    public func showArrival(payload: WebDropPayloadKind, style: WebDropArrivalStyle, screen: NSScreen? = NSScreen.main ?? NSScreen.screens.first) {
        guard let scr = screen else { return }
        dismissWorkItem?.cancel()

        let cardSize = NSSize(width: 210, height: 112)
        let targetFrame = NSRect(
            x: scr.visibleFrame.maxX - cardSize.width - 14,
            y: scr.visibleFrame.midY - cardSize.height * 0.5,
            width: cardSize.width,
            height: cardSize.height
        )

        let p: NSPanel = panel ?? {
            let np = NSPanel(
                contentRect: targetFrame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            np.level = .statusBar + 3
            np.backgroundColor = .clear
            np.isOpaque = false
            np.hasShadow = true
            np.ignoresMouseEvents = true
            np.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel = np
            return np
        }()

        p.contentView = NSHostingView(rootView: WebDropArrivalCardView(payload: payload, style: style))
        var startFrame = targetFrame
        startFrame.origin.x = scr.visibleFrame.maxX + 20
        p.setFrame(startFrame, display: true)
        p.alphaValue = 0
        p.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            p.animator().setFrame(targetFrame, display: true)
            p.animator().alphaValue = 1
        }

        let item = DispatchWorkItem { [weak self] in
            self?.hide()
        }
        dismissWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4, execute: item)
    }

    public func hide() {
        guard let p = panel, p.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.22
            p.animator().alphaValue = 0
        }, completionHandler: {
            p.orderOut(nil)
        })
    }
}

private struct WebDropArrivalCardView: View {
    let payload: WebDropPayloadKind
    let style: WebDropArrivalStyle

    var body: some View {
        let thumb: NSImage? = {
            if case .file(let url) = payload {
                if let img = NSImage(contentsOf: url) { return img }
                return NSWorkspace.shared.icon(forFile: url.path)
            }
            return nil
        }()
        let titleText: String = {
            switch payload {
            case .file(let url): return url.lastPathComponent
            case .text(let s): return s
            }
        }()
        let accent: Color = {
            switch style {
            case .slide: return Color(red: 0.23, green: 0.89, blue: 0.42)
            case .plane: return Color(red: 0.40, green: 0.71, blue: 1.0)
            case .rainbow: return Color(red: 0.98, green: 0.56, blue: 0.82)
            }
        }()

        HStack(spacing: 10) {
            if let img = thumb {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 58, height: 74)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                Image(systemName: "doc.on.clipboard.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(accent)
                    .frame(width: 50, height: 74)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: style == .plane ? "paperplane.fill" : (style == .rainbow ? "sparkles" : "iphone.and.arrow.forward"))
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(accent)
                    Text("WebDrop")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(accent)
                }
                Text(titleText)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(.white)
                    .lineLimit(2)
                Text("На Полке MyNotch")
                    .font(.system(size: 9.5))
                    .foregroundColor(.white.opacity(0.62))
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(red: 0.06, green: 0.07, blue: 0.10).opacity(0.95))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(
                            style == .rainbow
                                ? LinearGradient(colors: [.pink, .orange, .green, .blue], startPoint: .topLeading, endPoint: .bottomTrailing)
                                : LinearGradient(colors: [accent.opacity(0.85), accent.opacity(0.25)], startPoint: .top, endPoint: .bottom),
                            lineWidth: 1.4
                        )
                )
        )
    }
}
