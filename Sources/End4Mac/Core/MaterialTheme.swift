import AppKit
import SwiftUI

/// Material-style palette roles (primary / secondary / tertiary + tinted
/// neutral surfaces) derived from one seed color. Each `MaterialScheme`
/// decides how far the accent hues move away from the seed and how strongly
/// the seed tints the surfaces, so every scheme produces a visibly different
/// Settings window, floating Dock, widgets and menus.
struct MaterialTheme {
    let seedHex: String
    let isDark: Bool
    let scheme: MaterialScheme
    let transparency: Bool

    private let palette: Palette

    init(seedHex: String, isDark: Bool, scheme: MaterialScheme, transparency: Bool) {
        self.seedHex = seedHex
        self.isDark = isDark
        self.scheme = scheme
        self.transparency = transparency
        self.palette = Palette(seedHex: seedHex, isDark: isDark, scheme: scheme, transparency: transparency)
    }

    var surface: Color { palette.surface }
    var surfaceContainer: Color { palette.surfaceContainer }
    var surfaceContainerHigh: Color { palette.surfaceContainerHigh }
    var primary: Color { palette.primary }
    var onPrimary: Color { palette.onPrimary }
    var secondary: Color { palette.secondary }
    var secondaryContainer: Color { palette.secondaryContainer }
    var tertiary: Color { palette.tertiary }
    var onSurface: Color { palette.onSurface }
    var onSurfaceVariant: Color { palette.onSurfaceVariant }
    var outlineVariant: Color { palette.outlineVariant }
    /// Fill + ink for a selected segmented/pill control (reference style:
    /// light pill with dark glyph in Dark mode, dark pill with light glyph
    /// in Light mode).
    var selectedFill: Color { palette.selectedFill }
    var onSelected: Color { palette.onSelected }

    // MARK: - Palette generation

    /// How one scheme bends the seed color. Hue offsets are fractions of a
    /// full turn; saturations are HSL 0…1.
    private struct Recipe {
        var primaryShift: CGFloat
        var secondaryShift: CGFloat
        var tertiaryShift: CGFloat
        var primarySat: CGFloat
        var accentSat: CGFloat
        var surfaceSat: CGFloat
        var containerSat: CGFloat
        var gray: Bool = false

        static func forScheme(_ scheme: MaterialScheme) -> Recipe {
            switch scheme {
            case .auto:
                return Recipe(primaryShift: 0, secondaryShift: -0.05, tertiaryShift: 0.17,
                              primarySat: 0.60, accentSat: 0.42, surfaceSat: 0.13, containerSat: 0.20)
            case .tonalSpot:
                return Recipe(primaryShift: 0, secondaryShift: -0.04, tertiaryShift: 0.17,
                              primarySat: 0.62, accentSat: 0.44, surfaceSat: 0.18, containerSat: 0.26)
            case .content:
                return Recipe(primaryShift: 0, secondaryShift: -0.02, tertiaryShift: 0.07,
                              primarySat: 0.70, accentSat: 0.56, surfaceSat: 0.30, containerSat: 0.38)
            case .expressive:
                return Recipe(primaryShift: 0.52, secondaryShift: 0.30, tertiaryShift: 0.80,
                              primarySat: 0.86, accentSat: 0.76, surfaceSat: 0.22, containerSat: 0.40)
            case .fidelity:
                return Recipe(primaryShift: 0, secondaryShift: -0.08, tertiaryShift: 0.16,
                              primarySat: 0.70, accentSat: 0.60, surfaceSat: 0.30, containerSat: 0.42)
            case .fruitSalad:
                return Recipe(primaryShift: 0.40, secondaryShift: 0.68, tertiaryShift: 0.90,
                              primarySat: 0.84, accentSat: 0.80, surfaceSat: 0.26, containerSat: 0.44)
            case .monochrome:
                return Recipe(primaryShift: 0, secondaryShift: 0, tertiaryShift: 0,
                              primarySat: 0, accentSat: 0, surfaceSat: 0, containerSat: 0.02, gray: true)
            case .neutral:
                return Recipe(primaryShift: 0, secondaryShift: -0.03, tertiaryShift: 0.10,
                              primarySat: 0.24, accentSat: 0.16, surfaceSat: 0.08, containerSat: 0.12)
            case .rainbow:
                return Recipe(primaryShift: 0.50, secondaryShift: 0.33, tertiaryShift: 0.66,
                              primarySat: 0.90, accentSat: 0.86, surfaceSat: 0.24, containerSat: 0.42)
            }
        }
    }

