import SwiftUI
import AVKit

struct UGCPackReviewSheet: View {
    let pack: UGCPackResult
    @Environment(\.dismiss) private var dismiss

    @State private var selectedIndex = 0
    @State private var player: AVPlayer?
    @State private var isSavingAll = false
    @State private var statusMessage: String?

    private let autoCutEngine = AutoCutEngine()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // Header
                    VStack(spacing: 4) {
                        Label("3 READY-TO-DELIVER UGC VARIATIONS", systemImage: "checkmark.seal.fill")
                            .font(.system(size: 11, weight: .heavy, design: .rounded))
                            .foregroundStyle(Color(red: 0.19, green: 0.82, blue: 0.35))
                        Text("3 Hooks + 1 Body Auto-Stitched (1080p MP4)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    // Variation Picker Pills
                    Picker("Variation", selection: $selectedIndex) {
                        ForEach(Array(pack.variations.enumerated()), id: \.offset) { idx, _ in
                            Text("Hook \(idx + 1)").tag(idx)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: selectedIndex) { _, idx in
                        loadPlayer(at: idx)
                    }

                    // Inline Video Preview
                    if let player {
                        VideoPlayer(player: player)
                            .frame(height: 360)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }

                    if pack.variations.indices.contains(selectedIndex) {
                        let current = pack.variations[selectedIndex]
                        VStack(alignment: .leading, spacing: 6) {
                            Text(current.label.uppercased())
                                .font(.caption2.bold())
                                .foregroundStyle(Color(red: 1.0, green: 0.84, blue: 0.04))
                            Text("\"\(current.hookTranscript)\"")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))

                        HStack(spacing: 10) {
                            Button {
                                saveAllVariations()
                            } label: {
                                HStack {
                                    if isSavingAll {
                                        ProgressView().tint(.black)
                                    } else {
                                        Image(systemName: "square.and.arrow.down.on.square.fill")
                                    }
                                    Text(isSavingAll ? "Saving All 3..." : "Save All 3 to Photos")
                                        .font(.subheadline.bold())
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color(red: 0.19, green: 0.82, blue: 0.35), in: RoundedRectangle(cornerRadius: 14))
                                .foregroundStyle(.black)
                            }
                            .disabled(isSavingAll)

                            ShareLink(item: current.videoURL) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.headline)
                                    .frame(width: 50, height: 46)
                                    .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                                    .foregroundStyle(.white)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(Color(red: 0.04, green: 0.05, blue: 0.07))
            .navigationTitle("3-Hook UGC Pack")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }.bold()
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let msg = statusMessage {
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
                loadPlayer(at: 0)
            }
            .onDisappear {
                player?.pause()
            }
        }
        .preferredColorScheme(.dark)
    }

    private func loadPlayer(at index: Int) {
        player?.pause()
        guard pack.variations.indices.contains(index) else { return }
        player = AVPlayer(url: pack.variations[index].videoURL)
    }

    private func saveAllVariations() {
        isSavingAll = true
        Task {
            do {
                try await autoCutEngine.saveAllToPhotos(pack.variations)
                await MainActor.run {
                    isSavingAll = false
                    statusMessage = "All 3 UGC Variations Saved to Photos!"
                }
            } catch {
                await MainActor.run {
                    isSavingAll = false
                    statusMessage = error.localizedDescription
                }
            }
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            await MainActor.run { statusMessage = nil }
        }
    }
}
