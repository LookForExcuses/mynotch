import Foundation
import SwiftUI
import AppKit
import AVFoundation

public enum MirrorPermissionState: String, Equatable {
    case idle
    case authorized
    case denied
    case unavailable
}

public struct VideoCameraCandidate: Equatable {
    public let uniqueID: String
    public let localizedName: String
    public let manufacturer: String
    public let isBuiltIn: Bool
    public let isFrontPosition: Bool

    public init(
        uniqueID: String,
        localizedName: String,
        manufacturer: String,
        isBuiltIn: Bool,
        isFrontPosition: Bool = false
    ) {
        self.uniqueID = uniqueID
        self.localizedName = localizedName
        self.manufacturer = manufacturer
        self.isBuiltIn = isBuiltIn
        self.isFrontPosition = isFrontPosition
    }

    /// Распознаёт программные виртуальные камеры (OBS Virtual Camera, NDI, Snap Camera, CamTwist, ManyCam и др.),
    /// которые остаются в системе после удаления приложений и показывают заглушку вместо живого лица.
    public var isVirtualCamera: Bool {
        let hay = "\(localizedName) \(manufacturer)".lowercased()
        let virtualTokens = [
            "obs virtual",
            "obs project",
            "obs-camera",
            "virtual camera",
            "virtualcam",
            "camtwist",
            "snap camera",
            "manycam",
            "ndi video",
            "mmhmm",
        ]
        return virtualTokens.contains { hay.contains($0) }
    }
}

/// Управляет быстрым зеркалом с фронтальной камеры: игнорирует виртуальные заглушки (OBS и др.) и включает физическую камеру строго на время открытой панели.
public final class CameraMirrorService: ObservableObject {
    public static let shared = CameraMirrorService()

    @Published public private(set) var isRunning: Bool = false
    @Published public private(set) var permission: MirrorPermissionState = .idle
    @Published public private(set) var cameraName: String = ""

    public let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "io.github.lookforexcuses.mynotch.mirror")
    private var activeDeviceID: String?

    public init() {}

    /// Выбирает лучшую физическую камеру:
    /// 1) Встроенная фронтальная FaceTime HD Camera (MacBook)
    /// 2) Внешняя физическая веб-камера / Studio Display (если крышка MacBook закрыта при работе с 4K-монитором)
    /// Виртуальные камеры (OBS Virtual Camera и др.) полностью исключаются.
    public static func selectPreferredCameraID(from candidates: [VideoCameraCandidate]) -> String? {
        let physical = candidates.filter { !$0.isVirtualCamera }
        guard !physical.isEmpty else { return nil }
        if let frontBuiltIn = physical.first(where: { $0.isBuiltIn && $0.isFrontPosition }) {
            return frontBuiltIn.uniqueID
        }
        if let anyBuiltIn = physical.first(where: { $0.isBuiltIn }) {
            return anyBuiltIn.uniqueID
        }
        return physical.first?.uniqueID
    }

    public func startMirror() {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            activateSession()
        case .notDetermined:
            NSApp.activate(ignoringOtherApps: true)
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.activateSession()
                    } else {
                        self?.permission = .denied
                    }
                }
            }
        case .denied, .restricted:
            permission = .denied
        @unknown default:
            permission = .denied
        }
    }

    private static func discoverVideoDevices() -> [AVCaptureDevice] {
        var types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera]
        if #available(macOS 14.0, *) {
            types.append(.external)
        } else {
            types.append(.externalUnknown)
        }
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: types,
            mediaType: .video,
            position: .unspecified
        )
        return discovery.devices
    }

    private func activateSession() {
        permission = .authorized
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            let devices = Self.discoverVideoDevices()
            let candidates = devices.map { dev in
                VideoCameraCandidate(
                    uniqueID: dev.uniqueID,
                    localizedName: dev.localizedName,
                    manufacturer: dev.manufacturer,
                    isBuiltIn: dev.deviceType == .builtInWideAngleCamera,
                    isFrontPosition: dev.position == .front
                )
            }

            guard let chosenID = Self.selectPreferredCameraID(from: candidates),
                  let cam = devices.first(where: { $0.uniqueID == chosenID }) else {
                DispatchQueue.main.async {
                    self.permission = .unavailable
                    self.isRunning = false
                }
                return
            }

            if self.activeDeviceID != cam.uniqueID || self.session.inputs.isEmpty {
                self.session.beginConfiguration()
                self.session.sessionPreset = .medium
                for oldInput in self.session.inputs {
                    self.session.removeInput(oldInput)
                }
                guard let input = try? AVCaptureDeviceInput(device: cam),
                      self.session.canAddInput(input) else {
                    self.session.commitConfiguration()
                    DispatchQueue.main.async {
                        self.permission = .unavailable
                        self.isRunning = false
                    }
                    return
                }
                self.session.addInput(input)
                self.session.commitConfiguration()
                self.activeDeviceID = cam.uniqueID
                let title = cam.localizedName
                DispatchQueue.main.async { self.cameraName = title }
            }

            if !self.session.isRunning {
                self.session.startRunning()
            }
            DispatchQueue.main.async {
                self.isRunning = true
            }
        }
    }

    public func stopMirror() {
        guard isRunning || session.isRunning else { return }
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
            DispatchQueue.main.async {
                self.isRunning = false
            }
        }
    }

    public func openCameraPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
            NSWorkspace.shared.open(url)
        }
    }
}

public final class MirroredPreviewNSView: NSView {
    private let previewLayer = AVCaptureVideoPreviewLayer()

    public init(session: AVCaptureSession) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        previewLayer.session = session
        previewLayer.videoGravity = .resizeAspectFill
        layer?.addSublayer(previewLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.frame = bounds
        if let conn = previewLayer.connection, conn.isVideoMirroringSupported {
            conn.automaticallyAdjustsVideoMirroring = false
            conn.isVideoMirrored = true
        }
        CATransaction.commit()
    }
}

public struct CameraMirrorPreviewView: NSViewRepresentable {
    public let session: AVCaptureSession

    public init(session: AVCaptureSession) {
        self.session = session
    }

    public func makeNSView(context: Context) -> MirroredPreviewNSView {
        MirroredPreviewNSView(session: session)
    }

    public func updateNSView(_ nsView: MirroredPreviewNSView, context: Context) {
        nsView.needsLayout = true
    }
}
