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

/// Управляет быстрым зеркалом с фронтальной камеры: включает камеру строго на время открытой панели зеркала.
public final class CameraMirrorService: ObservableObject {
    public static let shared = CameraMirrorService()

    @Published public private(set) var isRunning: Bool = false
    @Published public private(set) var permission: MirrorPermissionState = .idle
    @Published public private(set) var cameraName: String = ""

    public let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "io.github.lookforexcuses.mynotch.mirror")
    private var configured = false

    public init() {}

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

    private func activateSession() {
        permission = .authorized
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if !self.configured {
                self.session.beginConfiguration()
                self.session.sessionPreset = .medium
                let discovery = AVCaptureDevice.DiscoverySession(
                    deviceTypes: [.builtInWideAngleCamera, .externalUnknown],
                    mediaType: .video,
                    position: .unspecified
                )
                guard let cam = discovery.devices.first ?? AVCaptureDevice.default(for: .video),
                      let input = try? AVCaptureDeviceInput(device: cam),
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
                self.configured = true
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
