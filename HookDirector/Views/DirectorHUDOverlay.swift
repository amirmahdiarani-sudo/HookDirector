import SwiftUI

/// Flow-State Director HUD:
/// - BEFORE RECORD: Full peripheral Ambient Edge-Light Halo (Green / Directional Amber / Red) + single calm cue.
/// - DURING RECORD: Kills all mid-take nagging (no WPM, no brow alerts) so the speaker stays in pure human flow state.
///   Only a subtle top Lens Gaze Dot remains (plus pulsing red ONLY if a critical hardware failure like mic disconnect happens).
struct DirectorHUDOverlay: View {
    let framing: FramingState
    let activeCue: DirectorCue?
    let hasCriticalHardwareIssue: Bool
    let isRecording: Bool
    let shootMode: ShootMode
    let retakeMarkerCount: Int
    let showSafeZones: Bool

    private var effectiveEdgeCue: EdgeLightCue {
        if hasCriticalHardwareIssue { return .criticalRed }
        return framing.edgeLightDirection
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // 1. Peripheral Ambient Edge-Light Halo
                // Active before record; disappears silently during record UNLESS a critical mic/hardware fault occurs.
                if !isRecording || hasCriticalHardwareIssue {
                    AmbientEdgeLightHalo(cue: effectiveEdgeCue)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }

                // 2. Optional Instagram / TikTok Safe-Zone Mask (pre-flight only)
                if showSafeZones && !isRecording {
                    ReelsSafeZoneMask(size: geo.size)
                        .allowsHitTesting(false)
                }

                // 3. Minimal Top Lens Gaze Dot (keeps eye contact effortless without distracting)
                VStack {
                    LensGazeDot(
                        isLookingAtLens: framing.isLookingAtLens,
                        faceDetected: framing.faceDetected,
                        isRecording: isRecording
                    )
                    .padding(.top, 8)
                    Spacer()
                }
                .allowsHitTesting(false)

                // 4. Pre-Flight Whisper Cue (vanishes on Record so you never lose flow)
                VStack(spacing: 10) {
                    Spacer().frame(height: 64)

                    if !isRecording, let cue = activeCue {
                        DirectorWhisperPill(cue: cue)
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: cue.id)
                    } else if isRecording && hasCriticalHardwareIssue, let cue = activeCue {
                        DirectorWhisperPill(cue: cue)
                    } else if isRecording && shootMode == .zeroStumble && retakeMarkerCount > 0 {
                        // Subtle silent confirmation that "again" was caught
                        Text("\(retakeMarkerCount) stumble\(retakeMarkerCount == 1 ? "" : "s") marked for auto-cut")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(.black.opacity(0.45), in: Capsule())
                            .transition(.opacity)
                    }

                    Spacer()
                }
                .padding(.horizontal, 20)
                .allowsHitTesting(false)
            }
        }
    }
}

// MARK: - Ambient Peripheral Edge-Light Halo

private struct AmbientEdgeLightHalo: View {
    let cue: EdgeLightCue
    @State private var pulse = false

    var body: some View {
        ZStack {
            switch cue {
            case .lockedGreen:
                RoundedRectangle(cornerRadius: 46, style: .continuous)
                    .stroke(Color(red: 0.19, green: 0.82, blue: 0.35).opacity(0.75), lineWidth: 8)
                    .blur(radius: 10)
                    .padding(2)

            case .criticalRed:
                RoundedRectangle(cornerRadius: 46, style: .continuous)
                    .stroke(Color(red: 1.0, green: 0.23, blue: 0.19).opacity(pulse ? 0.95 : 0.45), lineWidth: 12)
                    .blur(radius: 12)
                    .padding(2)

            case .warningAmber:
                RoundedRectangle(cornerRadius: 46, style: .continuous)
                    .stroke(Color(red: 1.0, green: 0.72, blue: 0.08).opacity(0.75), lineWidth: 9)
                    .blur(radius: 10)
                    .padding(2)

            case .nudgeRight:
                HStack {
                    Spacer()
                    LinearGradient(
                        colors: [Color(red: 1.0, green: 0.76, blue: 0.05).opacity(0.85), .clear],
                        startPoint: .trailing,
                        endPoint: .leading
                    )
                    .frame(width: 44)
                }

            case .nudgeLeft:
                HStack {
                    LinearGradient(
                        colors: [Color(red: 1.0, green: 0.76, blue: 0.05).opacity(0.85), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: 44)
                    Spacer()
                }

            case .nudgeTop:
                VStack {
                    LinearGradient(
                        colors: [Color(red: 1.0, green: 0.76, blue: 0.05).opacity(0.85), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 56)
                    Spacer()
                }

            case .nudgeBottom:
                VStack {
                    Spacer()
                    LinearGradient(
                        colors: [Color(red: 1.0, green: 0.76, blue: 0.05).opacity(0.85), .clear],
                        startPoint: .bottom,
                        endPoint: .top
                    )
                    .frame(height: 56)
                }
            }
        }
        .animation(.easeInOut(duration: 0.28), value: cue)
        .onAppear {
            withAnimation(.easeInOut(duration: 0.75).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}

// MARK: - Minimal Lens Gaze Dot

private struct LensGazeDot: View {
    let isLookingAtLens: Bool
    let faceDetected: Bool
    let isRecording: Bool

    var body: some View {
        Circle()
            .fill(dotColor)
            .frame(width: isRecording ? 7 : 9, height: isRecording ? 7 : 9)
            .shadow(color: dotColor.opacity(0.85), radius: 6)
            .padding(6)
            .background(.black.opacity(0.38), in: Circle())
            .animation(.easeInOut(duration: 0.2), value: isLookingAtLens)
    }

    private var dotColor: Color {
        if !faceDetected { return .gray }
        return isLookingAtLens ? Color(red: 0.19, green: 0.82, blue: 0.35) : Color(red: 1.0, green: 0.84, blue: 0.04)
    }
}

// MARK: - Whisper Director Pill

private struct DirectorWhisperPill: View {
    let cue: DirectorCue

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: cue.icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(accentColor)

            Text(cue.message)
                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: Capsule())
        .background(Color.black.opacity(0.38), in: Capsule())
        .overlay(Capsule().stroke(accentColor.opacity(0.55), lineWidth: 1))
    }

    private var accentColor: Color {
        switch cue.severity {
        case .good: return Color(red: 0.19, green: 0.82, blue: 0.35)
        case .tip: return Color(red: 1.0, green: 0.84, blue: 0.04)
        case .warning: return Color(red: 1.0, green: 0.62, blue: 0.04)
        case .critical: return Color(red: 1.0, green: 0.27, blue: 0.23)
        }
    }
}

// MARK: - Instagram & TikTok Safe-Zone Mask

private struct ReelsSafeZoneMask: View {
    let size: CGSize

    var body: some View {
        ZStack {
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.white.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .frame(width: 50, height: size.height * 0.25)
                        .padding(.trailing, 10)
                        .padding(.bottom, size.height * 0.16)
                }
            }
            VStack {
                Spacer()
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.white.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .frame(height: size.height * 0.13)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 148)
            }
        }
    }
}
