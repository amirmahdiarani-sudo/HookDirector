import Foundation
import Vision
import CoreVideo
import CoreImage
import Combine
import UIKit

final class VisionDirectorEngine: ObservableObject {
    @Published var framing = FramingState()

    private let visionQueue = DispatchQueue(label: "com.hookdirector.vision", qos: .userInitiated)
    private var isProcessingFrame = false
    private var lastFrameTime: CFTimeInterval = 0
    private let minFrameInterval: CFTimeInterval = 1.0 / 12.0 // 12 FPS analysis

    // Stability tracking
    private var previousAnchor: CGPoint?
    private var jitterHistory: [CGFloat] = []

    // Cue debounce so coaching pills stay calm and readable
    private var candidateCueID: String?
    private var candidateCueFrames: Int = 0
    private var lastCommittedCue: DirectorCue?

    // Recording telemetry accumulators
    private var isRecording = false
    private var totalFrames = 0
    private var lockedFrames = 0
    private var eyeContactFrames = 0
    private var gestureFrames = 0
    private var stabilitySum: Double = 0
    private var qualitySum: Double = 0
    private var microexpressionSum: Double = 0
    private var articulationSum: Double = 0
    private var warmthSum: Double = 0

    // Microexpression sliding window (brow-to-eye ratio variance)
    private var browLiftHistory: [Double] = []

    // Periodic body/hand pose counter (runs every 3rd Vision frame ~4 FPS on Neural Engine)
    private var poseFrameCounter = 0
    private var latestShoulderTilt: Double = 0
    private var latestHandGestureActive = false

    // Haptic lock-in feedback
    private var wasLockedIn = false
    private let lockHaptic = UIImpactFeedbackGenerator(style: .soft)

    func beginRecordingTelemetry() {
        visionQueue.async { [weak self] in
            self?.isRecording = true
            self?.totalFrames = 0
            self?.lockedFrames = 0
            self?.eyeContactFrames = 0
            self?.gestureFrames = 0
            self?.stabilitySum = 0
            self?.qualitySum = 0
            self?.microexpressionSum = 0
            self?.articulationSum = 0
            self?.warmthSum = 0
            self?.browLiftHistory.removeAll(keepingCapacity: true)
        }
    }

    func finishRecordingTelemetry() -> (
        total: Int,
        locked: Int,
        eyeContact: Int,
        gestures: Int,
        avgStability: Double,
        avgQuality: Double,
        avgMicroexpression: Double,
        avgArticulation: Double,
        avgWarmth: Double
    ) {
        var result = (0, 0, 0, 0, 0.85, 0.75, 0.65, 0.55, 0.35)
        visionQueue.sync {
            self.isRecording = false
            let denom = Double(max(self.totalFrames, 1))
            result = (
                self.totalFrames,
                self.lockedFrames,
                self.eyeContactFrames,
                self.gestureFrames,
                self.totalFrames > 0 ? self.stabilitySum / denom : 0.85,
                self.totalFrames > 0 ? self.qualitySum / denom : 0.75,
                self.totalFrames > 0 ? self.microexpressionSum / denom : 0.65,
                self.totalFrames > 0 ? self.articulationSum / denom : 0.55,
                self.totalFrames > 0 ? self.warmthSum / denom : 0.35
            )
        }
        return result
    }

