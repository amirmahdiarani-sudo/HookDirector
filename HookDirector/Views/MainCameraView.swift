import SwiftUI

struct MainCameraView: View {
    @StateObject private var camera = CameraSessionManager()
    @State private var showPreFlight = false
    @State private var showHookGuide = false
    @State private var showTakesLibrary = false
    @State private var showSafeZones = false
    @State private var teleprompterScript = ""
    @State private var selectedReviewReport: HookScoreReport? = nil
    @State private var presentedUGCPack: UGCPackResult? = nil

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // 1. Live Cinema Camera Feed (60Hz ARKit TrueDepth front OR AVCaptureSession)
            if camera.isUsingARKitFront {
                ARCameraPreviewView(session: camera.arkitEngine.session)
                    .ignoresSafeArea()
            } else {
                CameraPreviewView(session: camera.session) { devicePoint in
                    camera.focusAndExpose(at: devicePoint)
                }
                .ignoresSafeArea()
            }

            // 2. Flow-State Peripheral Edge-Light Halo & Pre-Flight Director HUD
            DirectorHUDOverlay(
                framing: camera.activeFramingState,
                activeCue: mergedPriorityCue,
                hasCriticalHardwareIssue: hasCriticalHardwareIssue,
                isRecording: camera.isRecording,
                shootMode: camera.shootMode,
                retakeMarkerCount: camera.speechEngine.retakeMarkerCount,
                showSafeZones: showSafeZones
            )

            // 3. Radical-Simplicity Studio Chrome
            VStack(spacing: 10) {
                topMinimalBar
                    .padding(.top, 26)

                if !teleprompterScript.isEmpty {
                    TeleprompterBar(
                        scriptText: $teleprompterScript,
                        isRecording: camera.isRecording,
                        onClear: { teleprompterScript = "" }
                    )
                    .padding(.horizontal, 16)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }

                Spacer()

                // 3-Hook Rapid-Fire Step Banner (when in UGC mode)
                if camera.shootMode == .threeHookUGC && !camera.isRecording {
                    ugcStepBanner
                        .padding(.horizontal, 20)
                }

                // Clean Mode Selector (hides during recording for zero clutter)
                if !camera.isRecording {
                    shootModeSelector
                        .padding(.bottom, 6)
                }

                bottomMinimalDock
            }
            .padding(.bottom, 18)

            // 4. Countdown Overlay (3... 2... 1...)
            if let count = camera.activeCountdownValue {
                ZStack {
                    Color.black.opacity(0.32).ignoresSafeArea()
                    VStack(spacing: 10) {
                        Text("\(count)")
                            .font(.system(size: 118, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.55), radius: 16)
                        Text(camera.shootMode == .threeHookUGC
                             ? camera.currentUGCStep.title.uppercased()
                             : "EYES ON THE LENS")
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                            .tracking(1.6)
                            .foregroundStyle(Color(red: 1.0, green: 0.84, blue: 0.04))
                    }
                }
                .transition(.opacity)
            }

