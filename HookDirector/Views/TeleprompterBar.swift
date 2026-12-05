import SwiftUI

struct TeleprompterBar: View {
    @Binding var scriptText: String
    let isRecording: Bool
    let onClear: () -> Void

    @State private var scrollOffset: CGFloat = 0
    @State private var scrollSpeed: Double = 26 // points per second
    @State private var isAutoScrolling = false
    @State private var timer: Timer?

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Label("NEAR-LENS TELEPROMPTER", systemImage: "text.alignleft")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 0.39, green: 0.82, blue: 1.0))

                Spacer()

                if !isRecording {
                    Button {
                        scrollOffset = 0
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                    }

                    Button(action: onClear) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
            }

            GeometryReader { geo in
                ScrollView(.vertical, showsIndicators: false) {
                    Text(scriptText)
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineSpacing(4)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .offset(y: -scrollOffset)
                }
                .clipped()
                .frame(height: geo.size.height)
            }
            .frame(height: 68)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
        )
        .onChange(of: isRecording) { _, recording in
            if recording {
                scrollOffset = 0
                startScrolling()
            } else {
                stopScrolling()
            }
        }
        .onDisappear {
            stopScrolling()
        }
    }

    private func startScrolling() {
        stopScrolling()
        isAutoScrolling = true
        timer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { _ in
            scrollOffset += CGFloat(scrollSpeed * 0.04)
        }
    }

    private func stopScrolling() {
        timer?.invalidate()
        timer = nil
        isAutoScrolling = false
    }
}
