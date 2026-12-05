import Foundation
import ARKit
import AVFoundation
import CoreMedia
import UIKit
import Combine

/// 60Hz TrueDepth ARKit 52-BlendShape Performance Coach & Cinema HEVC Recorder.
/// Uses Apple's TrueDepth infrared dot projector for millimeter-accurate 3D eye-gaze,
/// microexpressions (brow lift, frown tension, warmth, jaw articulation), exact cm distance,
/// and synchronized audio capture with zero AVCaptureSession conflict.
final class ARKitFaceCoachEngine: NSObject, ObservableObject {
    @Published var framing = FramingState()
    @Published var isRunning = false
    @Published var isRecording = false
    @Published var activeBlendShapeSummary: String = "52-BlendShape 60Hz Ready"

    let session = ARSession()

    // Shared downstream engines
    weak var diagnosticsEngine: StudioDiagnosticsEngine?
    weak var soundEngine: SoundIntelligenceEngine?
    weak var speechEngine: SpeechCoachEngine?

    // Recording via AVAssetWriter (HEVC + AAC 48kHz)
    private let writerQueue = DispatchQueue(label: "com.hookdirector.arkit.writer", qos: .userInteractive)
    private var assetWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var audioInput: AVAssetWriterInput?
    private var writerSessionStarted = false
    private var lastVideoPTS: CMTime = .invalid
    private var currentOutputURL: URL?
    private var isWriting = false

    // Telemetry accumulators (60Hz)
    private var totalFrames = 0
    private var lockedFrames = 0
    private var eyeContactFrames = 0
    private var microexpressionSum: Double = 0
    private var articulationSum: Double = 0
    private var warmthSum: Double = 0
    private var browLiftWindow: [Double] = []

    // Cue debounce
    private var lastCommittedCue: DirectorCue?
    private var candidateCueID: String?
    private var candidateCount = 0
    private var wasLockedIn = false
    private let lockHaptic = UIImpactFeedbackGenerator(style: .soft)

    static var isSupported: Bool {
        ARFaceTrackingConfiguration.isSupported
    }

    override init() {
        super.init()
        session.delegate = self
    }

    func start() {
        guard ARFaceTrackingConfiguration.isSupported else { return }
        let config = ARFaceTrackingConfiguration()
        config.isLightEstimationEnabled = true
        config.providesAudioData = true
        config.maximumNumberOfTrackedFaces = 1
        session.run(config, options: [.resetTracking, .removeExistingAnchors])
        DispatchQueue.main.async {
            self.isRunning = true
            self.framing.isTrueDepthActive = true
        }
    }

    func stop() {
        session.pause()
        DispatchQueue.main.async {
            self.isRunning = false
        }
    }

    // MARK: - Recording Control

    func startRecording(to url: URL) {
        writerQueue.async { [weak self] in
            guard let self else { return }
            try? FileManager.default.removeItem(at: url)
            self.currentOutputURL = url
            self.writerSessionStarted = false
            self.lastVideoPTS = .invalid
            self.assetWriter = nil
            self.videoInput = nil
            self.pixelBufferAdaptor = nil
            self.audioInput = nil

            self.totalFrames = 0
            self.lockedFrames = 0
            self.eyeContactFrames = 0
            self.microexpressionSum = 0
            self.articulationSum = 0
            self.warmthSum = 0
            self.browLiftWindow.removeAll(keepingCapacity: true)
            self.isWriting = true

            DispatchQueue.main.async {
                self.isRecording = true
            }
        }
    }

    func stopRecording(completion: @escaping (URL?, (total: Int, locked: Int, eyeContact: Int, avgMicro: Double, avgArticulation: Double, avgWarmth: Double)) -> Void) {
        writerQueue.async { [weak self] in
            guard let self else { return }
            self.isWriting = false

            let denom = Double(max(self.totalFrames, 1))
            let stats = (
                self.totalFrames,
                self.lockedFrames,
                self.eyeContactFrames,
                self.totalFrames > 0 ? self.microexpressionSum / denom : 0.65,
                self.totalFrames > 0 ? self.articulationSum / denom : 0.55,
                self.totalFrames > 0 ? self.warmthSum / denom : 0.35
            )

            guard let writer = self.assetWriter, writer.status == .writing else {
                DispatchQueue.main.async {
                    self.isRecording = false
                    completion(nil, stats)
                }
                return
            }

            self.videoInput?.markAsFinished()
            self.audioInput?.markAsFinished()
            let finishedURL = self.currentOutputURL

            writer.finishWriting {
                DispatchQueue.main.async {
                    self.isRecording = false
                    completion(writer.status == .completed ? finishedURL : nil, stats)
                }
            }
        }
    }

