import SwiftUI

struct HookGuideSheet: View {
    @ObservedObject var speechEngine: SpeechCoachEngine
    @ObservedObject var takeStore: TakeStore
    @Binding var activeScript: String
    @Environment(\.dismiss) private var dismiss

    @State private var isListeningForIdea = false
    @State private var capturedSpokenIdea = ""
    @State private var isGenerating = false
    @State private var generatedPack: GeneratedHookPack? = nil
    @State private var silenceTimer: Timer?
    @State private var pulseMic = false
    @State private var styleProfile: CreatorStyleProfile = .load()
    @State private var newReferenceHook: String = ""

    private let aiCoach = AppleIntelligenceCoach()

    var body: some View {
        NavigationStack {
            List {
                // 1. Voice-First Zero-Typing Hook Brainstormer
                Section {
                    VStack(spacing: 14) {
                        // Pulsing Voice Mic Button
                        Button {
                            if isListeningForIdea {
                                finishSpeakingAndGenerate()
                            } else {
                                startVoiceBrainstorm()
                            }
                        } label: {
                            ZStack {
                                if isListeningForIdea {
                                    Circle()
                                        .fill(Color(red: 0.19, green: 0.82, blue: 0.35).opacity(0.22))
                                        .frame(width: pulseMic ? 96 : 74, height: pulseMic ? 96 : 74)
                                        .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: pulseMic)
                                }

                                Circle()
                                    .fill(isListeningForIdea
                                          ? Color(red: 0.19, green: 0.82, blue: 0.35)
                                          : Color(red: 0.04, green: 0.52, blue: 1.0))
                                    .frame(width: 66, height: 66)
                                    .shadow(color: (isListeningForIdea ? Color.green : Color.blue).opacity(0.45), radius: 12)

                                Image(systemName: isListeningForIdea ? "waveform" : "mic.fill")
                                    .font(.system(size: 26, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 6)

                        Text(statusHeadline)
                            .font(.headline)
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)

                        if !liveDisplayText.isEmpty {
                            Text("\"\(liveDisplayText)\"")
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.9))
                                .multilineTextAlignment(.center)
                                .padding(10)
                                .frame(maxWidth: .infinity)
                                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                        } else {
                            Text("Just say what your video is about out loud — pause when done and hooks appear automatically.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }

                        if isGenerating {
                            HStack(spacing: 8) {
                                ProgressView().tint(.white)
                                Text("Writing 5 viral hooks with Apple Intelligence...")
                                    .font(.caption.bold())
                                    .foregroundStyle(Color(red: 0.39, green: 0.82, blue: 1.0))
                            }
                        } else if isListeningForIdea && wordCount(liveDisplayText) >= 3 {
                            Button {
                                finishSpeakingAndGenerate()
                            } label: {
                                Label("Turn Into 5 Viral Hooks Now", systemImage: "sparkles")
                                    .font(.subheadline.bold())
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Color(red: 0.19, green: 0.82, blue: 0.35))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)

                    // Generated Hooks Output
                    if let pack = generatedPack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("ON-SCREEN TEXT OVERLAY (0–3s)")
                                .font(.system(size: 10, weight: .heavy, design: .rounded))
                                .foregroundStyle(Color(red: 1.0, green: 0.84, blue: 0.04))
                            Text(pack.onScreenCaptionHook)
                                .font(.headline)
                        }

                        ForEach(pack.hooks) { item in
                            Button {
                                activeScript = item.hookLine
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        Text(item.style.uppercased())
                                            .font(.system(size: 10, weight: .heavy, design: .rounded))
                                            .foregroundStyle(Color(red: 0.19, green: 0.82, blue: 0.35))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(Color(red: 0.19, green: 0.82, blue: 0.35).opacity(0.14), in: Capsule())

                                        Spacer()

                                        Label("Shoot This", systemImage: "video.fill")
                                            .font(.caption.bold())
                                            .foregroundStyle(Color(red: 0.39, green: 0.82, blue: 1.0))
                                    }

                                    Text("\"\(item.hookLine)\"")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .multilineTextAlignment(.leading)

                                    Label(item.deliveryTip, systemImage: "megaphone")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    Text("Talk Your Idea — Zero Typing")
                }

                // 2. My Voice DNA (Replaces Generic AI-Guru Hooks With Your Real Style)
                Section {
                    Picker("My On-Camera Vibe", selection: $styleProfile.vibe) {
                        ForEach(CreatorVibe.allCases) { vibe in
                            Text(vibe.rawValue).tag(vibe)
                        }
                    }
                    .onChange(of: styleProfile.vibe) { _, _ in
                        styleProfile.save()
                    }

                    ForEach(Array(styleProfile.referenceHooks.enumerated()), id: \.offset) { idx, ref in
                        HStack {
                            Text("\"\(ref)\"")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.88))
                            Spacer()
                            Button(role: .destructive) {
                                styleProfile.referenceHooks.remove(at: idx)
                                styleProfile.save()
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.red.opacity(0.8))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack {
                        TextField("Paste a real hook you love (optional)", text: $newReferenceHook)
                            .font(.caption)
                        Button("Add") {
                            let clean = newReferenceHook.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !clean.isEmpty else { return }
                            styleProfile.referenceHooks.append(clean)
                            styleProfile.save()
                            newReferenceHook = ""
                        }
                        .font(.caption.bold())
                        .disabled(newReferenceHook.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                } header: {
                    Text("My Voice DNA (Anti-Cringe Filter)")
                } footer: {
                    Text("Conditioned on your vibe, favorite real hooks, and \(takeStore.provenWinnerHooks.count) proven winning take(s).")
                }

                // 3. Quick Viral Hook Formulas (1-Tap Fallback)
                Section {
                    ForEach(HookLibrary.templates) { template in
                        Button {
                            activeScript = template.example
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(template.category.uppercased())
                                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                                    .foregroundStyle(Color(red: 1.0, green: 0.84, blue: 0.04))
                                Text("\"\(template.example)\"")
                                    .font(.subheadline)
                                    .foregroundStyle(.white.opacity(0.92))
                                    .multilineTextAlignment(.leading)
                            }
                            .padding(.vertical, 2)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Or Tap a Proven Viral Formula")
                }
            }
            .navigationTitle("Talk & Get Hooks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                // Auto-start listening immediately — zero typing, zero extra tap!
                startVoiceBrainstorm()
            }
            .onDisappear {
                stopVoiceBrainstorm()
            }
            .onChange(of: speechEngine.liveTranscript) { _, newText in
                guard isListeningForIdea else { return }
                let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                capturedSpokenIdea = trimmed

                // Auto-trigger Apple Intelligence after 1.8s of silence once user spoke 4+ words
                if wordCount(trimmed) >= 4 {
                    resetSilenceAutoTrigger()
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var liveDisplayText: String {
        let live = speechEngine.liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        return live.isEmpty ? capturedSpokenIdea : live
    }

    private var statusHeadline: String {
        if isGenerating { return "Crafting Your Viral Hooks..." }
        if isListeningForIdea { return "Listening... Just Talk" }
        if generatedPack != nil { return "Tap Any Hook to Shoot — Or Tap Mic to Retry" }
        return "Tap & Talk Your Video Idea"
    }

    private func startVoiceBrainstorm() {
        silenceTimer?.invalidate()
        capturedSpokenIdea = ""
        isListeningForIdea = true
        pulseMic = true
        speechEngine.startListeningForTake()
    }

    private func stopVoiceBrainstorm() {
        silenceTimer?.invalidate()
        silenceTimer = nil
        isListeningForIdea = false
        pulseMic = false
        speechEngine.stopListening()
    }

    private func resetSilenceAutoTrigger() {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: 1.8, repeats: false) { _ in
            finishSpeakingAndGenerate()
        }
    }

    private func finishSpeakingAndGenerate() {
        let spoken = liveDisplayText.trimmingCharacters(in: .whitespacesAndNewlines)
        stopVoiceBrainstorm()
        guard !spoken.isEmpty else { return }

        isGenerating = true
        Task {
            let pack = await aiCoach.generateCustomHooks(
                topic: spoken,
                audience: "",
                styleProfile: styleProfile,
                provenWinners: takeStore.provenWinnerHooks
            )
            await MainActor.run {
                generatedPack = pack
                isGenerating = false
            }
        }
    }

    private func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).count
    }
}
