import Foundation
import CoreAudio
import Accelerate

public struct AudioBeatFrame: Equatable {
    /// 9 частотных полос от суб-баса (45 Гц) до высоких частот (12.4 кГц), диапазон 0.0...1.0
    public var bands: [Double]
    /// Импульс удара баса/бочки (0.0...1.0) для пульсации круга и акцентов
    public var beatPulse: Double
    /// Общая громкость (RMS, нормализованная 0.0...1.0)
    public var rms: Double
    /// Реальный стереобаланс сигнала (-1.0 = левый канал ярче, +1.0 = правый канал ярче)
    public var stereoBalance: Double
    /// Получен ли реальный ненулевой сигнал с системного аудиовыхода
    public var isLiveAudio: Bool

    public static let idle = AudioBeatFrame(
        bands: Array(repeating: 0.12, count: 9),
        beatPulse: 0.0,
        rms: 0.0,
        stereoBalance: 0.0,
        isLiveAudio: false
    )

    public init(bands: [Double], beatPulse: Double, rms: Double, stereoBalance: Double = 0.0, isLiveAudio: Bool) {
        self.bands = bands.count == 9 ? bands : Array(repeating: 0.12, count: 9)
        self.beatPulse = beatPulse
        self.rms = rms
        self.stereoBalance = min(1.0, max(-1.0, stereoBalance))
        self.isLiveAudio = isLiveAudio
    }

    /// Сбалансированная 9-полосная раскладка для раскрытого острова:
    /// бас и вокал сфокусированы ближе к центру, средние и высокие частоты распределены на ОБА крыла с учётом реальной стереопанорамы L/R.
    public var visualNineBars: [Double] {
        guard bands.count == 9 else { return Array(repeating: 0.14, count: 9) }
        let order = [7, 4, 2, 0, 3, 1, 5, 6, 8]
        let leftGain = 1.0 - 0.18 * stereoBalance
        let rightGain = 1.0 + 0.18 * stereoBalance
        return order.enumerated().map { idx, bandIdx in
            let pan: Double = idx < 4 ? leftGain : (idx > 4 ? rightGain : 1.0)
            return min(1.0, max(0.10, bands[bandIdx] * pan))
        }
    }

    /// Сбалансированные 6 полос для компактного правого крыла у выреза (стиль iPhone 16 Pro Max)
    public var compactSixBands: [Double] {
        guard bands.count == 9 else { return [0.2, 0.3, 0.25, 0.35, 0.3, 0.2] }
        let order = [5, 2, 0, 3, 1, 7]
        let leftGain = 1.0 - 0.14 * stereoBalance
        let rightGain = 1.0 + 0.14 * stereoBalance
        return order.enumerated().map { idx, bandIdx in
            let pan: Double = idx < 3 ? leftGain : rightGain
            return min(1.0, max(0.10, bands[bandIdx] * pan))
        }
    }
}

/// Захватывает системный аудиопоток macOS 14.2+ через CoreAudio Process Tap (без виртуальных драйверов и записи на диск)
/// и раскладывает звук на 9 частотных полос с перцептивной dB-шкалой, стереопанорамой и детектором удара бочки через Accelerate vDSP.
public final class AudioBeatService: ObservableObject {
    public static let shared = AudioBeatService()

    @Published public private(set) var liveAudioActive: Bool = false

    private let lock = NSLock()
    private var latestFrame: AudioBeatFrame = .idle
    private var previousLiveFrame: AudioBeatFrame = .idle
    private var latestFrameTime: TimeInterval = 0
    private var lastNonZeroSampleTime: TimeInterval = 0
    private var bassBaseline: Double = 0.08
    private var rollingPeak: Double = 0.04
    private var bandPeaks: [Double] = Array(repeating: 0.03, count: 9)
    private var monoRing: [Float] = Array(repeating: 0, count: 1024)
    private var captureRunning: Bool = false

    private var tapID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID: AudioObjectID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?

    private static let fftLog2N: vDSP_Length = 10 // 2^10 = 1024 сэмпла (~46.875 Гц на бин при 48 кГц)
    private static let fftN: Int = 1024
    private static let fftSetup: FFTSetup? = vDSP_create_fftsetup(10, FFTRadix(kFFTRadix2))
    private static let hannWindow1024: [Float] = {
        var w = [Float](repeating: 0, count: 1024)
        vDSP_hann_window(&w, 1024, Int32(vDSP_HANN_NORM))
        return w
    }()
    private static let hannWindow512: [Float] = {
        var w = [Float](repeating: 0, count: 512)
        vDSP_hann_window(&w, 512, Int32(vDSP_HANN_NORM))
        return w
    }()

