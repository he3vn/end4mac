import SwiftUI
import Combine

/// Animated equalizer bars shown next to the now-playing song name (reference-style).
/// Animates when media is playing; amplitude scales with system volume.
struct MusicBarsView: View {
    let isPlaying: Bool
    let level: Double // 0...1 (system volume)
    let color: Color

    @State private var heights: [CGFloat] = [4, 10, 6, 12]
    private let timer = Timer.publish(every: 0.14, on: .main, in: .common).autoconnect()

    private let barCount = 4
    private let maxHeight: CGFloat = 16
    private let minHeight: CGFloat = 3
    private let barWidth: CGFloat = 3

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<barCount, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(color)
                    .frame(width: barWidth, height: heights.indices.contains(i) ? heights[i] : minHeight)
            }
        }
        .frame(width: CGFloat(barCount) * barWidth + CGFloat(barCount - 1) * 2, height: maxHeight, alignment: .bottom)
        .onReceive(timer) { _ in tick() }
        .onAppear { tick() }
        .accessibilityLabel(isPlaying ? "Playing" : "No media")
    }

    private func tick() {
        guard isPlaying else {
            let idle: [CGFloat] = [4, 8, 5, 10]
            if heights != idle {
                withAnimation(.easeOut(duration: 0.18)) { heights = idle }
            }
            return
        }
        let amp = CGFloat(max(0.25, min(1.0, level)))
        let targetMax = minHeight + (maxHeight - minHeight) * amp
        let weights: [CGFloat] = [0.65, 1.0, 0.55, 0.9]
        var next: [CGFloat] = []
        for i in 0..<barCount {
            let random = CGFloat.random(in: 0.2...1.0)
            let h = minHeight + (targetMax - minHeight) * random * weights[i]
            next.append(max(minHeight, min(maxHeight, h)))
        }
        withAnimation(.easeInOut(duration: 0.14)) {
            heights = next
        }
    }
}
