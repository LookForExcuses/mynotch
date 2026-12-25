import Foundation
import SwiftUI
import AppKit
import CoreAudio

// MARK: - Output Audio Device & Per-App Mixer Models

public struct AudioOutputDevice: Identifiable, Equatable {
    public let id: AudioDeviceID
    public let name: String
    public let uid: String
    public let isDefault: Bool
    public let isBluetooth: Bool

    public init(id: AudioDeviceID, name: String, uid: String, isDefault: Bool, isBluetooth: Bool) {
        self.id = id
        self.name = name
        self.uid = uid
        self.isDefault = isDefault
        self.isBluetooth = isBluetooth
    }

    public var symbolName: String {
        let low = name.lowercased()
        if low.contains("airpods max") { return "airpodsmax" }
        if low.contains("airpods") { return "airpodspro" }
        if isBluetooth { return "headphones" }
        if low.contains("display") || low.contains("hdmi") { return "display" }
        return "laptopcomputer"
    }
}

public struct AppAudioChannel: Identifiable, Equatable {
    public var id: String { bundleID }
    public let bundleID: String
    public let name: String
    public var volume: Double // 0...100
    public let supportsDirectVolume: Bool
    public let supportsMuteToggle: Bool

    public init(
        bundleID: String,
        name: String,
        volume: Double,
        supportsDirectVolume: Bool,
        supportsMuteToggle: Bool
    ) {
        self.bundleID = bundleID
        self.name = name
        self.volume = min(100, max(0, volume))
        self.supportsDirectVolume = supportsDirectVolume
        self.supportsMuteToggle = supportsMuteToggle
    }
}

public enum AudioEQPreset: String, CaseIterable, Identifiable, Codable {
    case flat = "flat"
    case bass = "bass"
    case vocal = "vocal"
    case night = "night"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .flat: return "Ровный"
        case .bass: return "Бас+"
        case .vocal: return "Вокал"
        case .night: return "Ночь"
        }
    }
}

// MARK: - CoreAudio Output Switcher + Per-App Mixer Service

public final class PerAppAudioService: ObservableObject {
    public static let shared = PerAppAudioService()

    @Published public private(set) var outputDevices: [AudioOutputDevice] = []
    @Published public var appChannels: [AppAudioChannel] = []
    @Published public var eqPresetRaw: String = UserDefaults.standard.string(forKey: "audioEQPreset") ?? AudioEQPreset.flat.rawValue {
        didSet {
            UserDefaults.standard.set(eqPresetRaw, forKey: "audioEQPreset")
        }
    }

    private static let knownMediaApps: [(bundleID: String, name: String, directVol: Bool)] = [
        ("com.spotify.client", "Spotify", true),
        ("com.apple.Music", "Apple Music", true),
        ("com.coppertino.Vox", "VOX", true),
        ("com.google.Chrome", "Chrome", false),
        ("com.apple.Safari", "Safari", false),
        ("company.thebrowser.Browser", "Arc", false),
        ("ru.keepcoder.Telegram", "Telegram", false),
        ("us.zoom.xos", "Zoom", false),
    ]

    public init() {}

    public var eqPreset: AudioEQPreset {
        AudioEQPreset(rawValue: eqPresetRaw) ?? .flat
    }

