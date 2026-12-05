import Foundation
import AVFoundation
import UIKit
import Combine

final class CameraSessionManager: NSObject, ObservableObject {
    // Publicly observable state
    @Published var isSessionRunning = false
    @Published var isRecording = false
    @Published var isAnalyzingTake = false
    @Published var processingMessage = "Polishing your take..."
    @Published var isFrontCamera = true
    @Published var isTorchOn = false
    @Published var isStudioAudioMixActive = false
    @Published var useARKit60HzMode: Bool = ARKitFaceCoachEngine.isSupported
    @Published var resolutionMode: VideoResolutionMode = .hd1080
    @Published var countdownMode: CountdownDuration = .three
    @Published var shootMode: ShootMode = .zeroStumble
    @Published var currentUGCStep: UGCStep = .hookA
    @Published var ugcRecordedHooksCount: Int = 0
    @Published var activeCountdownValue: Int? = nil
    @Published var recordingElapsedSeconds: Double = 0
    @Published var cameraPermissionGranted = false
    @Published var micPermissionGranted = false
    @Published var setupError: String? = nil
    @Published var latestReport: HookScoreReport? = nil
    @Published var latestUGCPack: UGCPackResult? = nil

    // Engines
    let session = AVCaptureSession()
    let arkitEngine = ARKitFaceCoachEngine()
    let visionEngine = VisionDirectorEngine()
    let diagnosticsEngine = StudioDiagnosticsEngine()
    let soundEngine = SoundIntelligenceEngine()
    let speechEngine = SpeechCoachEngine()
    let takeStore = TakeStore()
    private let scoringEngine = HookScoringEngine()
    private let autoCutEngine = AutoCutEngine()

    // 3-Hook Rapid-Fire UGC session buffer
    private var pendingUGCHooks: [AutoCutEngine.ClipSpec] = []

    var isUsingARKitFront: Bool {
        useARKit60HzMode && isFrontCamera && resolutionMode == .hd1080 && ARKitFaceCoachEngine.isSupported
    }

    var activeFramingState: FramingState {
        isUsingARKitFront ? arkitEngine.framing : visionEngine.framing
    }

    // Queues & Capture I/O
    private let sessionQueue = DispatchQueue(label: "com.hookdirector.camera.session")
    private let dataOutputQueue = DispatchQueue(label: "com.hookdirector.camera.data", qos: .userInteractive)

    private var videoDeviceInput: AVCaptureDeviceInput?
    private var audioDeviceInput: AVCaptureDeviceInput?
    private let movieOutput = AVCaptureMovieFileOutput()
    private let videoDataOutput = AVCaptureVideoDataOutput()
    private let audioDataOutput = AVCaptureAudioDataOutput()
    private var cancellables = Set<AnyCancellable>()

    private var currentTakeFileName: String?
    private var recordingTimer: Timer?
    private var countdownTimer: Timer?
    private var recordingStartDate: Date?
    private var isConfigured = false

    private let recordHaptic = UINotificationFeedbackGenerator()
    private let tickHaptic = UIImpactFeedbackGenerator(style: .medium)