    private struct Palette {
        let surface: Color
        let surfaceContainer: Color
        let surfaceContainerHigh: Color
        let primary: Color
        let onPrimary: Color
        let secondary: Color
        let secondaryContainer: Color
        let tertiary: Color
        let onSurface: Color
        let onSurfaceVariant: Color
        let outlineVariant: Color
        let selectedFill: Color
        let onSelected: Color

        init(seedHex: String, isDark: Bool, scheme: MaterialScheme, transparency: Bool) {
            let seed = MaterialTheme.seedHSL(seedHex)
            let recipe = Recipe.forScheme(scheme)

            let surfaceHue = seed.h
            let surfaceSat: CGFloat = recipe.gray ? 0 : recipe.surfaceSat
            let containerSat: CGFloat = recipe.gray ? 0 : recipe.containerSat
            let primarySat: CGFloat = recipe.gray ? 0 : min(1, recipe.primarySat + 0.12 * seed.s)
            let accentSat: CGFloat = recipe.gray ? 0 : min(1, recipe.accentSat + 0.10 * seed.s)

            let surfaceL: CGFloat = isDark ? 0.105 : 0.955
            let containerL: CGFloat = isDark ? 0.17 : 0.915
            let highL: CGFloat = isDark ? 0.24 : 0.865
            let primaryL: CGFloat = isDark ? 0.70 : 0.38
            let accentL: CGFloat = isDark ? 0.66 : 0.42
            let tertiaryL: CGFloat = isDark ? 0.72 : 0.36
            let secondaryContainerL: CGFloat = isDark ? 0.27 : 0.84

            let surfaceAlpha: CGFloat = transparency ? (isDark ? 0.80 : 0.84) : 1.0
            let containerAlpha: CGFloat = transparency ? 0.88 : 1.0
            let highAlpha: CGFloat = transparency ? 0.92 : 1.0

            surface = MaterialTheme.hsl(surfaceHue, surfaceSat, surfaceL, surfaceAlpha)
            surfaceContainer = MaterialTheme.hsl(surfaceHue, containerSat, containerL, containerAlpha)
            surfaceContainerHigh = MaterialTheme.hsl(surfaceHue, containerSat, highL, highAlpha)
            primary = MaterialTheme.hsl(seed.h + recipe.primaryShift, primarySat, primaryL, 1)
            secondary = MaterialTheme.hsl(seed.h + recipe.secondaryShift, accentSat, accentL, 1)
            tertiary = MaterialTheme.hsl(seed.h + recipe.tertiaryShift, accentSat, tertiaryL, 1)
            secondaryContainer = MaterialTheme.hsl(seed.h + recipe.secondaryShift, accentSat, secondaryContainerL, 1)
            onPrimary = isDark ? Color.black.opacity(0.88) : Color.white
            onSurface = isDark ? Color.white.opacity(0.92) : Color.black.opacity(0.88)
            onSurfaceVariant = isDark ? Color.white.opacity(0.65) : Color.black.opacity(0.60)
            outlineVariant = isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.10)
            selectedFill = isDark ? Color.white.opacity(0.86) : Color.black.opacity(0.82)
            onSelected = isDark ? Color.black.opacity(0.86) : Color.white
        }
    }

    /// The seed's hue, saturation and lightness (HSL, 0…1).
    private static func seedHSL(_ hex: String) -> (h: CGFloat, s: CGFloat, l: CGFloat) {
        guard let c = NSColor(hex: hex)?.usingColorSpace(.sRGB) else {
            return (0.48, 0.30, 0.42)
        }
        let r = c.redComponent, g = c.greenComponent, b = c.blueComponent
        let maxC = max(r, g, b), minC = min(r, g, b)
        let l = (maxC + minC) / 2
        let delta = maxC - minC
        guard delta > 0.0001 else { return (0, 0, l) }
        let s = delta / (1 - abs(2 * l - 1))
        var h: CGFloat
        if maxC == r {
            h = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
        } else if maxC == g {
            h = (b - r) / delta + 2
        } else {
            h = (r - g) / delta + 4
        }
        h /= 6
        if h < 0 { h += 1 }
        return (h, s, l)
    }

    private static func hsl(_ hue: CGFloat, _ saturation: CGFloat, _ lightness: CGFloat, _ alpha: CGFloat) -> Color {
        var h = hue.truncatingRemainder(dividingBy: 1)
        if h < 0 { h += 1 }
        let s = max(0, min(1, saturation))
        let l = max(0, min(1, lightness))
        if s <= 0.0001 {
            return Color(nsColor: NSColor(srgbRed: l, green: l, blue: l, alpha: alpha))
        }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        func channel(_ t: CGFloat) -> CGFloat {
            var x = t
            if x < 0 { x += 1 }
            if x > 1 { x -= 1 }
            if x < 1.0 / 6.0 { return p + (q - p) * 6 * x }
            if x < 0.5 { return q }
            if x < 2.0 / 3.0 { return p + (q - p) * (2.0 / 3.0 - x) * 6 }
            return p
        }
        return Color(nsColor: NSColor(
            srgbRed: channel(h + 1.0 / 3.0),
            green: channel(h),
            blue: channel(h - 1.0 / 3.0),
            alpha: alpha
        ))
    }

    // MARK: - Wallpaper color extraction

    /// Picks the most vivid, prominent color from an image (weighted by
    /// saturation and mid-lightness) instead of a muddy average, falling back
    /// to the average when the image is essentially grayscale.
    static func extractDominantHex(from image: NSImage) -> String? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let size = 32
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        let bucketCount = 24
        var red = [Double](repeating: 0, count: bucketCount)
        var green = [Double](repeating: 0, count: bucketCount)
        var blue = [Double](repeating: 0, count: bucketCount)
        var weight = [Double](repeating: 0, count: bucketCount)
        var fallbackR = 0.0, fallbackG = 0.0, fallbackB = 0.0, fallbackW = 0.0

        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Double(pixels[i]) / 255.0
            let g = Double(pixels[i + 1]) / 255.0
            let b = Double(pixels[i + 2]) / 255.0
            let maxC = max(r, g, b), minC = min(r, g, b)
            let lum = (maxC + minC) / 2
            guard lum > 0.08 && lum < 0.94 else { continue }
            let sat = maxC > 0.001 ? (maxC - minC) / maxC : 0
            let midWeight = max(0.15, 1 - abs(lum - 0.52) * 1.1)
            let fallback = midWeight
            fallbackR += r * fallback
            fallbackG += g * fallback
            fallbackB += b * fallback
            fallbackW += fallback

            guard sat > 0.15 else { continue }
            var hue: Double
            let delta = maxC - minC
            if maxC == r {
                hue = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
            } else if maxC == g {
                hue = (b - r) / delta + 2
            } else {
                hue = (r - g) / delta + 4
            }
            hue /= 6
            if hue < 0 { hue += 1 }
            let bucket = min(bucketCount - 1, Int(hue * Double(bucketCount)))
            let w = sat * sat * midWeight + 0.001
            red[bucket] += r * w
            green[bucket] += g * w
            blue[bucket] += b * w
            weight[bucket] += w
        }

        if let best = weight.indices.max(by: { weight[$0] < weight[$1] }), weight[best] > 0 {
            let hex = String(
                format: "#%02X%02X%02X",
                Int(round(red[best] / weight[best] * 255)),
                Int(round(green[best] / weight[best] * 255)),
                Int(round(blue[best] / weight[best] * 255))
            )
            return hex
        }
        guard fallbackW > 0 else { return nil }
        return String(
            format: "#%02X%02X%02X",
            Int(round(fallbackR / fallbackW * 255)),
            Int(round(fallbackG / fallbackW * 255)),
            Int(round(fallbackB / fallbackW * 255))
        )
    }
}

extension NSColor {
    convenience init?(hex: String) {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return nil }
        let r = CGFloat((value >> 16) & 0xFF) / 255.0
        let g = CGFloat((value >> 8) & 0xFF) / 255.0
        let b = CGFloat(value & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    /// Returns an uppercase "#RRGGBB" string for the color in sRGB.
    var hexString: String? {
        guard let c = usingColorSpace(.sRGB) else { return nil }
        let r = Int(round(c.redComponent * 255))
        let g = Int(round(c.greenComponent * 255))
        let b = Int(round(c.blueComponent * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
