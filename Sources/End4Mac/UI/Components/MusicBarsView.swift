import SwiftUI
import AppKit

/// Animated equalizer bars shown next to the now-playing song name.
/// Uses GPU-composited Core Animation (`transform.scale.y`) with zero timers
/// and zero main-thread wakeups.
struct MusicBarsView: View {
    let isPlaying: Bool
    let level: Double // 0...1 (system volume)
    let color: Color

    private let barCount = 4
    private let maxHeight: CGFloat = 16
    private let barWidth: CGFloat = 3
    private let spacing: CGFloat = 2

    var body: some View {
        MusicBarsRepresentable(
            isPlaying: isPlaying,
            level: level,
            color: NSColor(color),
            barCount: barCount,
            barWidth: barWidth,
            spacing: spacing,
            maxHeight: maxHeight
        )
        .frame(width: CGFloat(barCount) * barWidth + CGFloat(barCount - 1) * spacing, height: maxHeight)
        .accessibilityLabel(isPlaying ? "Playing" : "No media")
    }
}

private struct MusicBarsRepresentable: NSViewRepresentable {
    let isPlaying: Bool
    let level: Double
    let color: NSColor
    let barCount: Int
    let barWidth: CGFloat
    let spacing: CGFloat
    let maxHeight: CGFloat

    func makeNSView(context: Context) -> MusicBarsNSView {
        MusicBarsNSView(barCount: barCount, barWidth: barWidth, spacing: spacing, maxHeight: maxHeight, color: color)
    }

    func updateNSView(_ nsView: MusicBarsNSView, context: Context) {
        nsView.configure(isPlaying: isPlaying, level: level, color: color)
    }
}

private final class MusicBarsNSView: NSView {
    private var barLayers: [CALayer] = []
    private let barWidth: CGFloat
    private let spacing: CGFloat
    private let maxHeight: CGFloat
    private var animating = false

    init(barCount: Int, barWidth: CGFloat, spacing: CGFloat, maxHeight: CGFloat, color: NSColor) {
        self.barWidth = barWidth
        self.spacing = spacing
        self.maxHeight = maxHeight
        let totalWidth = CGFloat(barCount) * barWidth + CGFloat(barCount - 1) * spacing
        super.init(frame: NSRect(x: 0, y: 0, width: totalWidth, height: maxHeight))
        wantsLayer = true
        guard let root = layer else { return }
        let idleFractions: [CGFloat] = [0.25, 0.5, 0.31, 0.62]
        for i in 0..<barCount {
            let bar = CALayer()
            bar.backgroundColor = color.cgColor
            bar.cornerRadius = 1.5
            bar.anchorPoint = CGPoint(x: 0.5, y: 0.0)
            bar.bounds = CGRect(x: 0, y: 0, width: barWidth, height: maxHeight)
            bar.position = CGPoint(x: CGFloat(i) * (barWidth + spacing) + barWidth / 2, y: 0)
            bar.transform = CATransform3DMakeScale(1, idleFractions[i % idleFractions.count], 1)
            root.addSublayer(bar)
            barLayers.append(bar)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func configure(isPlaying: Bool, level: Double, color: NSColor) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for bar in barLayers { bar.backgroundColor = color.cgColor }
        CATransaction.commit()

        guard isPlaying else {
            if animating {
                animating = false
                let idleFractions: [CGFloat] = [0.25, 0.5, 0.31, 0.62]
                for (i, bar) in barLayers.enumerated() {
                    bar.removeAnimation(forKey: "bounce")
                    bar.transform = CATransform3DMakeScale(1, idleFractions[i % idleFractions.count], 1)
                }
            }
            return
        }

        if !animating {
            animating = true
            let amp = CGFloat(max(0.35, min(1.0, level)))
            let durations: [Double] = [0.38, 0.52, 0.44, 0.48]
            let highs: [CGFloat] = [0.75, 1.0, 0.65, 0.92]
            for (i, bar) in barLayers.enumerated() {
                let anim = CABasicAnimation(keyPath: "transform.scale.y")
                anim.fromValue = 0.22
                anim.toValue = max(0.32, highs[i % highs.count] * amp)
                anim.duration = durations[i % durations.count]
                anim.autoreverses = true
                anim.repeatCount = .infinity
                anim.timeOffset = Double(i) * 0.13
                anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                anim.isRemovedOnCompletion = false
                bar.add(anim, forKey: "bounce")
            }
        }
    }
}