    override init() {
        super.init()
        arkitEngine.diagnosticsEngine = diagnosticsEngine
        arkitEngine.soundEngine = soundEngine
        arkitEngine.speechEngine = speechEngine

        // Forward nested ObservableObject updates so MainCameraView HUD & Edge-Light Halo react live!
        arkitEngine.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        visionEngine.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        diagnosticsEngine.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        soundEngine.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        speechEngine.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        takeStore.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    // MARK: - Lifecycle & Permissions

    func start() {
        checkPermissionsAndConfigure()
    }

    func stop() {
        arkitEngine.stop()
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
                DispatchQueue.main.async {
                    self.isSessionRunning = false
                }
            }
        }
    }

    func applyActivePipeline() {
        if isUsingARKitFront {
            sessionQueue.async { [weak self] in
                guard let self else { return }
                if self.session.isRunning {
                    self.session.stopRunning()
                }
                DispatchQueue.main.async {
                    self.arkitEngine.start()
                    self.isSessionRunning = true
                }
            }
        } else {
            arkitEngine.stop()
            sessionQueue.async { [weak self] in
                guard let self else { return }
                if !self.isConfigured {
                    self.configureSession(includeAudio: self.micPermissionGranted)
                }
                if !self.session.isRunning {
                    self.session.startRunning()
                }
                DispatchQueue.main.async {
                    self.isSessionRunning = self.session.isRunning
                }
            }
        }
    }

    private func checkPermissionsAndConfigure() {
        let camStatus = AVCaptureDevice.authorizationStatus(for: .video)
        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)

        let group = DispatchGroup()
        var camOK = (camStatus == .authorized)
        var micOK = (micStatus == .authorized)

        if camStatus == .notDetermined {
            group.enter()
            AVCaptureDevice.requestAccess(for: .video) { granted in
                camOK = granted
                group.leave()
            }
        }

        if micStatus == .notDetermined {
            group.enter()
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                micOK = granted
                group.leave()
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            self.cameraPermissionGranted = camOK
            self.micPermissionGranted = micOK
            self.speechEngine.requestAuthorization()

            guard camOK else {
                self.setupError = "Camera access is required. Enable it in iPhone Settings → HookDirector."
                return
            }

            self.diagnosticsEngine.configureAudioSession()
            self.applyActivePipeline()
        }
    }

    private func configureSession(includeAudio: Bool) {
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        applySessionPreset()

        // 1. Video Input
        let position: AVCaptureDevice.Position = isFrontCamera ? .front : .back
        guard let videoDevice = bestVideoDevice(for: position),
              let videoInput = try? AVCaptureDeviceInput(device: videoDevice),
              session.canAddInput(videoInput) else {
            DispatchQueue.main.async {
                self.setupError = "Unable to initialize camera lens."
            }
            return
        }
        session.addInput(videoInput)
        self.videoDeviceInput = videoInput

        // 2. Audio Input (iPhone 16/17/18 4-Mic Spatial Studio Audio Mix + Wind/Echo Isolation)
        if includeAudio,
           let audioDevice = AVCaptureDevice.default(for: .audio),
           let audioInput = try? AVCaptureDeviceInput(device: audioDevice),
           session.canAddInput(audioInput) {
            var spatialActive = false
            if #available(iOS 18.0, *) {
                if audioInput.isMultichannelAudioModeSupported(.firstOrderAmbisonics) {
                    audioInput.multichannelAudioMode = .firstOrderAmbisonics
                    spatialActive = true
                }
                if audioInput.isWindNoiseRemovalSupported {
                    audioInput.isWindNoiseRemovalEnabled = true
                }
            }
            session.addInput(audioInput)
            self.audioDeviceInput = audioInput
            DispatchQueue.main.async {
                self.isStudioAudioMixActive = spatialActive
            }
        }

        // 3. Video Data Output (for Vision AI Director)
        videoDataOutput.alwaysDiscardsLateVideoFrames = true
        videoDataOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ]
        videoDataOutput.setSampleBufferDelegate(self, queue: dataOutputQueue)
        if session.canAddOutput(videoDataOutput) {
            session.addOutput(videoDataOutput)
            configurePortraitConnection(videoDataOutput.connection(with: .video), mirrorIfFront: false)
        }

        // 4. Audio Data Output (for Live VU Meter, Dead-Mic Watchdog & On-Device Speech)
        audioDataOutput.setSampleBufferDelegate(self, queue: dataOutputQueue)
        if session.canAddOutput(audioDataOutput) {
            session.addOutput(audioDataOutput)
        }

        // 5. Movie File Output (Cinema-grade HEVC for straight-to-Instagram/TikTok quality)
        if session.canAddOutput(movieOutput) {
            session.addOutput(movieOutput)
            if let connection = movieOutput.connection(with: .video) {
                configurePortraitConnection(connection, mirrorIfFront: true)
                if connection.isVideoStabilizationSupported {
                    connection.preferredVideoStabilizationMode = .cinematicExtended
                }
                if movieOutput.availableVideoCodecTypes.contains(.hevc) {
                    movieOutput.setOutputSettings([AVVideoCodecKey: AVVideoCodecType.hevc], for: connection)
                }
            }
        }

        isConfigured = true
    }

    private func applySessionPreset() {
        let desired: AVCaptureSession.Preset = (resolutionMode == .uhd4K) ? .hd4K3840x2160 : .hd1920x1080
        if session.canSetSessionPreset(desired) {
            session.sessionPreset = desired
        } else if session.canSetSessionPreset(.hd1920x1080) {
            session.sessionPreset = .hd1920x1080
        }
    }

    private func bestVideoDevice(for position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .builtInTrueDepthCamera],
            mediaType: .video,
            position: position
        )
        return discovery.devices.first ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: position, position: position)
    }

    private func configurePortraitConnection(_ connection: AVCaptureConnection?, mirrorIfFront: Bool) {
        guard let connection else { return }
        if #available(iOS 17.0, *) {
            if connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
        } else if connection.isVideoOrientationSupported {
            connection.videoOrientation = .portrait
        }
        if mirrorIfFront && connection.isVideoMirroringSupported {
            connection.isVideoMirrored = isFrontCamera
        }
    }

    // MARK: - Camera Controls

    func switchCamera() {
        guard !isRecording else { return }
        let nextFront = !isFrontCamera
        isFrontCamera = nextFront
        isTorchOn = false

        if isUsingARKitFront {
            applyActivePipeline()
            return
        }

        arkitEngine.stop()
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.isConfigured {
                self.configureSession(includeAudio: self.micPermissionGranted)
            }
            let nextPos: AVCaptureDevice.Position = nextFront ? .front : .back
            guard let newDevice = self.bestVideoDevice(for: nextPos),
                  let newInput = try? AVCaptureDeviceInput(device: newDevice) else { return }

            self.session.beginConfiguration()
            if let current = self.videoDeviceInput {
                self.session.removeInput(current)
            }
            if self.session.canAddInput(newInput) {
                self.session.addInput(newInput)
                self.videoDeviceInput = newInput
            } else if let current = self.videoDeviceInput {
                self.session.addInput(current)
            }

            self.configurePortraitConnection(self.videoDataOutput.connection(with: .video), mirrorIfFront: false)
            if let movieConn = self.movieOutput.connection(with: .video) {
                if #available(iOS 17.0, *) {
                    if movieConn.isVideoRotationAngleSupported(90) { movieConn.videoRotationAngle = 90 }
                }
                if movieConn.isVideoMirroringSupported {
                    movieConn.isVideoMirrored = nextFront
                }
            }
            self.session.commitConfiguration()
            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    func toggleResolution() {
        guard !isRecording else { return }
        let next: VideoResolutionMode = (resolutionMode == .hd1080) ? .uhd4K : .hd1080
        resolutionMode = next

        if isUsingARKitFront {
            applyActivePipeline()
            return
        }

        arkitEngine.stop()
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.isConfigured {
                self.configureSession(includeAudio: self.micPermissionGranted)
            }
            self.session.beginConfiguration()
            let pos: AVCaptureDevice.Position = self.isFrontCamera ? .front : .back
            if let device = self.bestVideoDevice(for: pos),
               let newInput = try? AVCaptureDeviceInput(device: device) {
                if let current = self.videoDeviceInput {
                    self.session.removeInput(current)
                }
                if self.session.canAddInput(newInput) {
                    self.session.addInput(newInput)
                    self.videoDeviceInput = newInput
                }
                self.applySessionPreset()
                self.configurePortraitConnection(self.videoDataOutput.connection(with: .video), mirrorIfFront: false)
                self.configurePortraitConnection(self.movieOutput.connection(with: .video), mirrorIfFront: true)
            } else {
                self.applySessionPreset()
            }
            self.session.commitConfiguration()
            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    func setARKit60HzMode(_ enabled: Bool) {
        guard !isRecording else { return }
        useARKit60HzMode = enabled
        applyActivePipeline()
    }

    func cycleCountdown() {
        let all = CountdownDuration.allCases
        if let idx = all.firstIndex(of: countdownMode) {
            countdownMode = all[(idx + 1) % all.count]
        }
    }

    func toggleTorch() {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.videoDeviceInput?.device, device.hasTorch else { return }
            do {
                try device.lockForConfiguration()
                let nextState = !self.isTorchOn
                device.torchMode = nextState ? .on : .off
                device.unlockForConfiguration()
                DispatchQueue.main.async {
                    self.isTorchOn = nextState
                }
            } catch {}
        }
    }

    func focusAndExpose(at devicePoint: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let device = self?.videoDeviceInput?.device else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported && device.isFocusModeSupported(.autoFocus) {
                    device.focusPointOfInterest = devicePoint
                    device.focusMode = .autoFocus
                }
                if device.isExposurePointOfInterestSupported && device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposurePointOfInterest = devicePoint
                    device.exposureMode = .continuousAutoExposure
                }
                device.isSubjectAreaChangeMonitoringEnabled = true
                device.unlockForConfiguration()
            } catch {}
        }
    }

    // MARK: - Recording & Countdown

    func toggleRecording() {
        if activeCountdownValue != nil {
            cancelCountdown()
            return
        }
        if isRecording {
            stopRecording()
            return
        }

        if countdownMode == .off {
            beginRecordingNow()
        } else {
            startCountdown(seconds: countdownMode.rawValue)
        }
    }

    private func startCountdown(seconds: Int) {
        activeCountdownValue = seconds
        tickHaptic.impactOccurred()
        countdownTimer?.invalidate()
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            guard let current = self.activeCountdownValue else { timer.invalidate(); return }
            if current <= 1 {
                timer.invalidate()
                self.activeCountdownValue = nil
                self.beginRecordingNow()
            } else {
                self.activeCountdownValue = current - 1
                self.tickHaptic.impactOccurred()
            }
        }
    }

    private func cancelCountdown() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        activeCountdownValue = nil
    }

    private func beginRecordingNow() {
        let (url, fileName) = takeStore.makeNewVideoURL()
        currentTakeFileName = fileName

        diagnosticsEngine.beginRecordingTelemetry()
        speechEngine.startListeningForTake()
        recordHaptic.notificationOccurred(.success)

        if isUsingARKitFront {
            arkitEngine.startRecording(to: url)
        } else {
            visionEngine.beginRecordingTelemetry()
            sessionQueue.async { [weak self] in
                guard let self else { return }
                if let movieConn = self.movieOutput.connection(with: .video) {
                    self.configurePortraitConnection(movieConn, mirrorIfFront: true)
                }
                self.movieOutput.startRecording(to: url, recordingDelegate: self)
            }
        }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isRecording = true
            self.recordingElapsedSeconds = 0
            self.recordingStartDate = Date()
            self.recordingTimer?.invalidate()
            self.recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
                guard let self, let start = self.recordingStartDate else { return }
                self.recordingElapsedSeconds = Date().timeIntervalSince(start)
            }
        }
    }

    func resetUGCSession() {
        pendingUGCHooks.removeAll()
        currentUGCStep = .hookA
        ugcRecordedHooksCount = 0
    }

    func setShootMode(_ mode: ShootMode) {
        guard !isRecording else { return }
        shootMode = mode
        if mode == .threeHookUGC {
            resetUGCSession()
        }
    }

    private func stopRecording() {
        recordingTimer?.invalidate()
        recordingTimer = nil
        recordHaptic.notificationOccurred(.warning)

        let mode = shootMode
        DispatchQueue.main.async { [weak self] in
            self?.isRecording = false
            self?.isAnalyzingTake = true
            switch mode {
            case .zeroStumble:
                self?.processingMessage = "Cutting stumbles & dead air..."
            case .threeHookUGC:
                self?.processingMessage = (self?.currentUGCStep == .body)
                    ? "Stitching 3 ready-to-post UGC variations..."
                    : "Saving hook..."
            case .single:
                self?.processingMessage = "Scoring your performance..."
            }
        }

        if isUsingARKitFront {
            let duration = recordingStartDate.map { Date().timeIntervalSince($0) } ?? recordingElapsedSeconds
            let audioStats = diagnosticsEngine.finishRecordingTelemetry()
            let speechStats = speechEngine.stopListeningAndCollect()
            let fileName = currentTakeFileName

            arkitEngine.stopRecording { [weak self] savedURL, arStats in
                guard let self else { return }
                let telemetry = TakeTelemetry(
                    durationSeconds: max(duration, 0.5),
                    totalFramesAnalyzed: arStats.total,
                    lockedInFrames: arStats.locked,
                    eyeContactFrames: arStats.eyeContact,
                    gestureActiveFrames: 0,
                    avgMicroexpressionEnergy: arStats.avgMicro,
                    avgLipArticulation: arStats.avgArticulation,
                    avgWarmthScore: arStats.avgWarmth,
                    avgStability: 0.9,
                    avgFaceQuality: 0.85,
                    clippingEvents: audioStats.clippingEvents,
                    avgRMSDB: audioStats.avgRMS,
                    rmsStdDev: audioStats.variance,
                    avgNoiseFloorDB: audioStats.noiseFloor,
                    micSource: audioStats.micSource,
                    firstWordDelaySeconds: speechStats.firstWordDelay,
                    lastWordEndSeconds: speechStats.lastWordEnd,
                    avgEnunciationConfidence: speechStats.enunciationConfidence,
                    fullTranscript: speechStats.fullTranscript,
                    hookTranscript: speechStats.hookTranscript,
                    spokenWords: speechStats.spokenWords,
                    wordsPerMinute: speechStats.wpm,
                    fillerWordCount: speechStats.fillers.count,
                    detectedFillers: speechStats.fillers,
                    videoURL: savedURL,
                    shootMode: self.shootMode
                )
                self.finalizeTake(savedURL: savedURL, fileName: fileName, telemetry: telemetry)
            }
        } else {
            sessionQueue.async { [weak self] in
                guard let self else { return }
                if self.movieOutput.isRecording {
                    self.movieOutput.stopRecording()
                }
            }
        }
    }

    private func finalizeTake(savedURL: URL?, fileName: String?, telemetry: TakeTelemetry) {
        Task { [weak self] in
            guard let self else { return }

            // 1. 3-Hook Rapid-Fire UGC Workflow
            if telemetry.shootMode == .threeHookUGC, let url = savedURL {
                let clip = AutoCutEngine.ClipSpec(
                    label: self.currentUGCStep.title,
                    url: url,
                    transcript: telemetry.hookTranscript.isEmpty ? telemetry.fullTranscript : telemetry.hookTranscript,
                    firstWordDelay: telemetry.firstWordDelaySeconds,
                    lastWordEnd: telemetry.lastWordEndSeconds,
                    avgRMSDB: telemetry.avgRMSDB
                )

                switch self.currentUGCStep {
                case .hookA:
                    self.pendingUGCHooks = [clip]
                    await MainActor.run {
                        self.ugcRecordedHooksCount = 1
                        self.currentUGCStep = .hookB
                        self.isAnalyzingTake = false
                    }
                    return
                case .hookB:
                    self.pendingUGCHooks.append(clip)
                    await MainActor.run {
                        self.ugcRecordedHooksCount = 2
                        self.currentUGCStep = .hookC
                        self.isAnalyzingTake = false
                    }
                    return
                case .hookC:
                    self.pendingUGCHooks.append(clip)
                    await MainActor.run {
                        self.ugcRecordedHooksCount = 3
                        self.currentUGCStep = .body
                        self.isAnalyzingTake = false
                    }
                    return
                case .body:
                    let hooksToStitch = self.pendingUGCHooks
                    do {
                        let pack = try await self.autoCutEngine.buildThreeHookUGCPack(hooks: hooksToStitch, body: clip)
                        await MainActor.run {
                            self.resetUGCSession()
                            self.isAnalyzingTake = false
                            self.latestUGCPack = pack
                        }
                    } catch {
                        await MainActor.run {
                            self.resetUGCSession()
                            self.isAnalyzingTake = false
                        }
                    }
                    return
                }
            }

            // 2. Zero-Stumble Auto-Cut Workflow ("Keep Rolling, Say 'Again'")
            var finalFileName = savedURL != nil ? fileName : nil
            var finalTelemetry = telemetry
            var stumblesRemoved = 0

            if telemetry.shootMode == .zeroStumble, let rawURL = savedURL {
                let (cleanURL, cleanFileName) = self.takeStore.makeNewVideoURL()
                let mp4URL = cleanURL.deletingPathExtension().appendingPathExtension("mp4")
                let mp4FileName = (cleanFileName as NSString).deletingPathExtension + ".mp4"
                if let result = try? await self.autoCutEngine.buildZeroStumbleCut(
                    sourceURL: rawURL,
                    spokenWords: telemetry.spokenWords,
                    avgRMSDB: telemetry.avgRMSDB,
                    destinationURL: mp4URL
                ) {
                    try? FileManager.default.removeItem(at: rawURL)
                    finalFileName = mp4FileName
                    stumblesRemoved = result.stumblesRemoved
                    finalTelemetry.durationSeconds = result.finalDurationSeconds
                    finalTelemetry.videoURL = result.outputURL
                }
            }

            // 3. Score & Save Take
            let report = await self.scoringEngine.evaluate(
                telemetry: finalTelemetry,
                savedVideoFileName: finalFileName,
                stumblesRemovedCount: stumblesRemoved,
                provenWinners: self.takeStore.provenWinnerHooks
            )
            self.takeStore.save(report)
            await MainActor.run {
                self.isAnalyzingTake = false
                self.latestReport = report
            }
        }
    }
}

