import Foundation
import AppKit
import CoreAudio
import AudioToolbox
import CoreGraphics

public enum SystemHUDKind: String, Equatable {
    case volume
    case muted
    case brightness
    case lowBattery
    case agentAlert
    case updateAvailable

    public var symbolName: String {
        switch self {
        case .volume: return "speaker.wave.2.fill"
        case .muted: return "speaker.slash.fill"
        case .brightness: return "sun.max.fill"
        case .lowBattery: return "battery.25"
        case .agentAlert: return "terminal.fill"
        case .updateAvailable: return "arrow.down.circle.fill"
        }
    }
}

public struct SystemHUDOverlay: Equatable {
    public let kind: SystemHUDKind
    public let level: Double // 0.0...1.0
    public let title: String

    public init(kind: SystemHUDKind, level: Double, title: String) {
        self.kind = kind
        self.level = min(1.0, max(0.0, level))
        self.title = title
    }
}

/// Отслеживает системную громкость, яркость встроенного экрана, активность микрофона (таймер звонка)
/// и предупреждения о низком заряде Bluetooth-гаджетов (<= 15%).
public final class SystemHUDService: ObservableObject {
    public static let shared = SystemHUDService()

    @Published public var activeHUD: SystemHUDOverlay?
    @Published public var micInUse: Bool = false
    @Published public var callSeconds: Int = 0
    @Published public var currentVolume: Double = 0.65
    @Published public var isMuted: Bool = false
    @Published public var currentBrightness: Double = 0.75

    public var onHUDVisibilityChange: (() -> Void)?

    private var outputDeviceID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private var lastVolume: Float = -1
    private var lastMuted: Bool = false
    private var lastBrightness: Float = -1
    private var lastHapticStepVolume: Int = -1
    private var lastHapticStepBrightness: Int = -1
    private var suppressHUDUntil: Date = .distantPast
    private var brightnessTimer: Timer?
    private var hideWorkItem: DispatchWorkItem?
    private var warnedLowBatteryIDs: Set<String> = []
    private var micActiveStreak: Int = 0