    func processVideoPixelBuffer(_ pixelBuffer: CVPixelBuffer, isFrontCamera: Bool, trueDepthDistanceCM: Double? = nil) {
        let now = CACurrentMediaTime()
        guard now - lastFrameTime >= minFrameInterval, !isProcessingFrame else { return }
        lastFrameTime = now
        isProcessingFrame = true

        visionQueue.async { [weak self] in
            guard let self else { return }
            defer { self.isProcessingFrame = false }

            let orientation: CGImagePropertyOrientation = isFrontCamera ? .upMirrored : .up
            let landmarksReq = VNDetectFaceLandmarksRequest()
            landmarksReq.revision = VNDetectFaceLandmarksRequestRevision3

            let qualityReq = VNDetectFaceCaptureQualityRequest()
            qualityReq.revision = VNDetectFaceCaptureQualityRequestRevision3

            self.poseFrameCounter += 1
            let runPoseThisFrame = (self.poseFrameCounter % 3 == 0)
            let bodyPoseReq = VNDetectHumanBodyPoseRequest()
            let handPoseReq = VNDetectHumanHandPoseRequest()
            handPoseReq.maximumHandCount = 2

            var requests: [VNRequest] = [landmarksReq, qualityReq]
            if runPoseThisFrame {
                requests.append(bodyPoseReq)
                requests.append(handPoseReq)
            }

            let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation, options: [:])
            do {
                try handler.perform(requests)
            } catch {
                return
            }

            if runPoseThisFrame {
                self.latestHandGestureActive = !(handPoseReq.results?.isEmpty ?? true)
                if let body = bodyPoseReq.results?.first,
                   let leftShoulder = try? body.recognizedPoint(.leftShoulder),
                   let rightShoulder = try? body.recognizedPoint(.rightShoulder),
                   leftShoulder.confidence > 0.35 && rightShoulder.confidence > 0.35 {
                    let dy = leftShoulder.location.y - rightShoulder.location.y
                    let dx = max(abs(leftShoulder.location.x - rightShoulder.location.x), 0.01)
                    self.latestShoulderTilt = abs(atan2(dy, dx) * 180.0 / .pi)
                } else {
                    self.latestShoulderTilt = 0
                }
            }

            let faces = landmarksReq.results ?? []
            let primaryFace = faces.max(by: { ($0.boundingBox.width * $0.boundingBox.height) < ($1.boundingBox.width * $1.boundingBox.height) })

            let qualityObservation = qualityReq.results?.max(by: {
                ($0.boundingBox.width * $0.boundingBox.height) < ($1.boundingBox.width * $1.boundingBox.height)
            })
            let captureQuality = Double(qualityObservation?.faceCaptureQuality ?? 0.72)

            let luma = self.measureFaceVsBackgroundLuma(pixelBuffer: pixelBuffer, faceBox: primaryFace?.boundingBox)

            self.updateFramingState(
                face: primaryFace,
                faceBrightness: luma.face,
                backgroundBrightness: luma.background,
                captureQuality: captureQuality,
                trueDepthDistanceCM: trueDepthDistanceCM
            )
        }
    }

    private func updateFramingState(
        face: VNFaceObservation?,
        faceBrightness: Double,
        backgroundBrightness: Double,
        captureQuality: Double,
        trueDepthDistanceCM: Double?
    ) {
        let isBacklit = (backgroundBrightness - faceBrightness) > 0.28 && faceBrightness < 0.42

        guard let face else {
            let cue = DirectorCue(
                id: "no-face",
                message: "Step into frame — center yourself in the guide",
                icon: "person.crop.rectangle",
                severity: .warning,
                category: .framing
            )
            let committed = debounceCue(cue)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.framing.faceDetected = false
                self.framing.isLockedIn = false
                self.framing.isLookingAtLens = false
                self.framing.faceBrightness = faceBrightness
                self.framing.backgroundBrightness = backgroundBrightness
                self.framing.isBacklit = isBacklit
                self.framing.edgeLightDirection = .warningAmber
                self.framing.activeCue = committed
                self.wasLockedIn = false
            }
            return
        }

        // Convert Vision bottom-left normalized box to top-left UI normalized coordinates
        let vb = face.boundingBox
        let uiRect = CGRect(
            x: vb.minX,
            y: 1.0 - vb.maxY,
            width: vb.width,
            height: vb.height
        )
        let center = CGPoint(x: uiRect.midX, y: uiRect.midY)

        // Compute true eye midpoint from Vision face landmarks when available
        let eyeMid = computeEyeMidpoint(face: face, uiRect: uiRect) ?? CGPoint(x: uiRect.midX, y: uiRect.minY + uiRect.height * 0.36)

        // Ideal Instagram Reels talking-head target:
        // Horizontal center = 0.50 (± 0.085)
        // Vertical eye-line = 0.31 (golden upper-third so face clears Reels bottom UI & right action stack)
        let hOffset = eyeMid.x - 0.50
        let vOffset = eyeMid.y - 0.31
        let heightRatio = uiRect.height

        let rollDeg = (face.roll?.doubleValue ?? 0) * 180.0 / .pi
        let yawDeg = (face.yaw?.doubleValue ?? 0) * 180.0 / .pi

        // Stability check
        var stability = 1.0
        if let prev = previousAnchor {
            let dist = hypot(eyeMid.x - prev.x, eyeMid.y - prev.y)
            jitterHistory.append(dist)
            if jitterHistory.count > 10 { jitterHistory.removeFirst() }
            let avgJitter = jitterHistory.reduce(0, +) / CGFloat(jitterHistory.count)
            stability = max(0, min(1, 1.0 - Double(avgJitter * 18.0)))
        }
        previousAnchor = eyeMid

        let pupilsLookingDown = arePupilsLookingDown(face: face)
        let goodEyeContact = abs(yawDeg) <= 17.0 && !pupilsLookingDown

        let isTooFar: Bool
        let isTooClose: Bool
        if let cm = trueDepthDistanceCM {
            isTooFar = cm > 105
            isTooClose = cm < 36
        } else {
            isTooFar = heightRatio < 0.14
            isTooClose = heightRatio > 0.43
        }

        // Priority coaching evaluation (strictest impact on retention first)
        let rawCue: DirectorCue
        let edgeCue: EdgeLightCue
        if isTooFar {
            let msg = trueDepthDistanceCM.map { "Move closer — \(Int($0)) cm is too far" }
                ?? "Move closer — chest-up framing holds retention"
            rawCue = DirectorCue(
                id: "too-far",
                message: msg,
                icon: "arrow.up.left.and.arrow.down.right",
                severity: .warning,
                category: .framing
            )
            edgeCue = .warningAmber
        } else if isTooClose {
            let msg = trueDepthDistanceCM.map { "Step back — \(Int($0)) cm is too close" }
                ?? "Step back slightly — leave room for hooks & captions"
            rawCue = DirectorCue(
                id: "too-close",
                message: msg,
                icon: "arrow.down.right.and.arrow.up.left",
                severity: .warning,
                category: .framing
            )
            edgeCue = .warningAmber
        } else if abs(hOffset) > 0.085 {
            let moveRight = hOffset < 0
            rawCue = DirectorCue(
                id: moveRight ? "move-right" : "move-left",
                message: moveRight ? "Slide slightly right" : "Slide slightly left",
                icon: moveRight ? "arrow.right.circle.fill" : "arrow.left.circle.fill",
                severity: .warning,
                category: .framing
            )
            edgeCue = moveRight ? .nudgeRight : .nudgeLeft
        } else if vOffset > 0.10 {
            rawCue = DirectorCue(
                id: "too-low",
                message: "Sit taller or tilt camera down",
                icon: "arrow.up.circle.fill",
                severity: .tip,
                category: .framing
            )
            edgeCue = .nudgeTop
        } else if vOffset < -0.095 {
            rawCue = DirectorCue(
                id: "too-high",
                message: "Raise lens to eye level",
                icon: "arrow.down.circle.fill",
                severity: .tip,
                category: .framing
            )
            edgeCue = .nudgeBottom
        } else if isBacklit {
            rawCue = DirectorCue(
                id: "backlit",
                message: "Harsh backlight — turn toward the light",
                icon: "sun.max.trianglebadge.exclamationmark",
                severity: .warning,
                category: .lighting
            )
            edgeCue = .criticalRed
        } else if faceBrightness < 0.23 {
            rawCue = DirectorCue(
                id: "dark-face",
                message: "Too dark — face a window or add light",
                icon: "sun.min.fill",
                severity: .warning,
                category: .lighting
            )
            edgeCue = .warningAmber
        } else if !goodEyeContact {
            rawCue = DirectorCue(
                id: "eye-contact",
                message: "Eyes on the camera lens",
                icon: "eye.fill",
                severity: .tip,
                category: .eyeContact
            )
            edgeCue = .nudgeTop
        } else if abs(rollDeg) > 12.0 {
            rawCue = DirectorCue(
                id: "head-tilt",
                message: "Level your phone",
                icon: "level.fill",
                severity: .tip,
                category: .framing
            )
            edgeCue = .warningAmber
        } else if latestShoulderTilt > 13.0 {
            rawCue = DirectorCue(
                id: "posture",
                message: "Square your shoulders — sit tall",
                icon: "figure.stand",
                severity: .tip,
                category: .framing
            )
            edgeCue = .warningAmber
        } else if stability < 0.45 {
            rawCue = DirectorCue(
                id: "shaky",
                message: "Hold steady or use a tripod",
                icon: "hand.raised.slash.fill",
                severity: .tip,
                category: .framing
            )
            edgeCue = .warningAmber
        } else if captureQuality < 0.22 {
            rawCue = DirectorCue(
                id: "blur-lens",
                message: "Soft focus — wipe lens or tap face",
                icon: "camera.metering.center.weighted",
                severity: .tip,
                category: .lighting
            )
            edgeCue = .warningAmber
        } else {
            rawCue = DirectorCue(
                id: "locked-in",
                message: "Ready — deliver your hook",
                icon: "checkmark.seal.fill",
                severity: .good,
                category: .framing
            )
            edgeCue = .lockedGreen
        }

        let isLocked = (rawCue.id == "locked-in")
        let micro = analyzeMicroexpressions(face: face)

        if isRecording {
            totalFrames += 1
            if isLocked { lockedFrames += 1 }
            if goodEyeContact { eyeContactFrames += 1 }
            if latestHandGestureActive { gestureFrames += 1 }
            stabilitySum += stability
            qualitySum += captureQuality
            microexpressionSum += micro.energy
            articulationSum += micro.articulation
            warmthSum += micro.warmth
        }

        let committed = debounceCue(rawCue)
        let handActive = latestHandGestureActive
        let shoulderTilt = latestShoulderTilt

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.framing.faceDetected = true
            self.framing.faceCenter = center
            self.framing.eyeMidpoint = eyeMid
            self.framing.faceBounds = uiRect
            self.framing.faceHeightRatio = heightRatio
            self.framing.horizontalOffset = hOffset
            self.framing.verticalOffset = vOffset
            self.framing.rollDegrees = rollDeg
            self.framing.yawDegrees = yawDeg
            self.framing.stabilityScore = stability
            self.framing.faceBrightness = faceBrightness
            self.framing.backgroundBrightness = backgroundBrightness
            self.framing.isBacklit = isBacklit
            self.framing.faceCaptureQuality = captureQuality
            self.framing.isLockedIn = isLocked
            self.framing.isLookingAtLens = goodEyeContact
            self.framing.handGestureActive = handActive
            self.framing.shoulderTiltDegrees = shoulderTilt
            self.framing.microexpressionEnergy = micro.energy
            self.framing.lipArticulation = micro.articulation
            self.framing.warmthScore = micro.warmth
            self.framing.edgeLightDirection = edgeCue
            self.framing.trueDepthDistanceCM = trueDepthDistanceCM.map { Int(round($0)) }
            self.framing.isTrueDepthActive = (trueDepthDistanceCM != nil)
            self.framing.activeCue = committed

            if isLocked && !self.wasLockedIn {
                self.lockHaptic.impactOccurred()
            }
            self.wasLockedIn = isLocked
        }
    }

    private func computeEyeMidpoint(face: VNFaceObservation, uiRect: CGRect) -> CGPoint? {
        guard let landmarks = face.landmarks,
              let leftEye = landmarks.leftEye,
              let rightEye = landmarks.rightEye,
              !leftEye.normalizedPoints.isEmpty,
              !rightEye.normalizedPoints.isEmpty else {
            return nil
        }

        let leftCenter = averagePoint(leftEye.normalizedPoints)
        let rightCenter = averagePoint(rightEye.normalizedPoints)
        let midInFace = CGPoint(
            x: (leftCenter.x + rightCenter.x) / 2.0,
            y: (leftCenter.y + rightCenter.y) / 2.0
        )

        // Vision landmark coordinates are normalized within face.boundingBox (bottom-left origin)
        let normX = uiRect.minX + midInFace.x * uiRect.width
        let normY = uiRect.minY + (1.0 - midInFace.y) * uiRect.height
        return CGPoint(x: normX, y: normY)
    }

    /// Measures real-time facial microexpressions from Vision 65-point landmarks:
    /// 1. Eyebrow dynamic lift (expressiveness vs. deadpan)
    /// 2. Lip aperture ratio (open enunciation vs. mumbling)
    /// 3. Mouth-corner warmth (approachable charisma vs. tense frown)
    private func analyzeMicroexpressions(face: VNFaceObservation) -> (energy: Double, articulation: Double, warmth: Double) {
        guard let landmarks = face.landmarks else { return (0.6, 0.5, 0.25) }

        // 1. Eyebrow lift relative to eyes
        var browLift = 0.08
        if let lb = landmarks.leftEyebrow?.normalizedPoints, !lb.isEmpty,
           let rb = landmarks.rightEyebrow?.normalizedPoints, !rb.isEmpty,
           let le = landmarks.leftEye?.normalizedPoints, !le.isEmpty,
           let re = landmarks.rightEye?.normalizedPoints, !re.isEmpty {
            let leftDist = Double(averagePoint(lb).y - averagePoint(le).y)
            let rightDist = Double(averagePoint(rb).y - averagePoint(re).y)
            browLift = max(0, (leftDist + rightDist) / 2.0)
        }
        browLiftHistory.append(browLift)
        if browLiftHistory.count > 24 { browLiftHistory.removeFirst() }
        let meanBrow = browLiftHistory.reduce(0, +) / Double(max(browLiftHistory.count, 1))
        let browVar = browLiftHistory.reduce(0) { $0 + pow($1 - meanBrow, 2) } / Double(max(browLiftHistory.count, 1))
        let browDynamics = min(1.0, sqrt(browVar) * 45.0) // Expressive brow movement

        // 2. Lip articulation & warmth from outerLips
        var articulation = 0.45
        var warmth = 0.25
        if let lips = landmarks.outerLips?.normalizedPoints, lips.count >= 6 {
            let ys = lips.map(\.y)
            let xs = lips.map(\.x)
            if let minY = ys.min(), let maxY = ys.max(), let minX = xs.min(), let maxX = xs.max() {
                let width = max(Double(maxX - minX), 0.05)
                let height = Double(maxY - minY)
                // Open mouth articulation ratio (~0.25 closed, ~0.55+ animated speaking)
                articulation = max(0, min(1, (height / width - 0.16) / 0.42))

                // Compare left/right mouth corners to vertical center of lips
                let midY = Double((minY + maxY) / 2.0)
                if let leftCorner = lips.min(by: { $0.x < $1.x }),
                   let rightCorner = lips.max(by: { $0.x < $1.x }) {
                    let cornerAvgY = Double((leftCorner.y + rightCorner.y) / 2.0)
                    // Vision Y increases upward, so higher corners = warmer smile
                    warmth = max(-1.0, min(1.0, (cornerAvgY - midY) * 18.0))
                }
            }
        }

        let energy = max(0.15, min(1.0, 0.35 + browDynamics * 0.40 + articulation * 0.25))
        return (energy, articulation, warmth)
    }

    /// Detects when the speaker's pupils drop below eye center (looking at screen instead of top camera lens)
    private func arePupilsLookingDown(face: VNFaceObservation) -> Bool {
        guard let lm = face.landmarks,
              let leftEye = lm.leftEye?.normalizedPoints, !leftEye.isEmpty,
              let rightEye = lm.rightEye?.normalizedPoints, !rightEye.isEmpty,
              let leftPupil = lm.leftPupil?.normalizedPoints.first,
              let rightPupil = lm.rightPupil?.normalizedPoints.first else {
            return false
        }

        let leftYs = leftEye.map(\.y)
        let rightYs = rightEye.map(\.y)
        guard let lMin = leftYs.min(), let lMax = leftYs.max(),
              let rMin = rightYs.min(), let rMax = rightYs.max() else {
            return false
        }

        let lHeight = max(lMax - lMin, 0.005)
        let rHeight = max(rMax - rMin, 0.005)

        // Vision Y increases upward: 0.5 = centered in eye, < 0.34 = looking down at screen
        let lPos = (leftPupil.y - lMin) / lHeight
        let rPos = (rightPupil.y - rMin) / rHeight
        return ((lPos + rPos) / 2.0) < 0.34
    }

    private func averagePoint(_ points: [CGPoint]) -> CGPoint {
        var sx: CGFloat = 0
        var sy: CGFloat = 0
        for p in points {
            sx += p.x
            sy += p.y
        }
        let c = CGFloat(max(points.count, 1))
        return CGPoint(x: sx / c, y: sy / c)
    }

    private func debounceCue(_ newCue: DirectorCue?) -> DirectorCue? {
        guard let newCue else { return nil }
        if newCue.id == lastCommittedCue?.id {
            candidateCueID = nil
            candidateCueFrames = 0
            return newCue
        }
        if newCue.id == candidateCueID {
            candidateCueFrames += 1
        } else {
            candidateCueID = newCue.id
            candidateCueFrames = 1
        }
        if candidateCueFrames >= 3 || lastCommittedCue == nil {
            lastCommittedCue = newCue
            candidateCueID = nil
            candidateCueFrames = 0
            return newCue
        }
        return lastCommittedCue
    }

    /// Compares luma inside the speaker's face region vs. outer background to detect backlighting & underexposure
    private func measureFaceVsBackgroundLuma(pixelBuffer: CVPixelBuffer, faceBox: CGRect?) -> (face: Double, background: Double) {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

        guard CVPixelBufferIsPlanar(pixelBuffer),
              let baseAddress = CVPixelBufferGetBaseAddressOfPlane(pixelBuffer, 0) else {
            return (0.5, 0.5)
        }

        let width = CVPixelBufferGetWidthOfPlane(pixelBuffer, 0)
        let height = CVPixelBufferGetHeightOfPlane(pixelBuffer, 0)
        let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(pixelBuffer, 0)
        let buffer = baseAddress.assumingMemoryBound(to: UInt8.self)

        // Default face box if no face detected: central upper region
        let vb = faceBox ?? CGRect(x: 0.30, y: 0.45, width: 0.40, height: 0.30)
        let faceMinX = max(0, Int(vb.minX * CGFloat(width)))
        let faceMaxX = min(width - 1, Int(vb.maxX * CGFloat(width)))
        let faceMinY = max(0, Int((1.0 - vb.maxY) * CGFloat(height)))
        let faceMaxY = min(height - 1, Int((1.0 - vb.minY) * CGFloat(height)))

        var faceSum: Double = 0
        var faceCount: Double = 0
        var bgSum: Double = 0
        var bgCount: Double = 0

        let step = 18
        for y in stride(from: 0, to: height, by: step) {
            let row = y * bytesPerRow
            for x in stride(from: 0, to: width, by: step) {
                let val = Double(buffer[row + x]) / 255.0
                if x >= faceMinX && x <= faceMaxX && y >= faceMinY && y <= faceMaxY {
                    faceSum += val
                    faceCount += 1
                } else {
                    bgSum += val
                    bgCount += 1
                }
            }
        }

        let faceAvg = faceCount > 0 ? faceSum / faceCount : 0.5
        let bgAvg = bgCount > 0 ? bgSum / bgCount : 0.5
        return (faceAvg, bgAvg)
    }
}
