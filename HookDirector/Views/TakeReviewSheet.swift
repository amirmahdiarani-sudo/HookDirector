import SwiftUI
import AVKit

struct TakeReviewSheet: View {
    let report: HookScoreReport
    let takeStore: TakeStore
    let onReshootWithHook: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var player: AVPlayer?
    @State private var exportStatusMessage: String?
    @State private var isExporting = false
    @State private var polishedShareURL: URL? = nil
    @State private var animatedScoreProgress: Double = 0
    @State private var markedWinner: Bool = false
    private let viralExporter = ViralExportEngine()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // 0. Zero-Stumble Auto-Cut Confirmation Banner
                    if report.stumblesRemovedCount > 0 {
                        HStack(spacing: 10) {
                            Image(systemName: "scissors")
                                .font(.headline)
                                .foregroundStyle(.black)
                            Text("Zero-Stumble cut \(report.stumblesRemovedCount) stumble\(report.stumblesRemovedCount == 1 ? "" : "s") & dead air into 1 seamless 1080p take.")
                                .font(.caption.bold())
                                .foregroundStyle(.black)
                            Spacer()
                        }
                        .padding(12)
                        .background(Color(red: 1.0, green: 0.84, blue: 0.04), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    // 1. Hero Score Ring + Grade
                    heroScoreCard

                    // 2. 1-Tap Viral Polish & Post to Instagram / TikTok
                    viralExportCard

                    // 3. Closed-Loop Real Results Calibration (Trains Your Personal AI)
                    provenWinnerCard

                    // 4. Video Preview Player (if recorded file exists)
                    if let player {
                        VideoPlayer(player: player)
                            .frame(height: 290)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .stroke(Color.white.opacity(0.14), lineWidth: 1)
                            )
                    }

                    // 3. First 3.5s Hook Transcript Card
                    hookTranscriptCard

                    // 4. AI Director Notes
                    directorNotesCard

                    // 5. 3 Stronger Hook Rewrites (Closed-Loop Reshoot!)
                    rewritesCard

                    // 6. 7-Dimension Breakdown
                    dimensionsCard
                }
                .padding(16)
            }
            .background(Color(red: 0.04, green: 0.05, blue: 0.07))
            .navigationTitle("Director's Cut")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        takeStore.delete(report)
                        dismiss()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("Discard Take")

                    Button {
                        exportVideo()
                    } label: {
                        if isExporting {
                            ProgressView()
                        } else {
                            Label("Save", systemImage: "square.and.arrow.down")
                                .font(.subheadline.bold())
                        }
                    }
                    .disabled(isExporting || report.resolvedVideoURL == nil)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let msg = exportStatusMessage {
                    Text(msg)
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color(red: 0.19, green: 0.82, blue: 0.35), in: Capsule())
                        .padding(.bottom, 8)
                }
            }
            .onAppear {
                markedWinner = report.realPerformance?.isProvenWinner ?? false
                if let url = report.resolvedVideoURL {
                    player = AVPlayer(url: url)
                }
                withAnimation(.easeOut(duration: 0.85)) {
                    animatedScoreProgress = Double(report.totalScore) / 100.0
                }
            }
            .onDisappear {
                player?.pause()
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Subviews

    private var heroScoreCard: some View {
        HStack(spacing: 18) {
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.12), lineWidth: 10)
                Circle()
                    .trim(from: 0, to: animatedScoreProgress)
                    .stroke(scoreColor, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))

                VStack(spacing: 1) {
                    Text("\(report.totalScore)")
                        .font(.system(size: 32, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                    Text("/ 100")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 96, height: 96)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(report.detectedArchetype.uppercased())
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .foregroundStyle(scoreColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(scoreColor.opacity(0.16), in: Capsule())

                    if report.poweredByAppleIntelligence {
                        Label("Apple AI", systemImage: "sparkles")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color(red: 0.39, green: 0.82, blue: 1.0))
                    }
                }

                Text(report.gradeTitle)
                    .font(.title3.bold())
                    .foregroundStyle(.white)

                Text(report.gradeSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 12) {
                    Label(String(format: "%.1fs", report.durationSeconds), systemImage: "clock")
                    if report.wordsPerMinute > 0 {
                        Label("\(report.wordsPerMinute) WPM", systemImage: "speedometer")
                    }
                    if let delay = report.firstWordDelaySeconds {
                        Label(String(format: "%.2fs start", delay), systemImage: "bolt")
                    }
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white.opacity(0.75))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var viralExportCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("READY TO POST — INSTAGRAM & TIKTOK", systemImage: "paperplane.fill")
                    .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color(red: 0.19, green: 0.82, blue: 0.35))
                Spacer()
                Text("9:16 MP4")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
            }

            Text("Auto-trims start/end dead air and normalizes voice loudness to broadcast Reels & TikTok level.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button {
                    polishAndSaveViralCut()
                } label: {
                    HStack {
                        if isExporting {
                            ProgressView().tint(.black)
                        } else {
                            Image(systemName: "wand.and.stars")
                        }
                        Text(isExporting ? "Polishing..." : "Polish & Save to Photos")
                            .font(.subheadline.bold())
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color(red: 0.19, green: 0.82, blue: 0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(.black)
                }
                .disabled(isExporting || report.resolvedVideoURL == nil)

                if let shareURL = polishedShareURL ?? report.resolvedVideoURL {
                    ShareLink(item: shareURL) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.subheadline.bold())
                            .frame(width: 46, height: 42)
                            .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(.white)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func polishAndSaveViralCut() {
        isExporting = true
        Task {
            do {
                let mp4URL = try await viralExporter.prepareViralPostableMP4(
                    for: report,
                    autoTrimDeadAir: true,
                    boostVoiceLoudness: true
                )
                try await viralExporter.saveMP4ToPhotos(mp4URL)
                await MainActor.run {
                    polishedShareURL = mp4URL
                    isExporting = false
                    exportStatusMessage = "Viral Cut Polished & Saved to Photos!"
                }
            } catch {
                await MainActor.run {
                    isExporting = false
                    exportStatusMessage = error.localizedDescription
                }
            }
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            await MainActor.run {
                exportStatusMessage = nil
            }
        }
    }

    private var provenWinnerCard: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(markedWinner ? "Saved to Your Winning Voice DNA" : "Did this video perform well?")
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                Text("Tag real winners so Apple Intelligence learns your actual style & niche.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                markedWinner.toggle()
                takeStore.updateRealPerformance(
                    for: report.id,
                    log: RealPerformanceLog(views: nil, threeSecondHoldPercent: nil, isProvenWinner: markedWinner)
                )
            } label: {
                Label(markedWinner ? "Winner" : "Tag Win", systemImage: markedWinner ? "crown.fill" : "crown")
                    .font(.caption.bold())
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(markedWinner ? Color(red: 1.0, green: 0.84, blue: 0.04) : Color.white.opacity(0.12), in: Capsule())
                    .foregroundStyle(markedWinner ? .black : .white)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var hookTranscriptCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("FIRST 3.5 SECONDS (YOUR HOOK)", systemImage: "quote.opening")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .foregroundStyle(Color(red: 1.0, green: 0.84, blue: 0.04))

            Text("\"\(report.hookTranscript)\"")
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var directorNotesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("AI DIRECTOR NOTES", systemImage: "megaphone.fill")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .foregroundStyle(Color(red: 0.39, green: 0.82, blue: 1.0))

            ForEach(Array(report.directorNotes.enumerated()), id: \.offset) { idx, note in
                HStack(alignment: .top, spacing: 10) {
                    Text("\(idx + 1)")
                        .font(.caption2.bold())
                        .foregroundStyle(.black)
                        .frame(width: 20, height: 20)
                        .background(Color(red: 0.39, green: 0.82, blue: 1.0), in: Circle())
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.92))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var rewritesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("STRONGER HOOK REWRITES", systemImage: "sparkles")
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color(red: 0.19, green: 0.82, blue: 0.35))
                Spacer()
                Text("Tap to Reshoot")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
            }

            ForEach(Array(report.hookRewrites.enumerated()), id: \.offset) { _, rewrite in
                Button {
                    onReshootWithHook(rewrite)
                    dismiss()
                } label: {
                    HStack(alignment: .center, spacing: 10) {
                        Text("\"\(rewrite)\"")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Image(systemName: "arrow.triangle.2.circlepath.camera.fill")
                            .font(.subheadline)
                            .foregroundStyle(Color(red: 0.19, green: 0.82, blue: 0.35))
                    }
                    .padding(12)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color(red: 0.19, green: 0.82, blue: 0.35).opacity(0.35), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var dimensionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("7-DIMENSION RETENTION BREAKDOWN", systemImage: "chart.bar.fill")
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .foregroundStyle(.white.opacity(0.7))

            ForEach(report.dimensions) { dim in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Label(dim.name, systemImage: dim.icon)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        Text("\(dim.score)/\(dim.maxScore)")
                            .font(.subheadline.bold().monospacedDigit())
                            .foregroundStyle(colorForRatio(dim.ratio))
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.1))
                            Capsule()
                                .fill(colorForRatio(dim.ratio))
                                .frame(width: max(6, geo.size.width * dim.ratio))
                        }
                    }
                    .frame(height: 6)

                    Text(dim.feedback)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var scoreColor: Color {
        if report.totalScore >= 82 { return Color(red: 0.19, green: 0.82, blue: 0.35) }
        if report.totalScore >= 65 { return Color(red: 1.0, green: 0.84, blue: 0.04) }
        return Color(red: 1.0, green: 0.36, blue: 0.28)
    }

    private func colorForRatio(_ ratio: Double) -> Color {
        if ratio >= 0.78 { return Color(red: 0.19, green: 0.82, blue: 0.35) }
        if ratio >= 0.55 { return Color(red: 1.0, green: 0.84, blue: 0.04) }
        return Color(red: 1.0, green: 0.36, blue: 0.28)
    }

    private func exportVideo() {
        isExporting = true
        takeStore.exportToPhotos(report: report) { result in
            isExporting = false
            switch result {
            case .success:
                exportStatusMessage = "Saved to iPhone Photos!"
            case .failure(let err):
                exportStatusMessage = err.localizedDescription
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                exportStatusMessage = nil
            }
        }
    }
}
