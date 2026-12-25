import Foundation
import SwiftUI
import AppKit
import CoreImage
import AVFoundation
#if canImport(Vision)
import Vision
#endif

// MARK: - Haptic Strength Performer

public extension HapticStrength {
    func performTick() {
        switch self {
        case .off:
            return
        case .light:
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        case .hard:
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        }
    }
}

// MARK: - Stage Mode Depth Effect & Foreground Mask Service (macOS 14+ Vision + macwalls sync)

public final class StageDepthMaskService: ObservableObject {
    public static let shared = StageDepthMaskService()

    @Published public var backgroundImage: NSImage?
    @Published public var foregroundMaskImage: NSImage?
    @Published public var motionVideoURL: URL?
    @Published public var activePresetTitle: String = ""
    @Published public var isProcessing: Bool = false

    public let depthDirectoryURL: URL

    public static let defaultDepthDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".mynotch/stage-depth")

    public init(depthDirectoryURL: URL = StageDepthMaskService.defaultDepthDirectoryURL) {
        self.depthDirectoryURL = depthDirectoryURL
        loadSavedDepthPairIfAvailable()
    }

    public var hasDepthPair: Bool {
        backgroundImage != nil && foregroundMaskImage != nil
    }

    /// Ищет сохранённую пару обоев и маски переднего плана (`current.png` + `current.depth-mask.png`) в `~/.mynotch/stage-depth/`.
    public func loadSavedDepthPairIfAvailable() {
        let bgURL = depthDirectoryURL.appendingPathComponent("current.png")
        let maskURL = depthDirectoryURL.appendingPathComponent("current.depth-mask.png")
        let videoURL = depthDirectoryURL.appendingPathComponent("current-motion.mp4")
        if let bg = NSImage(contentsOf: bgURL), let mask = NSImage(contentsOf: maskURL) {
            backgroundImage = bg
            foregroundMaskImage = mask
            activePresetTitle = "macwalls / Свой фон"
        }
        if FileManager.default.fileExists(atPath: videoURL.path) {
            motionVideoURL = videoURL
            if activePresetTitle.isEmpty {
                activePresetTitle = "Motion Video"
            }
        }
    }

    public func applyMotionVideo(from sourceURL: URL) {
        try? FileManager.default.createDirectory(at: depthDirectoryURL, withIntermediateDirectories: true)
        let target = depthDirectoryURL.appendingPathComponent("current-motion.mp4")
        try? FileManager.default.removeItem(at: target)
        try? FileManager.default.copyItem(at: sourceURL, to: target)
        if FileManager.default.fileExists(atPath: target.path) {
            motionVideoURL = target
        }
    }

    public func clearMotionVideo() {
        motionVideoURL = nil
        try? FileManager.default.removeItem(at: depthDirectoryURL.appendingPathComponent("current-motion.mp4"))
    }

    public func pickMotionVideo() {
        let panel = NSOpenPanel()
        panel.title = "Выберите видео-обои (MP4 / MOV) для Stage Mode и Lock Desk"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        applyMotionVideo(from: url)
    }

    /// Применяет пару (обои + маска переднего плана) и сохраняет её для повторного запуска Stage Mode.
    public func applyDepthPair(background: NSImage, mask: NSImage, title: String) {
        backgroundImage = background
        foregroundMaskImage = mask
        activePresetTitle = title

        try? FileManager.default.createDirectory(at: depthDirectoryURL, withIntermediateDirectories: true)
        if let bgData = Self.pngData(for: background) {
            try? bgData.write(to: depthDirectoryURL.appendingPathComponent("current.png"), options: .atomic)
        }
        if let maskData = Self.pngData(for: mask) {
            try? maskData.write(to: depthDirectoryURL.appendingPathComponent("current.depth-mask.png"), options: .atomic)
        }
    }

    public func clearSavedDepthPair() {
        backgroundImage = nil
        foregroundMaskImage = nil
        activePresetTitle = ""
        try? FileManager.default.removeItem(at: depthDirectoryURL.appendingPathComponent("current.png"))
        try? FileManager.default.removeItem(at: depthDirectoryURL.appendingPathComponent("current.depth-mask.png"))
    }

    /// Открывает выбор фото/обоев с диска и автоматически вырезает объект переднего плана для Depth-часов.
    public func pickAndGenerateStageWallpaper() {
        let panel = NSOpenPanel()
        panel.title = "Выберите обои для Depth-часов в Stage Mode"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url, let img = NSImage(contentsOf: url) else { return }

        isProcessing = true
        let fileTitle = url.deletingPathExtension().lastPathComponent
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let mask = Self.generateForegroundMask(from: img)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isProcessing = false
                if let mask = mask {
                    self.applyDepthPair(background: img, mask: mask, title: fileTitle)
                }
            }
        }
    }

    /// Нативно вырезает передний план из `NSImage` (на macOS 14+ через `VNGenerateForegroundInstanceMaskRequest`,
    /// с аккуратным fallback через центральную маску резкости для macOS 13 / headless-сред).
    public static func generateForegroundMask(from image: NSImage) -> NSImage? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        #if canImport(Vision)
        if #available(macOS 14.0, *) {
            let request = VNGenerateForegroundInstanceMaskRequest()
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
                if let result = request.results?.first {
                    let maskedBuffer = try result.generateMaskedImage(
                        ofInstances: result.allInstances,
                        from: handler,
                        croppedToInstancesExtent: false
                    )
                    let ciImage = CIImage(cvPixelBuffer: maskedBuffer)
                    let ciCtx = CIContext(options: nil)
                    if let outCG = ciCtx.createCGImage(ciImage, from: ciImage.extent) {
                        return NSImage(cgImage: outCG, size: NSSize(width: outCG.width, height: outCG.height))
                    }
                }
            } catch {
                // Fallback ниже
            }
        }
        #endif
        return fallbackCenterForegroundMask(from: cgImage)
    }

    private static func fallbackCenterForegroundMask(from cgImage: CGImage) -> NSImage? {
        let w = cgImage.width
        let h = cgImage.height
        guard w > 0, h > 0 else { return nil }
        let ci = CIImage(cgImage: cgImage)
        let center = CIVector(x: CGFloat(w) * 0.5, y: CGFloat(h) * 0.38)
        guard let radial = CIFilter(name: "CIRadialGradient", parameters: [
            "inputCenter": center,
            "inputRadius0": CGFloat(min(w, h)) * 0.22,
            "inputRadius1": CGFloat(min(w, h)) * 0.45,
            "inputColor0": CIColor(red: 1, green: 1, blue: 1, alpha: 1),
            "inputColor1": CIColor(red: 0, green: 0, blue: 0, alpha: 0),
        ])?.outputImage?.cropped(to: ci.extent),
              let blended = CIFilter(name: "CIBlendWithAlphaMask", parameters: [
                  kCIInputImageKey: ci,
                  kCIInputMaskImageKey: radial,
              ])?.outputImage else {
            return nil
        }
        let ctx = CIContext(options: nil)
        guard let outCG = ctx.createCGImage(blended, from: ci.extent) else { return nil }
        return NSImage(cgImage: outCG, size: NSSize(width: w, height: h))
    }

    private static func pngData(for image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}