    public func refresh() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let devs = Self.discoverOutputDevices()
            let chans = Self.discoverRunningAudioChannels()
            DispatchQueue.main.async {
                guard let self = self else { return }
                if self.outputDevices != devs { self.outputDevices = devs }
                if self.appChannels != chans { self.appChannels = chans }
            }
        }
    }

    @discardableResult
    public func selectOutputDevice(_ device: AudioOutputDevice) -> Bool {
        var devID = device.id
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            0,
            nil,
            UInt32(MemoryLayout<AudioDeviceID>.size),
            &devID
        )
        if status == noErr {
            refresh()
            return true
        }
        return false
    }

    public func setAppVolume(_ bundleID: String, volume: Double) {
        let clamped = min(100, max(0, volume))
        if let idx = appChannels.firstIndex(where: { $0.bundleID == bundleID }) {
            appChannels[idx].volume = clamped
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let volInt = Int(clamped.rounded())
            switch bundleID {
            case "com.spotify.client":
                _ = MusicService.osa("tell application id \"com.spotify.client\" to set sound volume to \(volInt)")
            case "com.apple.Music":
                _ = MusicService.osa("tell application id \"com.apple.Music\" to set sound volume to \(volInt)")
            case "com.coppertino.Vox":
                _ = MusicService.osa("tell application id \"com.coppertino.Vox\" to set player volume to \(Double(volInt) / 100.0)")
            default:
                break
            }
        }
    }

    public func focusApp(_ bundleID: String) {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            app.activate(options: [.activateIgnoringOtherApps])
        }
    }

    public static func buildChannels(fromRunningBundleIDs runningIDs: Set<String>, volumeLookup: (String) -> Double) -> [AppAudioChannel] {
        var result: [AppAudioChannel] = []
        for entry in knownMediaApps where runningIDs.contains(entry.bundleID) {
            let vol = entry.directVol ? volumeLookup(entry.bundleID) : 100.0
            result.append(AppAudioChannel(
                bundleID: entry.bundleID,
                name: entry.name,
                volume: vol,
                supportsDirectVolume: entry.directVol,
                supportsMuteToggle: entry.directVol
            ))
        }
        return result
    }

    private static func discoverRunningAudioChannels() -> [AppAudioChannel] {
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        return buildChannels(fromRunningBundleIDs: running) { bid in
            queryDirectVolume(bundleID: bid)
        }
    }

    private static func queryDirectVolume(bundleID: String) -> Double {
        let script: String
        switch bundleID {
        case "com.spotify.client":
            script = "tell application id \"com.spotify.client\" to return sound volume"
        case "com.apple.Music":
            script = "tell application id \"com.apple.Music\" to return sound volume"
        case "com.coppertino.Vox":
            script = "tell application id \"com.coppertino.Vox\" to return (player volume * 100)"
        default:
            return 100.0
        }
        guard let str = MusicService.osa(script)?.stringValue?.replacingOccurrences(of: ",", with: "."),
              let val = Double(str.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return 100.0
        }
        return min(100, max(0, val))
    }

    public static func discoverOutputDevices() -> [AudioOutputDevice] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &dataSize) == noErr,
              dataSize > 0 else {
            return []
        }

        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &dataSize, &ids) == noErr else {
            return []
        }

        let defaultOut = currentDefaultOutputDeviceID()
        var out: [AudioOutputDevice] = []
        for id in ids where hasOutputStreams(id) {
            let name = deviceName(id) ?? "Audio Output"
            let uid = deviceUID(id) ?? String(id)
            let bt = isBluetoothDevice(id)
            out.append(AudioOutputDevice(
                id: id,
                name: name,
                uid: uid,
                isDefault: id == defaultOut,
                isBluetooth: bt
            ))
        }
        return out
    }

    private static func currentDefaultOutputDeviceID() -> AudioDeviceID {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return id
    }

    private static func hasOutputStreams(_ id: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr && size > 0
    }

    private static func deviceName(_ id: AudioDeviceID) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var name: CFString?
        var size = UInt32(MemoryLayout<CFString?>.size)
        let status = withUnsafeMutablePointer(to: &name) { ptr in
            AudioObjectGetPropertyData(id, &addr, 0, nil, &size, ptr)
        }
        return status == noErr ? (name as String?) : nil
    }

    private static func deviceUID(_ id: AudioDeviceID) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var uid: CFString?
        var size = UInt32(MemoryLayout<CFString?>.size)
        let status = withUnsafeMutablePointer(to: &uid) { ptr in
            AudioObjectGetPropertyData(id, &addr, 0, nil, &size, ptr)
        }
        return status == noErr ? (uid as String?) : nil
    }

    private static func isBluetoothDevice(_ id: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &transport) == noErr else { return false }
        return transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }
}
