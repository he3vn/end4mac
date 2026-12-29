import SwiftUI
import AppKit
import CoreText

/// Rubik — the open-source (SIL OFL) typeface used by the end4 desktop that
/// frame_010.jpg was captured from. The weights are bundled in
/// Resources/Fonts and registered at launch.
enum GlassFont {
    private static let files = [
        "Rubik-400": "Rubik-Regular",
        "Rubik-500": "Rubik-Medium",
        "Rubik-600": "Rubik-SemiBold",
        "Rubik-700": "Rubik-Bold",
        "Rubik-800": "Rubik-ExtraBold",
        "Rubik-900": "Rubik-Black"
    ]

    static func registerBundledFonts() {
        var dirs: [URL] = []
        if let resources = Bundle.main.resourceURL {
            dirs.append(resources.appendingPathComponent("Fonts"))
        }
        dirs.append(Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/Fonts"))
        dirs.append(URL(fileURLWithPath: "Resources/Fonts"))
        dirs.append(URL(fileURLWithPath: "../Resources/Fonts"))
        for dir in dirs {
            var foundAny = false
            for file in files.keys {
                let url = dir.appendingPathComponent("\(file).ttf")
                if FileManager.default.fileExists(atPath: url.path) {
                    CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
                    foundAny = true
                }
            }
            if foundAny { break }
        }
    }

    static func postScriptName(for weight: Font.Weight) -> String {
        switch weight {
        case .black: return "Rubik-Black"
        case .heavy: return "Rubik-ExtraBold"
        case .bold: return "Rubik-Bold"
        case .semibold: return "Rubik-SemiBold"
        case .medium: return "Rubik-Medium"
        default: return "Rubik-Regular"
        }
    }

    static func rubik(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom(postScriptName(for: weight), size: size)
    }

    static func nsFont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> NSFont {
        NSFont(name: postScriptName(for: weight), size: size) ?? .systemFont(ofSize: size)
    }

    static func width(_ text: String, _ size: CGFloat, _ weight: Font.Weight = .regular) -> CGFloat {
        (text as NSString).size(withAttributes: [.font: nsFont(size, weight)]).width
    }
}

/// Rubik label optionally compressed horizontally (xScale < 1) to reproduce
/// the narrower condensed labels seen on frame_010 (user card name, bar date,
/// profile text, etc.). The view reports its compressed width to layout.
struct GlassLabel: View {
    let text: String
    let size: CGFloat
    let weight: Font.Weight
    let xScale: CGFloat
    let color: Color

    init(_ text: String, size: CGFloat, weight: Font.Weight = .regular, scale: CGFloat = 1, color: Color) {
        self.text = text
        self.size = size
        self.weight = weight
        self.xScale = scale
        self.color = color
    }

    var body: some View {
        let natural = GlassFont.width(text, size, weight)
        Text(text)
            .font(GlassFont.rubik(size, weight))
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
            .scaleEffect(x: xScale, y: 1, anchor: .leading)
            .frame(width: max(1, natural * xScale), alignment: .leading)
    }
}


/// Soft scalloped seal (rosette) used behind tile, weather, play and power
/// glyphs on frame_010: a gently wave-modulated disc with twelve rounded
/// scallops. SF Symbols' 8-lobed `seal.fill` is too coarse and a union of
/// circles reads as gear teeth, so the outline is generated analytically.
struct RosetteShape: Shape {
    var lobes: Int = 12
    var amplitude: CGFloat = 0.12

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        let steps = 360
        for index in 0...steps {
            let theta = Double(index) / Double(steps) * 2 * Double.pi
            // Broad rounded petals with narrow valleys: flatten the cosine
            // crest by raising the half-wave to a power below one.
            let crest = pow(0.5 + 0.5 * cos(Double(lobes) * theta), 0.55)
            let wave = 1.0 - amplitude + amplitude * crest
            let r = radius * CGFloat(wave)
            let point = CGPoint(
                x: center.x + r * CGFloat(cos(theta)),
                y: center.y + r * CGFloat(sin(theta))
            )
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}