    private typealias GetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private lazy var displayServicesGetBrightness: GetBrightnessFn? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let sym = dlsym(handle, "DisplayServicesGetBrightness") else {
            return nil
        }
        return unsafeBitCast(sym, to: GetBrightnessFn.self)
    }()
    private lazy var displayServicesSetBrightness: SetBrightnessFn? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let sym = dlsym(handle, "DisplayServicesSetBrightness") else {
            return nil
        }
        return unsafeBitCast(sym, to: SetBrightnessFn.self)
    }()

    public init() {}

    public var callDurationText: String {
        let h = callSeconds / 3600
        let m = (callSeconds % 3600) / 60
        let s = callSeconds % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    public func start() {
        setupCoreAudioVolumeObserver()
        if let curB = readBuiltInBrightness() {
            lastBrightness = curB
            currentBrightness = Double(curB)
        }
        brightnessTimer?.invalidate()
        brightnessTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.pollBrightness()
        }
    }

    public func stop() {
        brightnessTimer?.invalidate()
        brightnessTimer = nil
        hideWorkItem?.cancel()
        activeHUD = nil
    }

    public func presentHUD(_ overlay: SystemHUDOverlay, duration: TimeInterval = 1.75) {
        hideWorkItem?.cancel()
        let wasVisible = (activeHUD != nil)
        activeHUD = overlay
        if !wasVisible {
            onHUDVisibilityChange?()
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.activeHUD = nil
            self.onHUDVisibilityChange?()
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    // MARK: - CoreAudio Volume & Mute Listener

    private func setupCoreAudioVolumeObserver() {
        updateWatchedOutputDevice(initialRead: true)
        var defAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &defAddr,
            DispatchQueue.main
        ) { [weak self] _, _ in
            self?.updateWatchedOutputDevice(initialRead: true)
        }
    }

    private func updateWatchedOutputDevice(initialRead: Bool) {
        var dev = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev) == noErr,
              dev != kAudioObjectUnknown else {
            return
        }

        let changedDevice = (dev != outputDeviceID)
        outputDeviceID = dev

        let (vol, muted) = Self.readVolumeAndMute(deviceID: dev)
        if initialRead {
            lastVolume = vol
            lastMuted = muted
            if vol >= 0 {
                currentVolume = Double(min(1, max(0, vol)))
            }
            isMuted = muted
        }

        guard changedDevice else { return }

        var volAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(dev, &volAddr, DispatchQueue.main) { [weak self] _, _ in
            self?.handleAudioVolumeEvent()
        }

        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(dev, &muteAddr, DispatchQueue.main) { [weak self] _, _ in
            self?.handleAudioVolumeEvent()
        }
    }

    private func handleAudioVolumeEvent() {
        guard outputDeviceID != kAudioObjectUnknown else { return }
        let (vol, muted) = Self.readVolumeAndMute(deviceID: outputDeviceID)
        guard vol >= 0 else { return }

        if muted != lastMuted || abs(vol - lastVolume) >= 0.008 {
            lastVolume = vol
            lastMuted = muted
            currentVolume = Double(min(1, max(0, vol)))
            isMuted = muted
            guard Date() >= suppressHUDUntil else { return }
            if muted || vol <= 0.005 {
                presentHUD(SystemHUDOverlay(kind: .muted, level: 0, title: "Без звука"))
            } else {
                let pct = Int(round(Double(vol) * 100))
                presentHUD(SystemHUDOverlay(kind: .volume, level: Double(vol), title: "\(pct)%"))
            }
        }
    }

    public static func readVolumeAndMute(deviceID: AudioObjectID) -> (Float, Bool) {
        var vol: Float32 = -1
        var vSize = UInt32(MemoryLayout<Float32>.size)
        var vAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        let st = AudioObjectGetPropertyData(deviceID, &vAddr, 0, nil, &vSize, &vol)

        var muteVal: UInt32 = 0
        var mSize = UInt32(MemoryLayout<UInt32>.size)
        var mAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        _ = AudioObjectGetPropertyData(deviceID, &mAddr, 0, nil, &mSize, &muteVal)
        return (st == noErr ? vol : -1, muteVal != 0)
    }

    // MARK: - Built-in Display Brightness Watcher

    private func readBuiltInBrightness() -> Float? {
        guard let fn = displayServicesGetBrightness else { return nil }
        var displays = [CGDirectDisplayID](repeating: 0, count: 8)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(8, &displays, &count) == .success else { return nil }
        for i in 0..<Int(count) {
            var b: Float = -1
            if fn(displays[i], &b) == 0, b >= 0, b <= 1.0 {
                return b
            }
        }
        return nil
    }

    private func pollBrightness() {
        guard let b = readBuiltInBrightness() else { return }
        if lastBrightness < 0 {
            lastBrightness = b
            currentBrightness = Double(b)
            return
        }
        if abs(b - lastBrightness) >= 0.015 {
            lastBrightness = b
            currentBrightness = Double(b)
            guard Date() >= suppressHUDUntil else { return }
            let pct = Int(round(Double(b) * 100))
            presentHUD(SystemHUDOverlay(kind: .brightness, level: Double(b), title: "\(pct)%"))
        }
    }

    // MARK: - Interactive Tactile Sliders (Volume & Brightness Direct Control)

    public func setSystemVolume(_ level: Double, emitHaptic: Bool = true) {
        let clamped = Float32(min(1.0, max(0.0, level)))
        suppressHUDUntil = Date().addingTimeInterval(0.45)
        currentVolume = Double(clamped)
        isMuted = clamped <= 0.003
        lastVolume = clamped
        lastMuted = isMuted

        if emitHaptic {
            let step = Int((Double(clamped) * 20.0).rounded())
            if step != lastHapticStepVolume {
                lastHapticStepVolume = step
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            }
        }

        var wroteCoreAudio = false
        if outputDeviceID != kAudioObjectUnknown {
            var vVal = clamped
            let vSize = UInt32(MemoryLayout<Float32>.size)
            var vAddr = AudioObjectPropertyAddress(
                mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectHasProperty(outputDeviceID, &vAddr) {
                wroteCoreAudio = (AudioObjectSetPropertyData(outputDeviceID, &vAddr, 0, nil, vSize, &vVal) == noErr)
            }
            var mVal: UInt32 = isMuted ? 1 : 0
            let mSize = UInt32(MemoryLayout<UInt32>.size)
            var mAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectHasProperty(outputDeviceID, &mAddr) {
                _ = AudioObjectSetPropertyData(outputDeviceID, &mAddr, 0, nil, mSize, &mVal)
            }
        }

        if !wroteCoreAudio {
            let pct = Int((Double(clamped) * 100.0).rounded())
            DispatchQueue.global(qos: .userInteractive).async {
                var err: NSDictionary?
                _ = NSAppleScript(source: "set volume output volume \(pct) without output muted")?.executeAndReturnError(&err)
            }
        }
    }

    public func toggleMute() {
        let nextMute = !isMuted
        suppressHUDUntil = Date().addingTimeInterval(0.45)
        isMuted = nextMute
        lastMuted = nextMute
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)

        if outputDeviceID != kAudioObjectUnknown {
            var mVal: UInt32 = nextMute ? 1 : 0
            let mSize = UInt32(MemoryLayout<UInt32>.size)
            var mAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioDevicePropertyScopeOutput,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectHasProperty(outputDeviceID, &mAddr) {
                _ = AudioObjectSetPropertyData(outputDeviceID, &mAddr, 0, nil, mSize, &mVal)
                return
            }
        }
        DispatchQueue.global(qos: .userInteractive).async {
            var err: NSDictionary?
            let cmd = nextMute ? "set volume with output muted" : "set volume without output muted"
            _ = NSAppleScript(source: cmd)?.executeAndReturnError(&err)
        }
    }

    public func setBuiltInBrightness(_ level: Double, emitHaptic: Bool = true) {
        let clamped = Float(min(1.0, max(0.03, level)))
        suppressHUDUntil = Date().addingTimeInterval(0.45)
        currentBrightness = Double(clamped)
        lastBrightness = clamped

        if emitHaptic {
            let step = Int((Double(clamped) * 20.0).rounded())
            if step != lastHapticStepBrightness {
                lastHapticStepBrightness = step
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            }
        }

        guard let setFn = displayServicesSetBrightness else { return }
        var displays = [CGDirectDisplayID](repeating: 0, count: 8)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(8, &displays, &count) == .success else { return }
        for i in 0..<Int(count) {
            if let getFn = displayServicesGetBrightness {
                var cur: Float = -1
                if getFn(displays[i], &cur) == 0, cur >= 0 {
                    _ = setFn(displays[i], clamped)
                    return
                }
            }
        }
        if count > 0 {
            _ = setFn(displays[0], clamped)
        }
    }

    // MARK: - Active Microphone / Call Timer (1 Hz tick, privacy-safe without audio capture)

    public func tickMicrophoneAndBatteryAlerts(
        devices: [BluetoothDeviceItem],
        hudEnabled: Bool,
        lowBatteryAlertsEnabled: Bool,
        isQuietNow: Bool,
        deliverNotification: (String, String) -> Void = Notifier.send
    ) {
        let activeNow = Self.isDefaultMicrophoneRunning()
        if activeNow {
            micActiveStreak += 1
            if micActiveStreak >= 2 {
                if !micInUse { micInUse = true }
                callSeconds += 1
            }
        } else {
            micActiveStreak = 0
            if micInUse {
                micInUse = false
                callSeconds = 0
            }
        }

        guard lowBatteryAlertsEnabled else { return }
        for dev in devices where dev.connected {
            guard let bat = dev.battery else { continue }
            if bat >= 25 {
                warnedLowBatteryIDs.remove(dev.id)
            } else if bat <= 15 && !dev.charging && !warnedLowBatteryIDs.contains(dev.id) {
                warnedLowBatteryIDs.insert(dev.id)
                if hudEnabled {
                    presentHUD(
                        SystemHUDOverlay(kind: .lowBattery, level: Double(bat) / 100.0, title: "\(dev.shortName) \(bat)%"),
                        duration: 3.2
                    )
                }
                if !isQuietNow {
                    deliverNotification("Низкий заряд Bluetooth: \(dev.name)", "Осталось \(bat)%. Подключите зарядку.")
                }
            }
        }
    }

    public static func isDefaultMicrophoneRunning() -> Bool {
        var inDev = AudioObjectID(kAudioObjectUnknown)
        var inSize = UInt32(MemoryLayout<AudioObjectID>.size)
        var inAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &inAddr, 0, nil, &inSize, &inDev) == noErr,
              inDev != kAudioObjectUnknown else {
            return false
        }
        var running: UInt32 = 0
        var rSize = UInt32(MemoryLayout<UInt32>.size)
        var rAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(inDev, &rAddr, 0, nil, &rSize, &running) == noErr else {
            return false
        }
        return running != 0
    }
}
