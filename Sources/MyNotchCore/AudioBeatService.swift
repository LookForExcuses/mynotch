import Foundation
import CoreAudio
import Accelerate

public struct AudioBeatFrame: Equatable {
    /// 9 частотных полос от суб-баса (бочка) до высоких частот, диапазон 0.0...1.0
    public var bands: [Double]
    /// Импульс удара баса/бочки (0.0...1.0) для пульсации круга и акцентов
    public var beatPulse: Double
    /// Общая громкость (RMS, нормализованная 0.0...1.0)
    public var rms: Double
    /// Получен ли реальный ненулевой сигнал с системного аудиовыхода
    public var isLiveAudio: Bool

    public static let idle = AudioBeatFrame(
        bands: Array(repeating: 0.14, count: 9),
        beatPulse: 0.0,
        rms: 0.0,
        isLiveAudio: false
    )

    public init(bands: [Double], beatPulse: Double, rms: Double, isLiveAudio: Bool) {
        self.bands = bands.count == 9 ? bands : Array(repeating: 0.14, count: 9)
        self.beatPulse = beatPulse
        self.rms = rms
        self.isLiveAudio = isLiveAudio
    }

    /// 6 полос для компактного правого крыла у выреза (стиль iPhone 16 Pro Max)
    public var compactSixBands: [Double] {
        guard bands.count == 9 else { return [0.2, 0.3, 0.25, 0.35, 0.3, 0.2] }
        return [
            bands[0],
            (bands[1] + bands[2]) * 0.5,
            bands[3],
            (bands[4] + bands[5]) * 0.5,
            bands[6],
            (bands[7] + bands[8]) * 0.5,
        ]
    }
}

/// Захватывает системный аудиопоток macOS 14.2+ через CoreAudio Process Tap (без виртуальных драйверов и записи на диск)
/// и раскладывает звук на 9 частотных полос + детектор удара бочки (beatPulse) через Accelerate vDSP.
public final class AudioBeatService: ObservableObject {
    public static let shared = AudioBeatService()

    @Published public private(set) var liveAudioActive: Bool = false

    private let lock = NSLock()
    private var latestFrame: AudioBeatFrame = .idle
    private var lastNonZeroSampleTime: TimeInterval = 0
    private var bassBaseline: Double = 0.08
    private var rollingPeak: Double = 0.04
    private var captureRunning: Bool = false

    private var tapID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?

    private static let fftLog2N: vDSP_Length = 9 // 2^9 = 512 сэмплов
    private static let fftN: Int = 512
    private static let fftSetup: FFTSetup? = vDSP_create_fftsetup(9, FFTRadix(kFFTRadix2))
    private static let hannWindow: [Float] = {
        var w = [Float](repeating: 0, count: 512)
        vDSP_hann_window(&w, 512, Int32(vDSP_HANN_NORM))
        return w
    }()

    /// Границы бинов БПФ (при 48 кГц шаг бина ~93.75 Гц): от бочки/баса до тарелок.
    private static let binRanges: [ClosedRange<Int>] = [
        1...1,      // ~45..140 Hz (Sub-bass / Kick)
        2...2,      // ~140..235 Hz (Bass)
        3...4,      // ~235..420 Hz (Low-mid)
        5...8,      // ~420..800 Hz (Mid)
        9...15,     // ~800..1.45 kHz (Upper-mid)
        16...28,    // ~1.45..2.7 kHz (Presence)
        29...52,    // ~2.7..5.0 kHz (High-mid)
        53...96,    // ~5.0..9.1 kHz (Treble / Hats)
        97...170,   // ~9.1..16.0 kHz (Air)
    ]

    /// Весовые коэффициенты компенсации розового спектра музыки (высокие частоты естественно тише баса).
    private static let bandTilt: [Double] = [1.0, 1.15, 1.35, 1.65, 2.0, 2.5, 3.1, 3.8, 4.5]

    public init() {}

    /// Включает или выключает системный аудио-тап в зависимости от того, играет ли сейчас музыка.
    public func setPlaying(_ active: Bool) {
        if active {
            startCaptureIfNeeded()
        } else {
            stopCapture()
        }
    }