    /// Границы бинов 1024-точечного БПФ (шаг ~46.875 Гц при 48 кГц): покрывают 45 Гц .. 12.4 кГц (весь реальный музыкальный спектр).
    private static let binRanges: [ClosedRange<Int>] = [
        1...2,      // ~47..115 Hz   (Sub-bass / 808 Kick)
        3...4,      // ~120..210 Hz  (Punch Bass)
        5...8,      // ~220..390 Hz  (Low-mid / Snare body)
        9...15,     // ~400..730 Hz  (Midrange / Guitar & Vocal chest)
        16...27,    // ~740..1.3 kHz (Lead Vocal / Keys core)
        28...48,    // ~1.3..2.3 kHz (Upper-mid / Snare crack)
        49...85,    // ~2.3..4.0 kHz (Vocal presence / Synth bite)
        86...152,   // ~4.0..7.2 kHz (Crisp Treble / Closed Hi-Hats)
        153...265,  // ~7.2..12.4 kHz (Brilliance / Open Hats / Air)
    ]

    /// Перцептивная компенсация наклона розового спектра музыки (~ +4.2 дБ на октаву), чтобы вокал, синты и хэты не подавлялись суб-басом.
    private static let bandTilt: [Double] = [1.0, 1.30, 1.75, 2.45, 3.45, 4.90, 6.90, 9.60, 13.20]

    public init() {}

    /// Включает или выключает системный аудио-тап в зависимости от того, играет ли сейчас музыка.
    public func setPlaying(_ active: Bool) {
        if active {
            startCaptureIfNeeded()
        } else {
            stopCapture()
        }
    }