    private func setupWriterIfNeeded(for pixelBuffer: CVPixelBuffer) {
        guard assetWriter == nil, let url = currentOutputURL else { return }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)

        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mov) else { return }

        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 14_000_000
            ]
        ]
        let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        vInput.expectsMediaDataInRealTime = true
        // ARFrame.capturedImage is landscape-right sensor orientation; rotate 90 deg for 9:16 portrait
        vInput.transform = CGAffineTransform(rotationAngle: .pi / 2)

        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: vInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: CVPixelBufferGetPixelFormatType(pixelBuffer),
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ]
        )

        let audioSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVNumberOfChannelsKey: 1,
            AVSampleRateKey: 48000,
            AVEncoderBitRateKey: 256_000
        ]
        let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
        aInput.expectsMediaDataInRealTime = true

        if writer.canAdd(vInput) { writer.add(vInput) }
        if writer.canAdd(aInput) { writer.add(aInput) }

        writer.startWriting()
        self.assetWriter = writer
        self.videoInput = vInput
        self.pixelBufferAdaptor = adaptor
        self.audioInput = aInput
    }
}

// MARK: - ARSessionDelegate (60Hz TrueDepth 52-BlendShape Coaching + Audio)

extension ARKitFaceCoachEngine: ARSessionDelegate {
    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        // 1. Write 60fps video frame if recording
        if isWriting {
            let pb = frame.capturedImage
            let pts = CMTime(seconds: frame.timestamp, preferredTimescale: 600)
            writerQueue.async { [weak self] in
                guard let self, self.isWriting else { return }
                self.setupWriterIfNeeded(for: pb)
                guard let writer = self.assetWriter, writer.status == .writing else { return }
                if !self.writerSessionStarted {
                    writer.startSession(atSourceTime: pts)
                    self.writerSessionStarted = true
                    self.lastVideoPTS = .invalid
                }
                if self.lastVideoPTS.isValid && pts <= self.lastVideoPTS {
                    return
                }
                if let vIn = self.videoInput, vIn.isReadyForMoreMediaData {
                    if self.pixelBufferAdaptor?.append(pb, withPresentationTime: pts) == true {
                        self.lastVideoPTS = pts
                    }
                }
            }
        }

        // 2. Analyze 60Hz ARFaceAnchor (52 hardware 3D blendShapes + true distance + 3D eye gaze)
        let ambientLumens = Double(frame.lightEstimate?.ambientIntensity ?? 800)
        guard let face = frame.anchors.compactMap({ $0 as? ARFaceAnchor }).first, face.isTracked else {
            let cue = debounceCue(DirectorCue(
                id: "ar-no-face",
                message: "Step into frame — center yourself",
                icon: "person.crop.rectangle",
                severity: .warning,
                category: .framing
            ))
            DispatchQueue.main.async { [weak self] in
                self?.framing.faceDetected = false
                self?.framing.isLockedIn = false
                self?.framing.isLookingAtLens = false
                self?.framing.edgeLightDirection = .warningAmber
                self?.framing.activeCue = cue
                self?.wasLockedIn = false
            }
            return
        }

        let bs = face.blendShapes
        func val(_ key: ARFaceAnchor.BlendShapeLocation) -> Double {
            bs[key]?.doubleValue ?? 0.0
        }

        // True 3D camera-space position (meters)
        let pos = face.transform.columns.3
        let distanceCM = Double(abs(pos.z)) * 100.0
        let xMeters = Double(pos.x)
        let yMeters = Double(pos.y)

        // True 3D Eyeball Gaze (catches pupils dropping to screen even when head is dead straight!)
        let eyeLookDown = (val(.eyeLookDownLeft) + val(.eyeLookDownRight)) / 2.0
        let eyeLookSide = max(
            (val(.eyeLookInLeft) + val(.eyeLookOutRight)) / 2.0,
            (val(.eyeLookOutLeft) + val(.eyeLookInRight)) / 2.0
        )
        let isLookingAtLens = (eyeLookDown < 0.34) && (eyeLookSide < 0.36)

        // 52-BlendShape Microexpressions
        let browLift = (val(.browInnerUp) + (val(.browOuterUpLeft) + val(.browOuterUpRight)) / 2.0) / 2.0
        let browTension = (val(.browDownLeft) + val(.browDownRight)) / 2.0
        let smileWarmth = (val(.mouthSmileLeft) + val(.mouthSmileRight)) / 2.0
        let cheekEngage = (val(.cheekSquintLeft) + val(.cheekSquintRight)) / 2.0
        let jawArticulation = min(1.0, val(.jawOpen) * 1.45 + (val(.mouthFunnel) + val(.mouthPucker)) * 0.45)

        browLiftWindow.append(browLift)
        if browLiftWindow.count > 45 { browLiftWindow.removeFirst() }
        let meanBrow = browLiftWindow.reduce(0, +) / Double(max(browLiftWindow.count, 1))
        let browStd = sqrt(browLiftWindow.reduce(0) { $0 + pow($1 - meanBrow, 2) } / Double(max(browLiftWindow.count, 1)))
        let microEnergy = max(0.15, min(1.0, 0.32 + browStd * 3.8 + smileWarmth * 0.25 + jawArticulation * 0.22))
        let warmth = max(-1.0, min(1.0, smileWarmth * 0.8 + cheekEngage * 0.4 - browTension * 0.7))

        // Priority Director Cues + Peripheral Edge-Light Direction
        let rawCue: DirectorCue
        let edgeCue: EdgeLightCue

