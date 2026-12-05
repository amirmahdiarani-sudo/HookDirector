import Foundation
import AVFoundation
import CoreMedia
import Speech
import UIKit
import Combine

final class StudioDiagnosticsEngine: ObservableObject {
    @Published var audioMetrics = AudioMetrics()
    @Published var diagnostics: [DiagnosticItem] = []
    @Published var urgentHardwareCue: DirectorCue? = nil
    @Published var requireExternalMic: Bool = false {
        didSet { evaluateDiagnostics() }
    }
    @Published var isLandscapeWarning: Bool = false

    private var lastKnownExternalMicName: String?
    private var silentFrameStreak: Int = 0
    private var noiseFloorSamples: [Float] = []
    private var routeObserver: NSObjectProtocol?
    private var orientationObserver: NSObjectProtocol?

    // Recording session accumulators
    private var isRecordingSession = false
    private var recordedRMSValues: [Float] = []
    private var recordedClippingCount: Int = 0
    private var recordedNoiseFloor: Float = -55

    init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        refreshAudioRoute()
        observeSystemNotifications()
        evaluateDiagnostics()
    }

    deinit {
        if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
        if let orientationObserver { NotificationCenter.default.removeObserver(orientationObserver) }
    }

    func beginRecordingTelemetry() {
        isRecordingSession = true
        recordedRMSValues.removeAll(keepingCapacity: true)
        recordedClippingCount = 0
        recordedNoiseFloor = audioMetrics.noiseFloorDB
    }

    func finishRecordingTelemetry() -> (avgRMS: Float, variance: Float, clippingEvents: Int, noiseFloor: Float, micSource: MicSourceType) {
        isRecordingSession = false
        let count = Float(max(recordedRMSValues.count, 1))
        let avg = recordedRMSValues.reduce(0, +) / count
        let variance = recordedRMSValues.reduce(0) { acc, val in
            let diff = val - avg
            return acc + diff * diff
        } / count
        return (avg, sqrt(variance), recordedClippingCount, recordedNoiseFloor, audioMetrics.micSource)
    }

    func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(
                .playAndRecord,
                mode: .videoRecording,
                options: [.allowBluetoothHFP, .allowBluetoothA2DP, .defaultToSpeaker]
            )
            // Focus built-in studio mic array directly on the speaker in portrait mode
            if let builtIn = session.availableInputs?.first(where: { $0.portType == .builtInMic }),
               let frontDataSource = builtIn.dataSources?.first(where: { $0.orientation == .front }) {
                if frontDataSource.supportedPolarPatterns?.contains(.cardioid) == true {
                    try? frontDataSource.setPreferredPolarPattern(.cardioid)
                }
                try? builtIn.setPreferredDataSource(frontDataSource)
            }
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            // Audio session may fail on Simulator or restricted contexts
        }
        refreshAudioRoute()
    }

    func refreshAudioRoute() {
        let session = AVAudioSession.sharedInstance()
        let inputs = session.currentRoute.inputs
        let primaryInput = inputs.first

        let sourceType: MicSourceType
        let portName: String

        if let input = primaryInput {
            portName = input.portName
            switch input.portType {
            case .usbAudio, .headsetMic, .lineIn:
                sourceType = .externalWired
                lastKnownExternalMicName = input.portName
            case .bluetoothHFP, .bluetoothLE:
                sourceType = .externalWireless
                lastKnownExternalMicName = input.portName
            case .builtInMic:
                sourceType = .builtIn
            default:
                sourceType = .externalWired
                lastKnownExternalMicName = input.portName
            }
        } else {
            sourceType = .unavailable
            portName = "No Microphone"
        }

        let disconnectedExternal = (lastKnownExternalMicName != nil && !sourceType.isExternal)

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.audioMetrics.micSource = sourceType
            self.audioMetrics.micPortName = portName
            if disconnectedExternal {
                self.urgentHardwareCue = DirectorCue(
                    id: "mic-disconnected",
                    message: "External mic disconnected — using iPhone mic",
                    icon: "mic.slash.fill",
                    severity: .critical,
                    category: .audio
                )
            }
            self.evaluateDiagnostics()
        }
    }

    func processAudioSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { return }

        var length = 0
        var dataPointer: UnsafeMutablePointer<Int8>?
        let status = CMBlockBufferGetDataPointer(
            blockBuffer,
            atOffset: 0,
            lengthAtOffsetOut: nil,
            totalLengthOut: &length,
            dataPointerOut: &dataPointer
        )
        guard status == kCMBlockBufferNoErr, let ptr = dataPointer, length >= 2 else { return }

        let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer)
        let asbd = formatDesc.flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee }

        var sumSquares: Double = 0
        var peak: Float = 0
        var sampleCount = 0

        if let asbd, (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0 {
            let count = length / MemoryLayout<Float>.size
            let floatPtr = UnsafeRawPointer(ptr).bindMemory(to: Float.self, capacity: count)
            for i in stride(from: 0, to: count, by: 2) {
                let sample = abs(floatPtr[i])
                sumSquares += Double(sample * sample)
                if sample > peak { peak = sample }
                sampleCount += 1
            }
        } else {
            let count = length / MemoryLayout<Int16>.size
            let int16Ptr = UnsafeRawPointer(ptr).bindMemory(to: Int16.self, capacity: count)
            let scale: Float = 1.0 / 32768.0
            for i in stride(from: 0, to: count, by: 2) {
                let sample = abs(Float(int16Ptr[i]) * scale)
                sumSquares += Double(sample * sample)
                if sample > peak { peak = sample }
                sampleCount += 1
            }
        }

        guard sampleCount > 0 else { return }
        let rms = Float(sqrt(sumSquares / Double(sampleCount)))
        let rmsDB = max(-80, 20 * log10(max(rms, 0.0001)))
        let peakDB = max(-80, 20 * log10(max(peak, 0.0001)))

        let isClipping = peakDB > -1.5
        if rmsDB < -68 {
            silentFrameStreak += 1
        } else {
            silentFrameStreak = 0
        }
        let isDead = silentFrameStreak > 45 // ~1.5s of pure digital zero / dead mic

        if !isRecordingSession && rmsDB < -28 {
            noiseFloorSamples.append(rmsDB)
            if noiseFloorSamples.count > 40 {
                noiseFloorSamples.removeFirst()
            }
        }
        let estimatedNoiseFloor = noiseFloorSamples.isEmpty
            ? -55
            : noiseFloorSamples.reduce(0, +) / Float(noiseFloorSamples.count)

        if isRecordingSession {
            if rmsDB > -50 {
                recordedRMSValues.append(rmsDB)
            }
            if isClipping {
                recordedClippingCount += 1
            }
        }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.audioMetrics.rmsDB = rmsDB
            self.audioMetrics.peakDB = peakDB
            self.audioMetrics.isClipping = isClipping
            self.audioMetrics.isDeadSignal = isDead
            self.audioMetrics.noiseFloorDB = estimatedNoiseFloor
            // Map -55 dB ... -3 dB into 0.0 ... 1.0 for responsive VU meter
            let norm = Double(max(0, min(1, (rmsDB + 55.0) / 52.0)))
            self.audioMetrics.normalizedLevel = norm
            self.evaluateDiagnostics()
        }
    }

    func evaluateDiagnostics(sceneBrightness: Double = 0.5) {
        var items: [DiagnosticItem] = []
        var topCue: DirectorCue? = nil

        // 1. Microphone check
        if audioMetrics.micSource == .unavailable {
            items.append(DiagnosticItem(
                id: "mic",
                title: "No Microphone Connected",
                detail: "Check mic permission or reconnect your external mic.",
                icon: "mic.slash.fill",
                severity: .critical
            ))
            topCue = DirectorCue(
                id: "no-mic",
                message: "No microphone detected — check connection",
                icon: "mic.slash.fill",
                severity: .critical,
                category: .audio
            )
        } else if audioMetrics.isDeadSignal {
            items.append(DiagnosticItem(
                id: "mic",
                title: "Mic Signal Dead / Muted",
                detail: "\(audioMetrics.micPortName) is sending silence. Check mute switch or receiver power.",
                icon: "waveform.slash",
                severity: .critical
            ))
            topCue = DirectorCue(
                id: "dead-mic",
                message: "Mic is muted or dead — check receiver!",
                icon: "waveform.slash",
                severity: .critical,
                category: .audio
            )
        } else if requireExternalMic && !audioMetrics.micSource.isExternal {
            items.append(DiagnosticItem(
                id: "mic",
                title: "External Mic Not Connected",
                detail: "Currently using \(audioMetrics.micPortName). Plug in your lav/USB-C mic.",
                icon: "mic.badge.xmark",
                severity: .warning
            ))
            topCue = DirectorCue(
                id: "ext-mic-missing",
                message: "External mic not connected — using iPhone mic",
                icon: "mic.badge.xmark",
                severity: .warning,
                category: .audio
            )
        } else if audioMetrics.isClipping {
            items.append(DiagnosticItem(
                id: "mic",
                title: "Audio Clipping / Peaking",
                detail: "Signal hit \(Int(audioMetrics.peakDB)) dBFS. Lower gain or move mic 2 inches away.",
                icon: "speaker.wave.3.fill",
                severity: .warning
            ))
            topCue = DirectorCue(
                id: "clipping",
                message: "Audio peaking — back off the mic slightly",
                icon: "speaker.wave.3.fill",
                severity: .warning,
                category: .audio
            )
        } else {
            items.append(DiagnosticItem(
                id: "mic",
                title: audioMetrics.micPortName,
                detail: audioMetrics.micSource.isExternal ? "External mic active & clean signal" : "Built-in mic active (tap to require external)",
                icon: audioMetrics.micSource.icon,
                severity: .good
            ))
        }

        // 2. Room noise floor
        if audioMetrics.noiseFloorDB > -36 {
            items.append(DiagnosticItem(
                id: "noise",
                title: "Noisy Background (\(Int(audioMetrics.noiseFloorDB)) dB)",
                detail: "Turn off AC/fan or move closer to the mic for crisp voice audio.",
                icon: "ear.trianglebadge.exclamationmark",
                severity: .warning
            ))
        } else {
            items.append(DiagnosticItem(
                id: "noise",
                title: "Quiet Studio Floor (\(Int(audioMetrics.noiseFloorDB)) dB)",
                detail: "Clean background noise level for talking-head clarity.",
                icon: "waveform",
                severity: .good
            ))
        }

        // 3. Lighting check
        if sceneBrightness < 0.24 {
            items.append(DiagnosticItem(
                id: "light",
                title: "Too Dark / Underexposed",
                detail: "Face a window or turn on a key light so your eyes pop.",
                icon: "sun.min.fill",
                severity: .warning
            ))
        } else if sceneBrightness > 0.84 {
            items.append(DiagnosticItem(
                id: "light",
                title: "Overexposed / Backlit",
                detail: "Avoid bright windows behind you; tap your face to lock exposure.",
                icon: "sun.max.trianglebadge.exclamationmark",
                severity: .warning
            ))
        } else {
            items.append(DiagnosticItem(
                id: "light",
                title: "Balanced Exposure",
                detail: "Face brightness is in the clean Reels range.",
                icon: "sun.max.fill",
                severity: .good
            ))
        }

        // 4. Orientation check
        let orientation = UIDevice.current.orientation
        let landscape = orientation == .landscapeLeft || orientation == .landscapeRight
        isLandscapeWarning = landscape
        if landscape {
            items.append(DiagnosticItem(
                id: "orientation",
                title: "Hold Vertically (9:16)",
                detail: "Rotate your iPhone upright for full-screen Instagram Reels.",
                icon: "iphone.landscape",
                severity: .warning
            ))
            if topCue == nil {
                topCue = DirectorCue(
                    id: "landscape",
                    message: "Rotate phone upright (9:16) for Reels",
                    icon: "iphone.landscape",
                    severity: .warning,
                    category: .hardware
                )
            }
        }

        // 5. Speech Recognition readiness (required for live 0-3s viral hook scoring)
        let speechStatus = SFSpeechRecognizer.authorizationStatus()
        if speechStatus == .denied || speechStatus == .restricted {
            items.append(DiagnosticItem(
                id: "speech",
                title: "Speech Recognition Disabled",
                detail: "Enable Speech Recognition in iPhone Settings → HookDirector to score your hooks.",
                icon: "waveform.badge.exclamationmark",
                severity: .warning
            ))
        }

        // 6. Storage & Battery check
        let freeGB = availableStorageGB()
        if freeGB < 1.5 {
            items.append(DiagnosticItem(
                id: "storage",
                title: "Low Storage (\(String(format: "%.1f", freeGB)) GB left)",
                detail: "Free up space before filming 4K/1080p Reels.",
                icon: "externaldrive.badge.exclamationmark",
                severity: .critical
            ))
        } else {
            items.append(DiagnosticItem(
                id: "storage",
                title: "Storage Ready (\(String(format: "%.0f", freeGB)) GB free)",
                detail: "Plenty of space for multiple takes.",
                icon: "internaldrive",
                severity: .good
            ))
        }

        let batteryLevel = UIDevice.current.batteryLevel
        if batteryLevel >= 0 && batteryLevel < 0.15 {
            items.append(DiagnosticItem(
                id: "battery",
                title: "Low Battery (\(Int(batteryLevel * 100))%)",
                detail: "Plug in power so recording doesn't drop mid-take.",
                icon: "battery.25",
                severity: .warning
            ))
        }

        self.diagnostics = items
        self.urgentHardwareCue = topCue
    }

    private func observeSystemNotifications() {
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshAudioRoute()
        }

        orientationObserver = NotificationCenter.default.addObserver(
            forName: UIDevice.orientationDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.evaluateDiagnostics()
        }
    }

    private func availableStorageGB() -> Double {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        if let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let bytes = values.volumeAvailableCapacityForImportantUsage {
            return Double(bytes) / 1_073_741_824.0
        }
        return 10.0
    }
}