// MARK: - Sample Buffer Delegates

extension CameraSessionManager: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === videoDataOutput {
            if let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
                visionEngine.processVideoPixelBuffer(pixelBuffer, isFrontCamera: isFrontCamera)
            }
        } else if output === audioDataOutput {
            diagnosticsEngine.processAudioSampleBuffer(sampleBuffer)
            soundEngine.processAudioSampleBuffer(sampleBuffer)
            if isRecording || speechEngine.isListening {
                speechEngine.appendAudioSampleBuffer(sampleBuffer)
            }
        }
    }
}

// MARK: - Movie File Recording Delegate

extension CameraSessionManager: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        let duration = recordingStartDate.map { Date().timeIntervalSince($0) } ?? recordingElapsedSeconds
        let visionStats = visionEngine.finishRecordingTelemetry()
        let audioStats = diagnosticsEngine.finishRecordingTelemetry()
        let speechStats = speechEngine.stopListeningAndCollect()
        let savedFileName = (error == nil) ? currentTakeFileName : nil

        let telemetry = TakeTelemetry(
            durationSeconds: max(duration, 0.5),
            totalFramesAnalyzed: visionStats.total,
            lockedInFrames: visionStats.locked,
            eyeContactFrames: visionStats.eyeContact,
            gestureActiveFrames: visionStats.gestures,
            avgMicroexpressionEnergy: visionStats.avgMicroexpression,
            avgLipArticulation: visionStats.avgArticulation,
            avgWarmthScore: visionStats.avgWarmth,
            avgStability: visionStats.avgStability,
            avgFaceQuality: visionStats.avgQuality,
            clippingEvents: audioStats.clippingEvents,
            avgRMSDB: audioStats.avgRMS,
            rmsStdDev: audioStats.variance,
            avgNoiseFloorDB: audioStats.noiseFloor,
            micSource: audioStats.micSource,
            firstWordDelaySeconds: speechStats.firstWordDelay,
            lastWordEndSeconds: speechStats.lastWordEnd,
            avgEnunciationConfidence: speechStats.enunciationConfidence,
            fullTranscript: speechStats.fullTranscript,
            hookTranscript: speechStats.hookTranscript,
            spokenWords: speechStats.spokenWords,
            wordsPerMinute: speechStats.wpm,
            fillerWordCount: speechStats.fillers.count,
            detectedFillers: speechStats.fillers,
            videoURL: error == nil ? outputFileURL : nil,
            shootMode: shootMode
        )

        finalizeTake(savedURL: error == nil ? outputFileURL : nil, fileName: savedFileName, telemetry: telemetry)
    }
}