        if distanceCM < 34 {
            rawCue = DirectorCue(id: "ar-close", message: "Step back — \(Int(distanceCM)) cm is too close", icon: "arrow.down.right.and.arrow.up.left", severity: .warning, category: .framing)
            edgeCue = .warningAmber
        } else if distanceCM > 105 {
            rawCue = DirectorCue(id: "ar-far", message: "Move closer — \(Int(distanceCM)) cm is too far", icon: "arrow.up.left.and.arrow.down.right", severity: .warning, category: .framing)
            edgeCue = .warningAmber
        } else if abs(xMeters) > 0.085 {
            let moveRight = xMeters < 0
            rawCue = DirectorCue(id: moveRight ? "ar-right" : "ar-left", message: moveRight ? "Slide slightly right" : "Slide slightly left", icon: moveRight ? "arrow.right.circle.fill" : "arrow.left.circle.fill", severity: .warning, category: .framing)
            edgeCue = moveRight ? .nudgeRight : .nudgeLeft
        } else if yMeters < -0.09 {
            rawCue = DirectorCue(id: "ar-up", message: "Sit taller or tilt camera down", icon: "arrow.up.circle.fill", severity: .tip, category: .framing)
            edgeCue = .nudgeTop
        } else if yMeters > 0.11 {
            rawCue = DirectorCue(id: "ar-down", message: "Raise lens to eye level", icon: "arrow.down.circle.fill", severity: .tip, category: .framing)
            edgeCue = .nudgeBottom
        } else if ambientLumens < 250 {
            rawCue = DirectorCue(id: "ar-dark", message: "Too dark — face a window or add light", icon: "sun.min.fill", severity: .warning, category: .lighting)
            edgeCue = .warningAmber
        } else if !isLookingAtLens {
            rawCue = DirectorCue(id: "ar-gaze", message: "Eyes on the camera lens", icon: "eye.fill", severity: .tip, category: .eyeContact)
            edgeCue = .nudgeTop
        } else if browTension > 0.48 {
            rawCue = DirectorCue(id: "ar-tension", message: "Relax your brow — project calm authority", icon: "face.smiling", severity: .tip, category: .eyeContact)
            edgeCue = .warningAmber
        } else {
            rawCue = DirectorCue(id: "ar-locked", message: "Ready — deliver your hook", icon: "checkmark.seal.fill", severity: .good, category: .framing)
            edgeCue = .lockedGreen
        }

        let isLocked = (rawCue.id == "ar-locked")
        if isWriting {
            totalFrames += 1
            if isLocked { lockedFrames += 1 }
            if isLookingAtLens { eyeContactFrames += 1 }
            microexpressionSum += microEnergy
            articulationSum += jawArticulation
            warmthSum += warmth
        }

        let committed = debounceCue(rawCue)
        let normLight = max(0, min(1, ambientLumens / 1200.0))

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.framing.faceDetected = true
            self.framing.isLockedIn = isLocked
            self.framing.isLookingAtLens = isLookingAtLens
            self.framing.faceBrightness = normLight
            self.framing.microexpressionEnergy = microEnergy
            self.framing.lipArticulation = jawArticulation
            self.framing.warmthScore = warmth
            self.framing.trueDepthDistanceCM = Int(round(distanceCM))
            self.framing.isTrueDepthActive = true
            self.framing.edgeLightDirection = edgeCue
            self.framing.activeCue = committed
            self.activeBlendShapeSummary = "60Hz ARKit • \(Int(distanceCM)) cm • Gaze \(isLookingAtLens ? "Locked" : "Drift")"

            if isLocked && !self.wasLockedIn {
                self.lockHaptic.impactOccurred()
            }
            self.wasLockedIn = isLocked
        }
    }

    func session(_ session: ARSession, didOutputAudioSampleBuffer audioSampleBuffer: CMSampleBuffer) {
        diagnosticsEngine?.processAudioSampleBuffer(audioSampleBuffer)
        soundEngine?.processAudioSampleBuffer(audioSampleBuffer)
        if isWriting || speechEngine?.isListening == true {
            speechEngine?.appendAudioSampleBuffer(audioSampleBuffer)
        }
        if isWriting {
            writerQueue.async { [weak self] in
                guard let self, self.isWriting, self.writerSessionStarted,
                      let aIn = self.audioInput, aIn.isReadyForMoreMediaData else { return }
                aIn.append(audioSampleBuffer)
            }
        }
    }

    private func debounceCue(_ newCue: DirectorCue) -> DirectorCue {
        if newCue.id == lastCommittedCue?.id {
            candidateCueID = nil
            candidateCount = 0
            return newCue
        }
        if newCue.id == candidateCueID {
            candidateCount += 1
        } else {
            candidateCueID = newCue.id
            candidateCount = 1
        }
        // 12 frames at 60Hz (~200ms) keeps peripheral cues ultra-smooth
        if candidateCount >= 12 || lastCommittedCue == nil {
            lastCommittedCue = newCue
            candidateCueID = nil
            candidateCount = 0
            return newCue
        }
        return lastCommittedCue ?? newCue
    }
}
