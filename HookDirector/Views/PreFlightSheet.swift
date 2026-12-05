import SwiftUI

struct PreFlightSheet: View {
    @ObservedObject var camera: CameraSessionManager
    @ObservedObject var diagnosticsEngine: StudioDiagnosticsEngine
    @ObservedObject var visionEngine: VisionDirectorEngine
    @Binding var showSafeZones: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                // Cinema Capture Settings (kept off the main viewfinder for Steve Jobs simplicity)
                Section {
                    HStack {
                        Label("Video Quality (HEVC)", systemImage: "4k.tv")
                        Spacer()
                        Button(camera.resolutionMode.rawValue) {
                            camera.toggleResolution()
                        }
                        .font(.subheadline.bold())
                        .buttonStyle(.bordered)
                    }

                    HStack {
                        Label("Countdown Timer", systemImage: "timer")
                        Spacer()
                        Button(camera.countdownMode.label) {
                            camera.cycleCountdown()
                        }
                        .font(.subheadline.bold())
                        .buttonStyle(.bordered)
                    }

                    Toggle(isOn: Binding(
                        get: { camera.useARKit60HzMode },
                        set: { camera.setARKit60HzMode($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("60Hz ARKit 52-BlendShape Coach")
                                .font(.subheadline.weight(.semibold))
                            Text("TrueDepth 3D eye-gaze, brow tension, & jaw enunciation.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(Color(red: 0.19, green: 0.82, blue: 0.35))

                    Toggle(isOn: $showSafeZones) {
                        Label("Instagram / TikTok Safe Zones", systemImage: "rectangle.dashed")
                    }
                    .tint(Color(red: 0.19, green: 0.82, blue: 0.35))
                } header: {
                    Text("Cinema Capture Settings")
                }

                // Live Audio & Mic Watchdog Section
                Section {
                    HStack {
                        Image(systemName: diagnosticsEngine.audioMetrics.micSource.icon)
                            .font(.title3)
                            .foregroundStyle(micColor)
                            .frame(width: 30)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(diagnosticsEngine.audioMetrics.micPortName)
                                .font(.headline)
                            Text("\(diagnosticsEngine.audioMetrics.micSource.rawValue) • \(Int(diagnosticsEngine.audioMetrics.rmsDB)) dBFS")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Button("Refresh") {
                            diagnosticsEngine.refreshAudioRoute()
                        }
                        .font(.caption.bold())
                        .buttonStyle(.bordered)
                    }

                    Toggle(isOn: $diagnosticsEngine.requireExternalMic) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Require External Mic")
                                .font(.subheadline.weight(.semibold))
                            Text("Warn immediately if USB-C, Lightning, or wireless mic disconnects.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(Color(red: 0.19, green: 0.82, blue: 0.35))
                } header: {
                    Text("Microphone Watchdog")
                }

                // Live Studio Checklist
                Section {
                    ForEach(diagnosticsEngine.diagnostics) { item in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: item.icon)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(colorForSeverity(item.severity))
                                .frame(width: 26, height: 26)
                                .background(colorForSeverity(item.severity).opacity(0.15), in: RoundedRectangle(cornerRadius: 7))

                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title)
                                    .font(.subheadline.weight(.semibold))
                                Text(item.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                } header: {
                    Text("Pre-Flight Studio Checks")
                }

                // On-Device AI & Vision Telemetry
                Section {
                    HStack {
                        Label("On-Device Apple Intelligence", systemImage: "apple.intelligence")
                        Spacer()
                        Text(AppleIntelligenceCoach.isAppleIntelligenceAvailable ? "Active (iOS 26+)" : "On-Device Fallback")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(AppleIntelligenceCoach.isAppleIntelligenceAvailable ? .green : .secondary)
                    }

                    HStack {
                        Label("TrueDepth 3D Sensor", systemImage: "faceid")
                        Spacer()
                        if camera.isUsingARKitFront {
                            Text(camera.arkitEngine.activeBlendShapeSummary)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.green)
                        } else if let cm = visionEngine.framing.trueDepthDistanceCM {
                            Text("Active • \(cm) cm")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.green)
                        } else {
                            Text(camera.isFrontCamera ? "4K Mode (Switch to 1080p)" : "Rear Camera")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack {
                        Label("Studio Audio Mix (4-Mic)", systemImage: "waveform.badge.mic")
                        Spacer()
                        Text(camera.isStudioAudioMixActive ? "Spatial + Wind Isolation" : "Cardioid Voice Focus")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                    }

                    HStack {
                        Label("Face Exposure vs Background", systemImage: "sun.max.fill")
                        Spacer()
                        Text(visionEngine.framing.isBacklit ? "Backlit Warning" : "\(Int(visionEngine.framing.faceBrightness * 100))% Face")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(visionEngine.framing.isBacklit ? .orange : .green)
                    }

                    HStack {
                        Label("Lens Focus / Clarity", systemImage: "camera.aperture")
                        Spacer()
                        Text("\(Int(visionEngine.framing.faceCaptureQuality * 100))%")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("AI & Optical Engine")
                }
            }
            .navigationTitle("Studio Pre-Flight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .bold()
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var micColor: Color {
        if diagnosticsEngine.audioMetrics.micSource == .unavailable || diagnosticsEngine.audioMetrics.isDeadSignal {
            return .red
        }
        if diagnosticsEngine.requireExternalMic && !diagnosticsEngine.audioMetrics.micSource.isExternal {
            return .orange
        }
        return .green
    }

    private func colorForSeverity(_ severity: CoachingSeverity) -> Color {
        switch severity {
        case .good: return Color(red: 0.19, green: 0.82, blue: 0.35)
        case .tip: return Color(red: 1.0, green: 0.84, blue: 0.04)
        case .warning: return Color(red: 1.0, green: 0.62, blue: 0.04)
        case .critical: return Color(red: 1.0, green: 0.27, blue: 0.23)
        }
    }
}