    /// Возвращает актуальный кадр спектра для отрисовки в TimelineView (30/60 FPS) без лишних перерисовок всего окна.
    public func currentFrame(at timestamp: TimeInterval, active: Bool) -> AudioBeatFrame {
        guard active else { return .idle }
        lock.lock()
        let frame = latestFrame
        let lastLive = lastNonZeroSampleTime
        lock.unlock()

        if frame.isLiveAudio && (Date().timeIntervalSinceReferenceDate - lastLive) < 0.75 {
            return frame
        }
        return Self.rhythmFallbackFrame(at: timestamp)
    }

    private func startCaptureIfNeeded() {
        lock.lock()
        if captureRunning {
            lock.unlock()
            return
        }
        captureRunning = true
        lock.unlock()

        guard #available(macOS 14.2, *) else { return }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let tapDesc = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
            tapDesc.name = "MyNotch Spectrum Tap"
            tapDesc.isPrivate = true
            tapDesc.muteBehavior = .unmuted

            var newTapID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
            guard AudioHardwareCreateProcessTap(tapDesc, &newTapID) == noErr,
                  newTapID != kAudioObjectUnknown else {
                self.markCaptureStopped()
                return
            }

            let aggUID = "io.github.lookforexcuses.mynotch.eq.\(UUID().uuidString)"
            let tapEntry: [String: Any] = [
                kAudioSubTapUIDKey: tapDesc.uuid.uuidString,
                kAudioSubTapDriftCompensationKey: true,
            ]
            let aggDesc: [String: Any] = [
                kAudioAggregateDeviceNameKey: "MyNotch Audio Analyzer",
                kAudioAggregateDeviceUIDKey: aggUID,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceIsStackedKey: false,
                kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceTapListKey: [tapEntry],
            ]

            var newAggID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
            guard AudioHardwareCreateAggregateDevice(aggDesc as CFDictionary, &newAggID) == noErr,
                  newAggID != kAudioObjectUnknown else {
                AudioHardwareDestroyProcessTap(newTapID)
                self.markCaptureStopped()
                return
            }

            var newProcID: AudioDeviceIOProcID?
            let ioStatus = AudioDeviceCreateIOProcIDWithBlock(&newProcID, newAggID, DispatchQueue.global(qos: .userInteractive)) { [weak self] _, inInputData, _, _, _ in
                self?.processAudioBufferList(inInputData)
            }

            guard ioStatus == noErr, let pid = newProcID, AudioDeviceStart(newAggID, pid) == noErr else {
                if let pid = newProcID {
                    AudioDeviceDestroyIOProcID(newAggID, pid)
                }
                AudioHardwareDestroyAggregateDevice(newAggID)
                AudioHardwareDestroyProcessTap(newTapID)
                self.markCaptureStopped()
                return
            }

            self.lock.lock()
            let stillWanted = self.captureRunning
            if stillWanted {
                self.tapID = newTapID
                self.aggregateID = newAggID
                self.ioProcID = pid
            }
            self.lock.unlock()

            if !stillWanted {
                AudioDeviceStop(newAggID, pid)
                AudioDeviceDestroyIOProcID(newAggID, pid)
                AudioHardwareDestroyAggregateDevice(newAggID)
                AudioHardwareDestroyProcessTap(newTapID)
            }
        }
    }

    private func markCaptureStopped() {
        lock.lock()
        captureRunning = false
        latestFrame = .idle
        lock.unlock()
        if liveAudioActive {
            DispatchQueue.main.async { self.liveAudioActive = false }
        }
    }

    public func stopCapture() {
        lock.lock()
        let wasRunning = captureRunning
        captureRunning = false
        let pid = ioProcID
        let agg = aggregateID
        let tap = tapID
        ioProcID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
        latestFrame = .idle
        lock.unlock()

        if liveAudioActive {
            DispatchQueue.main.async { self.liveAudioActive = false }
        }
        guard wasRunning else { return }

        DispatchQueue.global(qos: .utility).async {
            if agg != kAudioObjectUnknown, let pid = pid {
                AudioDeviceStop(agg, pid)
                AudioDeviceDestroyIOProcID(agg, pid)
            }
            if agg != kAudioObjectUnknown {
                AudioHardwareDestroyAggregateDevice(agg)
            }
            if tap != kAudioObjectUnknown, #available(macOS 14.2, *) {
                AudioHardwareDestroyProcessTap(tap)
            }
        }
    }

    private func processAudioBufferList(_ inputPtr: UnsafePointer<AudioBufferList>) {
        let abl = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inputPtr))
        guard let first = abl.first, let mData = first.mData, first.mDataByteSize >= 64 else { return }

        let totalFloats = Int(first.mDataByteSize) / MemoryLayout<Float>.size
        let channels = max(1, Int(first.mNumberChannels))
        let frames = totalFloats / channels
        guard frames >= 64 else { return }

        let floatPtr = mData.assumingMemoryBound(to: Float.self)
        let count = min(Self.fftN, frames)
        var mono = [Float](repeating: 0, count: Self.fftN)

        if channels >= 2 {
            for i in 0..<count {
                mono[i] = 0.5 * (floatPtr[i * channels] + floatPtr[i * channels + 1])
            }
        } else if abl.count >= 2, let secondData = abl[1].mData {
            let rightPtr = secondData.assumingMemoryBound(to: Float.self)
            let rightCount = min(count, Int(abl[1].mDataByteSize) / MemoryLayout<Float>.size)
            for i in 0..<rightCount {
                mono[i] = 0.5 * (floatPtr[i] + rightPtr[i])
            }
        } else {
            for i in 0..<count {
                mono[i] = floatPtr[i]
            }
        }

        lock.lock()
        let prev = latestFrame
        var base = bassBaseline
        var peak = rollingPeak
        let analyzed = Self.analyzeMonoSamples(mono, previous: prev, bassBaseline: &base, rollingPeak: &peak)
        bassBaseline = base
        rollingPeak = peak
        latestFrame = analyzed
        let nowRef = Date().timeIntervalSinceReferenceDate
        if analyzed.isLiveAudio {
            lastNonZeroSampleTime = nowRef
        }
        let isLiveNow = analyzed.isLiveAudio && (nowRef - lastNonZeroSampleTime) < 0.75
        lock.unlock()

        if isLiveNow != liveAudioActive {
            DispatchQueue.main.async {
                if self.liveAudioActive != isLiveNow {
                    self.liveAudioActive = isLiveNow
                }
            }
        }
    }

    /// Детерминированный спектральный анализатор 512 моно-сэмплов (чистая функция для рантайма и модульных тестов).
    public static func analyzeMonoSamples(
        _ samples: [Float],
        previous: AudioBeatFrame = .idle,
        bassBaseline: inout Double,
        rollingPeak: inout Double
    ) -> AudioBeatFrame {
        guard !samples.isEmpty else { return .idle }

        var buf = [Float](repeating: 0, count: fftN)
        let copyCount = min(fftN, samples.count)
        for i in 0..<copyCount { buf[i] = samples[i] }

        var rmsFloat: Float = 0
        vDSP_rmsqv(buf, 1, &rmsFloat, vDSP_Length(copyCount))
        let rmsVal = Double(rmsFloat)

        // Тишина на выходе (или нет разрешения аудиозахвата)
        if rmsVal < 0.00018 {
            let decayed = previous.bands.map { max(0.10, $0 * 0.76) }
            return AudioBeatFrame(
                bands: decayed,
                beatPulse: previous.beatPulse * 0.72,
                rms: 0.0,
                isLiveAudio: false
            )
        }

        vDSP_vmul(buf, 1, hannWindow, 1, &buf, 1, vDSP_Length(fftN))

        let halfN = fftN / 2
        var realp = [Float](repeating: 0, count: halfN)
        var imagp = [Float](repeating: 0, count: halfN)
        var magnitudes = [Float](repeating: 0, count: halfN)

        realp.withUnsafeMutableBufferPointer { rPtr in
            imagp.withUnsafeMutableBufferPointer { iPtr in
                var split = DSPSplitComplex(realp: rPtr.baseAddress!, imagp: iPtr.baseAddress!)
                buf.withUnsafeBytes { rawBytes in
                    let complexPtr = rawBytes.bindMemory(to: DSPComplex.self)
                    vDSP_ctoz(complexPtr.baseAddress!, 2, &split, 1, vDSP_Length(halfN))
                }
                if let setup = fftSetup {
                    vDSP_fft_zrip(setup, &split, 1, fftLog2N, FFTDirection(kFFTDirection_Forward))
                }
                vDSP_zvabs(&split, 1, &magnitudes, 1, vDSP_Length(halfN))
            }
        }

        var rawBands = [Double](repeating: 0, count: 9)
        var frameMax: Double = 0.004
        for (idx, range) in binRanges.enumerated() {
            var sum: Double = 0
            var count = 0
            for bin in range where bin < halfN {
                sum += Double(magnitudes[bin])
                count += 1
            }
            let mean = (count > 0 ? sum / Double(count) : 0) * bandTilt[idx]
            rawBands[idx] = mean
            if mean > frameMax { frameMax = mean }
        }

        // Плавная АРУ (автоматическая регулировка усиления), чтобы эквалайзер живо бился и на 10%, и на 90% громкости Мака
        rollingPeak = max(0.008, max(rollingPeak * 0.985, frameMax))

        var smoothedBands = [Double](repeating: 0, count: 9)
        for i in 0..<9 {
            let norm = min(1.0, pow(max(0, rawBands[i] / rollingPeak), 0.75))
            let prevVal = i < previous.bands.count ? previous.bands[i] : 0.14
            // Быстрая атака на удар (0.62) и упругий спад (0.74)
            if norm > prevVal {
                smoothedBands[i] = prevVal * 0.38 + norm * 0.62
            } else {
                smoothedBands[i] = max(0.10, prevVal * 0.74 + norm * 0.26)
            }
        }

        let bassNow = smoothedBands[0] * 0.65 + smoothedBands[1] * 0.35
        let ratio = bassNow / max(0.05, bassBaseline)
        bassBaseline = bassBaseline * 0.90 + bassNow * 0.10

        let rawPulse: Double
        if ratio > 1.20 && bassNow > 0.22 {
            rawPulse = min(1.0, (ratio - 1.0) * 1.45)
        } else {
            rawPulse = 0.0
        }
        let nextPulse = max(rawPulse, previous.beatPulse * 0.78)
        let normRMS = min(1.0, rmsVal / max(0.02, Double(rollingPeak) * 0.08))

        return AudioBeatFrame(
            bands: smoothedBands,
            beatPulse: nextPulse,
            rms: normRMS,
            isLiveAudio: true
        )
    }

    /// Резервный ритмический генератор с огибающей ударных (бочка + малый + хэт ~122 BPM), если аудиопоток недоступен.
    public static func rhythmFallbackFrame(at t: TimeInterval) -> AudioBeatFrame {
        let beatPeriod = 60.0 / 122.0 // ~0.4918 сек на долю
        let phase = (t.truncatingRemainder(dividingBy: beatPeriod)) / beatPeriod
        let barPhase = (t.truncatingRemainder(dividingBy: beatPeriod * 2.0)) / (beatPeriod * 2.0)

        // Острая атака бочки в начале каждой доли + акцент малого барабана на вторую долю
        let kick = pow(max(0.0, 1.0 - phase * 3.2), 2.2)
        let snare = barPhase >= 0.5 ? pow(max(0.0, 1.0 - (barPhase - 0.5) * 6.0), 2.0) : 0.0
        let hat = 0.35 + 0.65 * pow(max(0.0, sin(t * .pi * 4.0)), 4.0)

        let bands: [Double] = [
            min(1.0, 0.18 + 0.82 * kick),
            min(1.0, 0.20 + 0.72 * kick + 0.15 * sin(t * 5.0)),
            min(1.0, 0.22 + 0.45 * kick + 0.35 * snare),
            min(1.0, 0.20 + 0.55 * snare + 0.20 * abs(sin(t * 3.7))),
            min(1.0, 0.22 + 0.50 * snare + 0.26 * abs(cos(t * 4.3))),
            min(1.0, 0.18 + 0.42 * snare + 0.32 * hat),
            min(1.0, 0.16 + 0.50 * hat),
            min(1.0, 0.14 + 0.62 * hat * abs(sin(t * 7.1))),
            min(1.0, 0.12 + 0.48 * hat * abs(cos(t * 8.9))),
        ]
        return AudioBeatFrame(
            bands: bands,
            beatPulse: max(kick, snare * 0.75),
            rms: 0.35 + 0.45 * kick,
            isLiveAudio: false
        )
    }
}