    /// Возвращает плавно интерполированный кадр спектра для отрисовки в TimelineView (60 FPS) без перерисовки всего окна.
    public func currentFrame(at timestamp: TimeInterval, active: Bool) -> AudioBeatFrame {
        guard active else { return .idle }
        lock.lock()
        let frame = latestFrame
        let prev = previousLiveFrame
        let frameT = latestFrameTime
        let lastLive = lastNonZeroSampleTime
        lock.unlock()

        let nowRef = Date().timeIntervalSinceReferenceDate
        if frame.isLiveAudio && (nowRef - lastLive) < 0.75 {
            // Мягкая 60-FPS интерполяция между соседними аудио-буферами CoreAudio (~10.6 мс)
            let alpha = min(1.0, max(0.0, (nowRef - frameT) / 0.016))
            if prev.isLiveAudio && alpha < 1.0 {
                let blended = zip(prev.bands, frame.bands).map { $0 + ($1 - $0) * alpha }
                return AudioBeatFrame(
                    bands: blended,
                    beatPulse: prev.beatPulse + (frame.beatPulse - prev.beatPulse) * alpha,
                    rms: prev.rms + (frame.rms - prev.rms) * alpha,
                    stereoBalance: prev.stereoBalance + (frame.stereoBalance - prev.stereoBalance) * alpha,
                    isLiveAudio: true
                )
            }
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
        var incoming = [Float](repeating: 0, count: count)
        var leftSq: Double = 0
        var rightSq: Double = 0

        if channels >= 2 {
            for i in 0..<count {
                let l = floatPtr[i * channels]
                let r = floatPtr[i * channels + 1]
                incoming[i] = 0.5 * (l + r)
                leftSq += Double(l * l)
                rightSq += Double(r * r)
            }
        } else if abl.count >= 2, let secondData = abl[1].mData {
            let rightPtr = secondData.assumingMemoryBound(to: Float.self)
            let rightCount = min(count, Int(abl[1].mDataByteSize) / MemoryLayout<Float>.size)
            for i in 0..<rightCount {
                let l = floatPtr[i]
                let r = rightPtr[i]
                incoming[i] = 0.5 * (l + r)
                leftSq += Double(l * l)
                rightSq += Double(r * r)
            }
        } else {
            for i in 0..<count {
                incoming[i] = floatPtr[i]
            }
        }

        let lrTotal = leftSq + rightSq
        let balance: Double = lrTotal > 1e-7 ? min(1.0, max(-1.0, (rightSq - leftSq) / lrTotal * 1.8)) : 0.0

        lock.lock()
        if count >= Self.fftN {
            monoRing = Array(incoming.suffix(Self.fftN))
        } else {
            monoRing.removeFirst(count)
            monoRing.append(contentsOf: incoming)
        }
        let ringSnapshot = monoRing
        let prev = latestFrame
        var base = bassBaseline
        var peak = rollingPeak
        var bPeaks = bandPeaks
        let analyzed = Self.analyzeMonoSamples(
            ringSnapshot,
            previous: prev,
            bassBaseline: &base,
            rollingPeak: &peak,
            bandPeaks: &bPeaks,
            stereoBalance: balance
        )
        bassBaseline = base
        rollingPeak = peak
        bandPeaks = bPeaks
        previousLiveFrame = prev
        latestFrame = analyzed
        let nowRef = Date().timeIntervalSinceReferenceDate
        latestFrameTime = nowRef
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

    /// Обратная совместимость для модульных тестов с 4 аргументами.
    public static func analyzeMonoSamples(
        _ samples: [Float],
        previous: AudioBeatFrame = .idle,
        bassBaseline: inout Double,
        rollingPeak: inout Double
    ) -> AudioBeatFrame {
        var tempBandPeaks = Array(repeating: max(0.01, rollingPeak * 0.35), count: 9)
        return analyzeMonoSamples(
            samples,
            previous: previous,
            bassBaseline: &bassBaseline,
            rollingPeak: &rollingPeak,
            bandPeaks: &tempBandPeaks,
            stereoBalance: 0.0
        )
    }

    /// Детерминированный спектральный анализатор 512/1024 сэмплов:
    /// гибрид Peak+RMS по полосам + перцептивная dB-шкала (24 дБ) + двойная АРУ (пополосная + глобальная).
    public static func analyzeMonoSamples(
        _ samples: [Float],
        previous: AudioBeatFrame = .idle,
        bassBaseline: inout Double,
        rollingPeak: inout Double,
        bandPeaks: inout [Double],
        stereoBalance: Double = 0.0
    ) -> AudioBeatFrame {
        guard !samples.isEmpty else { return .idle }
        if bandPeaks.count != 9 {
            bandPeaks = Array(repeating: 0.03, count: 9)
        }

        var buf = [Float](repeating: 0, count: fftN)
        let copyCount = min(fftN, samples.count)
        for i in 0..<copyCount { buf[i] = samples[i] }

        var rmsFloat: Float = 0
        vDSP_rmsqv(buf, 1, &rmsFloat, vDSP_Length(copyCount))
        let rmsVal = Double(rmsFloat)

        // Тишина на выходе (или нет разрешения аудиозахвата)
        if rmsVal < 0.00018 {
            let decayed = previous.bands.map { max(0.10, $0 * 0.74) }
            return AudioBeatFrame(
                bands: decayed,
                beatPulse: previous.beatPulse * 0.70,
                rms: 0.0,
                stereoBalance: 0.0,
                isLiveAudio: false
            )
        }

        if copyCount <= 512 {
            let winLen = min(512, copyCount)
            vDSP_vmul(buf, 1, hannWindow512, 1, &buf, 1, vDSP_Length(winLen))
        } else {
            vDSP_vmul(buf, 1, hannWindow1024, 1, &buf, 1, vDSP_Length(fftN))
        }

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
        var frameMax: Double = 0.006
        for (idx, range) in binRanges.enumerated() {
            var sumSq: Double = 0
            var maxMag: Double = 0
            var count = 0
            for bin in range where bin < halfN {
                let m = Double(magnitudes[bin])
                sumSq += m * m
                if m > maxMag { maxMag = m }
                count += 1
            }
            let rmsMag = count > 0 ? sqrt(sumSq / Double(count)) : 0
            // Peak+RMS не размывает узкие гармоники вокала, синтов и хэтов по 80 соседним бинам
            let energy = (0.65 * maxMag + 0.35 * rmsMag) * bandTilt[idx]
            rawBands[idx] = energy
            if energy > frameMax { frameMax = energy }
        }

        // Глобальная + пополосная АРУ: сохраняет динамику каждой частоты независимо от уровня громкости и тяжести суб-баса
        rollingPeak = max(0.010, max(rollingPeak * 0.986, frameMax))
        for i in 0..<9 {
            bandPeaks[i] = max(0.006, max(bandPeaks[i] * 0.988, rawBands[i]))
        }

        let dbWindow = 24.0
        var smoothedBands = [Double](repeating: 0, count: 9)
        for i in 0..<9 {
            let refPeak = max(rollingPeak * 0.16, 0.68 * bandPeaks[i] + 0.32 * rollingPeak)
            let ratio = max(1e-5, rawBands[i] / max(1e-5, refPeak))
            let db = 20.0 * log10(ratio)
            let linearDB = min(1.0, max(0.0, (db + dbWindow) / dbWindow))
            let shaped = 0.10 + 0.90 * pow(linearDB, 1.40)

            let prevVal = i < previous.bands.count ? previous.bands[i] : 0.12
            // Высокие частоты атакуют и опадают быстрее (хэты рассыпаются живо), бас спадает упруго
            let attack = i >= 5 ? 0.74 : 0.66
            let decayKeep = i >= 5 ? 0.62 : 0.72
            if shaped > prevVal {
                smoothedBands[i] = prevVal * (1.0 - attack) + shaped * attack
            } else {
                smoothedBands[i] = max(0.10, prevVal * decayKeep + shaped * (1.0 - decayKeep))
            }
        }

        let bassNow = smoothedBands[0] * 0.65 + smoothedBands[1] * 0.35
        let ratio = bassNow / max(0.05, bassBaseline)
        bassBaseline = bassBaseline * 0.90 + bassNow * 0.10

        let rawPulse: Double
        if ratio > 1.18 && bassNow > 0.22 {
            rawPulse = min(1.0, (ratio - 1.0) * 1.50)
        } else {
            rawPulse = 0.0
        }
        let nextPulse = max(rawPulse, previous.beatPulse * 0.76)
        let normRMS = min(1.0, rmsVal / max(0.02, Double(rollingPeak) * 0.06))
        let smoothStereo = previous.stereoBalance * 0.45 + stereoBalance * 0.55

        return AudioBeatFrame(
            bands: smoothedBands,
            beatPulse: nextPulse,
            rms: normRMS,
            stereoBalance: smoothStereo,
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