// MARK: - Round Bottom Screen Corners (Click-Through Overlay)

private final class BottomCornerMaskView: NSView {
    var corner: RoundBottomCornersMath.Corner = .bottomLeft
    var radius: CGFloat = 14

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.clear.setFill()
        dirtyRect.fill()

        let r = min(radius, min(bounds.width, bounds.height))
        guard r > 0 else { return }

        switch corner {
        case .bottomLeft:
            let rectPath = NSBezierPath(rect: NSRect(x: 0, y: 0, width: r, height: r))
            let quarter = NSBezierPath()
            quarter.move(to: NSPoint(x: r, y: r))
            quarter.line(to: NSPoint(x: 0, y: r))
            quarter.appendArc(withCenter: NSPoint(x: r, y: r), radius: r, startAngle: 180, endAngle: 270, clockwise: false)
            quarter.close()
            rectPath.append(quarter.reversed)
            NSColor.black.setFill()
            rectPath.fill()

        case .bottomRight:
            let rectPath = NSBezierPath(rect: NSRect(x: bounds.maxX - r, y: 0, width: r, height: r))
            let quarter = NSBezierPath()
            quarter.move(to: NSPoint(x: bounds.maxX - r, y: r))
            quarter.line(to: NSPoint(x: bounds.maxX - r, y: 0))
            quarter.appendArc(withCenter: NSPoint(x: bounds.maxX - r, y: r), radius: r, startAngle: 270, endAngle: 360, clockwise: false)
            quarter.close()
            rectPath.append(quarter.reversed)
            NSColor.black.setFill()
            rectPath.fill()
        }
    }
}

