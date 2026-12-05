import SwiftUI

struct TakesLibrarySheet: View {
    @ObservedObject var takeStore: TakeStore
    let onSelectTake: (HookScoreReport) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isComparing = false
    @State private var verdict: MultiTakeVerdict? = nil

    private let aiCoach = AppleIntelligenceCoach()

    var body: some View {
        NavigationStack {
            Group {
                if takeStore.takes.isEmpty {
                    ContentUnavailableView(
                        "No Takes Recorded Yet",
                        systemImage: "video.badge.waveform",
                        description: Text("Record your first talking-head hook. HookDirector will score every take and crown your best one.")
                    )
                } else {
                    List {
                        // Apple Intelligence Multi-Take Executive Producer Verdict
                        if takeStore.takes.count >= 2 {
                            Section {
                                if let verdict {
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack {
                                            Label(
                                                verdict.usedAppleIntelligence ? "APPLE INTELLIGENCE VERDICT" : "DIRECTOR VERDICT",
                                                systemImage: "sparkles"
                                            )
                                            .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                                            .foregroundStyle(Color(red: 0.39, green: 0.82, blue: 1.0))
                                            Spacer()
                                            Button("Refresh") { runComparison() }
                                                .font(.caption2.bold())
                                        }

                                        Text(verdict.headline)
                                            .font(.headline)
                                            .foregroundStyle(.white)

                                        Text(verdict.rationale)
                                            .font(.subheadline)
                                            .foregroundStyle(.white.opacity(0.85))
                                    }
                                    .padding(.vertical, 4)
                                } else {
                                    Button {
                                        runComparison()
                                    } label: {
                                        HStack {
                                            if isComparing {
                                                ProgressView().tint(.white)
                                            } else {
                                                Image(systemName: "apple.intelligence")
                                            }
                                            Text(isComparing ? "Comparing Takes On-Device..." : "Ask Apple AI Which Take Wins")
                                                .font(.subheadline.bold())
                                        }
                                        .frame(maxWidth: .infinity)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(Color(red: 0.04, green: 0.52, blue: 1.0))
                                    .disabled(isComparing)
                                }
                            }
                        }

                        Section {
                            ForEach(takeStore.takes) { take in
                                Button {
                                    dismiss()
                                    onSelectTake(take)
                                } label: {
                                    takeRow(take: take, isBest: take.id == takeStore.bestTakeID)
                                }
                                .buttonStyle(.plain)
                            }
                            .onDelete { offsets in
                                for idx in offsets {
                                    takeStore.delete(takeStore.takes[idx])
                                }
                            }
                        } header: {
                            Text("Recorded Takes (\(takeStore.takes.count))")
                        }
                    }
                }
            }
            .navigationTitle("Takes & Best-Take Rank")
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

    private func runComparison() {
        isComparing = true
        Task {
            let result = await aiCoach.compareTakes(takeStore.takes)
            await MainActor.run {
                verdict = result
                isComparing = false
            }
        }
    }

    private func takeRow(take: HookScoreReport, isBest: Bool) -> some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(scoreColor(take.totalScore).opacity(0.18))
                    .frame(width: 52, height: 52)
                Text("\(take.totalScore)")
                    .font(.system(size: 19, weight: .heavy, design: .rounded))
                    .foregroundStyle(scoreColor(take.totalScore))
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if isBest {
                        Label("BEST TAKE", systemImage: "crown.fill")
                            .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(red: 1.0, green: 0.84, blue: 0.04), in: Capsule())
                    }
                    Text(take.gradeTitle)
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                    Spacer()
                    Text(take.createdAt, style: .time)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Text("\"\(take.hookTranscript)\"")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.82))
                    .lineLimit(2)

                HStack(spacing: 10) {
                    Text(take.detectedArchetype)
                    Text("•")
                    Text(String(format: "%.1fs", take.durationSeconds))
                    if take.wordsPerMinute > 0 {
                        Text("•")
                        Text("\(take.wordsPerMinute) WPM")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func scoreColor(_ score: Int) -> Color {
        if score >= 82 { return Color(red: 0.19, green: 0.82, blue: 0.35) }
        if score >= 65 { return Color(red: 1.0, green: 0.84, blue: 0.04) }
        return Color(red: 1.0, green: 0.36, blue: 0.28)
    }
}