            // 5. Post-Take Processing Overlay
            if camera.isAnalyzingTake {
                ZStack {
                    Color.black.opacity(0.68).ignoresSafeArea()
                    VStack(spacing: 14) {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(1.3)
                        Text(camera.processingMessage)
                            .font(.headline)
                            .foregroundStyle(.white)
                    }
                    .padding(24)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
            }

            // 6. Camera Permission Banner
            if let error = camera.setupError {
                VStack(spacing: 14) {
                    Image(systemName: "camera.fill.badge.ellipsis")
                        .font(.system(size: 42))
                        .foregroundStyle(.yellow)
                    Text("Camera Setup Needed")
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                    Text(error)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.8))
                        .multilineTextAlignment(.center)
                }
                .padding(24)
                .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 20))
                .padding(24)
            }
        }
        .onAppear { camera.start() }
        .onDisappear { camera.stop() }
        .onChange(of: camera.latestReport) { _, report in
            if let report { selectedReviewReport = report }
        }
        .onChange(of: camera.latestUGCPack) { _, pack in
            if let pack { presentedUGCPack = pack }
        }
        .sheet(isPresented: $showPreFlight) {
            PreFlightSheet(
                camera: camera,
                diagnosticsEngine: camera.diagnosticsEngine,
                visionEngine: camera.visionEngine,
                showSafeZones: $showSafeZones
            )
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showHookGuide) {
            HookGuideSheet(
                speechEngine: camera.speechEngine,
                takeStore: camera.takeStore,
                activeScript: $teleprompterScript
            )
            .presentationDetents([.large])
        }
        .sheet(isPresented: $showTakesLibrary) {
            TakesLibrarySheet(takeStore: camera.takeStore) { chosen in
                selectedReviewReport = chosen
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(item: $selectedReviewReport) { report in
            TakeReviewSheet(
                report: report,
                takeStore: camera.takeStore,
                onReshootWithHook: { rewrittenHook in
                    teleprompterScript = rewrittenHook
                }
            )
        }
        .sheet(item: $presentedUGCPack) { pack in
            UGCPackReviewSheet(pack: pack)
        }
        .statusBarHidden(false)
        .preferredColorScheme(.dark)
    }

    // MARK: - Priority Cue & Readiness

    private var hasCriticalHardwareIssue: Bool {
        if let urgent = camera.diagnosticsEngine.urgentHardwareCue, urgent.severity == .critical {
            return true
        }
        return false
    }

    private var mergedPriorityCue: DirectorCue? {
        if let urgent = camera.diagnosticsEngine.urgentHardwareCue { return urgent }
        if let soundHazard = camera.soundEngine.detectedHazard { return soundHazard }
        return camera.activeFramingState.activeCue
    }

    private var worstPreFlightSeverity: CoachingSeverity {
        camera.diagnosticsEngine.diagnostics.map(\.severity).max() ?? .good
    }

    private var shutterRingColor: Color {
        if hasCriticalHardwareIssue { return Color(red: 1.0, green: 0.23, blue: 0.19) }
        if camera.activeFramingState.isLockedIn { return Color(red: 0.19, green: 0.82, blue: 0.35) }
        return Color.white.opacity(0.9)
    }

    // MARK: - Minimal Top Bar

    private var topMinimalBar: some View {
        HStack {
            Button {
                showPreFlight = true
            } label: {
                HStack(spacing: 6) {
                    Circle().fill(preFlightColor).frame(width: 8, height: 8)
                    Image(systemName: camera.diagnosticsEngine.audioMetrics.micSource.icon)
                        .font(.system(size: 12, weight: .bold))
                    Text(preFlightLabel)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.black.opacity(0.5), in: Capsule())
                .overlay(Capsule().stroke(preFlightColor.opacity(0.5), lineWidth: 1))
            }
            .disabled(camera.isRecording)

            Spacer()

            if camera.isRecording {
                HStack(spacing: 6) {
                    Circle().fill(Color.red).frame(width: 8, height: 8)
                    Text(formattedTime(camera.recordingElapsedSeconds))
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.red.opacity(0.28), in: Capsule())
            } else {
                Button {
                    camera.switchCamera()
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath.camera")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(.black.opacity(0.5), in: Circle())
                        .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 1))
                }
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: - 3-Hook UGC Progress Banner

    private var ugcStepBanner: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(camera.currentUGCStep.title.uppercased())
                    .font(.system(size: 11, weight: .black, design: .rounded))
                    .foregroundStyle(Color(red: 1.0, green: 0.84, blue: 0.04))
                Text(camera.currentUGCStep.hint)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.9))
            }
            Spacer()
            if camera.ugcRecordedHooksCount > 0 {
                Button("Reset") {
                    camera.resetUGCSession()
                }
                .font(.caption.bold())
                .foregroundStyle(.white.opacity(0.8))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.white.opacity(0.14), in: Capsule())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color(red: 1.0, green: 0.84, blue: 0.04).opacity(0.45), lineWidth: 1)
        )
    }

    // MARK: - 3-Mode Selector (Single | Zero-Stumble | 3-Hook UGC)

    private var shootModeSelector: some View {
        VStack(spacing: 5) {
            HStack(spacing: 4) {
                ForEach(ShootMode.allCases) { mode in
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            camera.setShootMode(mode)
                        }
                    } label: {
                        Text(mode.rawValue)
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                            .foregroundStyle(camera.shootMode == mode ? .black : .white.opacity(0.85))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                camera.shootMode == mode ? Color(red: 1.0, green: 0.84, blue: 0.04) : Color.clear,
                                in: Capsule()
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(.black.opacity(0.55), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.15), lineWidth: 1))

            Text(camera.shootMode.subtitle)
                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.75))
        }
    }

    // MARK: - Minimal Bottom Dock

    private var bottomMinimalDock: some View {
        HStack(alignment: .center) {
            Button {
                showTakesLibrary = true
            } label: {
                VStack(spacing: 5) {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "rectangle.stack.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .frame(width: 50, height: 50)
                            .background(.black.opacity(0.5), in: Circle())
                            .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 1))

                        if !camera.takeStore.takes.isEmpty {
                            Text("\(camera.takeStore.takes.count)")
                                .font(.system(size: 10, weight: .heavy))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color(red: 1.0, green: 0.84, blue: 0.04), in: Capsule())
                                .offset(x: 4, y: -2)
                        }
                    }
                    Text("Takes")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(.white)
            }
            .disabled(camera.isRecording)
            .opacity(camera.isRecording ? 0.25 : 1)

            Spacer()

            Button {
                camera.toggleRecording()
            } label: {
                ZStack {
                    Circle()
                        .stroke(shutterRingColor, lineWidth: 4.5)
                        .frame(width: 82, height: 82)
                        .shadow(color: shutterRingColor.opacity(0.5), radius: 8)
                        .animation(.easeInOut(duration: 0.25), value: shutterRingColor)

                    RoundedRectangle(cornerRadius: camera.isRecording ? 10 : 34, style: .continuous)
                        .fill(Color(red: 1.0, green: 0.23, blue: 0.19))
                        .frame(
                            width: camera.isRecording ? 32 : 66,
                            height: camera.isRecording ? 32 : 66
                        )
                        .animation(.spring(response: 0.28, dampingFraction: 0.72), value: camera.isRecording)
                }
            }
            .accessibilityLabel(camera.isRecording ? "Stop Recording" : "Start Recording")

            Spacer()

            Button {
                showHookGuide = true
            } label: {
                VStack(spacing: 5) {
                    Image(systemName: "mic.badge.waveform")
                        .font(.system(size: 20, weight: .semibold))
                        .frame(width: 50, height: 50)
                        .background(
                            teleprompterScript.isEmpty
                                ? Color.black.opacity(0.5)
                                : Color(red: 0.04, green: 0.52, blue: 1.0).opacity(0.8),
                            in: Circle()
                        )
                        .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 1))
                    Text("Hooks")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(.white)
            }
            .disabled(camera.isRecording)
            .opacity(camera.isRecording ? 0.25 : 1)
        }
        .padding(.horizontal, 28)
    }

    // MARK: - Helpers

    private var preFlightColor: Color {
        switch worstPreFlightSeverity {
        case .good: return Color(red: 0.19, green: 0.82, blue: 0.35)
        case .tip: return Color(red: 1.0, green: 0.84, blue: 0.04)
        case .warning: return Color(red: 1.0, green: 0.62, blue: 0.04)
        case .critical: return Color(red: 1.0, green: 0.27, blue: 0.23)
        }
    }

    private var preFlightLabel: String {
        switch worstPreFlightSeverity {
        case .good: return "Ready"
        case .tip, .warning: return "Check"
        case .critical: return "Fix Mic"
        }
    }

    private func formattedTime(_ seconds: Double) -> String {
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        let tenths = Int((seconds - floor(seconds)) * 10)
        return String(format: "%02d:%02d.%d", mins, secs, tenths)
    }
}