public final class RoundBottomCornersController {
    public static let shared = RoundBottomCornersController()

    private var leftPanel: NSPanel?
    private var rightPanel: NSPanel?
    private var lastScreenFrame: NSRect = .zero
    private var lastRadius: CGFloat = 0

    private init() {}

    public func sync(enabled: Bool, screen: NSScreen?, radius: CGFloat = 14, autoHideInGames: Bool = true) {
        guard enabled, let scr = screen else {
            hide()
            return
        }
        let geom = RoundBottomCornersMath.frames(for: scr.frame, radius: radius)
        let behavior: NSWindow.CollectionBehavior = autoHideInGames
            ? [.canJoinAllSpaces, .stationary, .fullScreenNone]
            : [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let lp = ensurePanel(&leftPanel, corner: .bottomLeft, frame: geom.left, radius: geom.clampedRadius, behavior: behavior)
        let rp = ensurePanel(&rightPanel, corner: .bottomRight, frame: geom.right, radius: geom.clampedRadius, behavior: behavior)

        if lastScreenFrame != scr.frame || abs(lastRadius - geom.clampedRadius) > 0.25 {
            lp.setFrame(geom.left, display: true)
            rp.setFrame(geom.right, display: true)
            (lp.contentView as? BottomCornerMaskView)?.radius = geom.clampedRadius
            (rp.contentView as? BottomCornerMaskView)?.radius = geom.clampedRadius
            lp.contentView?.needsDisplay = true
            rp.contentView?.needsDisplay = true
            lastScreenFrame = scr.frame
            lastRadius = geom.clampedRadius
        }
        if !lp.isVisible { lp.orderFrontRegardless() }
        if !rp.isVisible { rp.orderFrontRegardless() }
    }

    public func hide() {
        leftPanel?.orderOut(nil)
        rightPanel?.orderOut(nil)
    }

    private func ensurePanel(
        _ slot: inout NSPanel?,
        corner: RoundBottomCornersMath.Corner,
        frame: NSRect,
        radius: CGFloat,
        behavior: NSWindow.CollectionBehavior
    ) -> NSPanel {
        if let existing = slot {
            if existing.collectionBehavior != behavior {
                existing.collectionBehavior = behavior
            }
            return existing
        }
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar + 1
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = behavior
        let view = BottomCornerMaskView(frame: NSRect(origin: .zero, size: frame.size))
        view.corner = corner
        view.radius = radius
        panel.contentView = view
        slot = panel
        return panel
    }
}

// MARK: - Looping Motion Wallpaper View (AVQueuePlayer + AVPlayerLooper)

private final class PlayerLayerHostView: NSView {
    let playerLayer = AVPlayerLayer()
    var looper: AVPlayerLooper?
    var queuePlayer: AVQueuePlayer?
    var currentURL: URL?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        playerLayer.videoGravity = .resizeAspectFill
        layer?.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layout() {
        super.layout()
        playerLayer.frame = bounds
    }

    func configure(url: URL, isPlaying: Bool, slowWhenPaused: Bool) {
        if currentURL != url {
            currentURL = url
            let item = AVPlayerItem(url: url)
            let qp = AVQueuePlayer()
            qp.isMuted = true
            let lp = AVPlayerLooper(player: qp, templateItem: item)
            queuePlayer = qp
            looper = lp
            playerLayer.player = qp
        }
        guard let qp = queuePlayer else { return }
        if isPlaying {
            if qp.rate != 1.0 { qp.rate = 1.0 }
        } else if slowWhenPaused {
            if qp.rate != 0.0 { qp.pause() }
        } else {
            qp.pause()
        }
    }
}

public struct StageVideoLoopView: NSViewRepresentable {
    public let url: URL
    public let isPlaying: Bool
    public var slowWhenPaused: Bool = true

    public init(url: URL, isPlaying: Bool, slowWhenPaused: Bool = true) {
        self.url = url
        self.isPlaying = isPlaying
        self.slowWhenPaused = slowWhenPaused
    }

    public func makeNSView(context: Context) -> NSView {
        let host = PlayerLayerHostView()
        host.configure(url: url, isPlaying: isPlaying, slowWhenPaused: slowWhenPaused)
        return host
    }

    public func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? PlayerLayerHostView)?.configure(url: url, isPlaying: isPlaying, slowWhenPaused: slowWhenPaused)
    }
}
