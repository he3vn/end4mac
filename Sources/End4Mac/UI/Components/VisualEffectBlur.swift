import AppKit
import SwiftUI

struct VisualEffectBlur: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .active

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
    }
}

struct GlassCardModifier: ViewModifier {
    let theme: MaterialTheme
    var cornerRadius: CGFloat = 20

    func body(content: Content) -> some View {
        content
            .background(
                ZStack {
                    if theme.transparency {
                        VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                    }
                    theme.surfaceContainer
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(theme.outlineVariant, lineWidth: 1)
            )
    }
}

extension View {
    func glassCard(theme: MaterialTheme, cornerRadius: CGFloat = 20) -> some View {
        modifier(GlassCardModifier(theme: theme, cornerRadius: cornerRadius))
    }
}
