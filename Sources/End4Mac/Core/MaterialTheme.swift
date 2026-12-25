import AppKit
import SwiftUI

struct MaterialTheme {
    let seedHex: String
    let isDark: Bool
    let scheme: MaterialScheme
    let transparency: Bool

    private var seedNSColor: NSColor {
        NSColor(hex: seedHex) ?? NSColor(calibratedRed: 0.29, green: 0.55, blue: 0.51, alpha: 1)
    }

    private var hue: CGFloat {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        (seedNSColor.usingColorSpace(.sRGB) ?? seedNSColor).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return h
    }

    private var saturationFactor: CGFloat {
        switch scheme {
        case .monochrome: return 0.0
        case .neutral: return 0.15
        case .tonalSpot, .auto: return 0.45
        case .content, .fidelity: return 0.65
        case .expressive, .fruitSalad, .rainbow: return 0.85
        }
    }

    var surface: Color {
        let base = isDark
            ? NSColor(hue: hue, saturation: 0.12 * saturationFactor, brightness: 0.11, alpha: transparency ? 0.72 : 0.96)
            : NSColor(hue: hue, saturation: 0.10 * saturationFactor, brightness: 0.95, alpha: transparency ? 0.78 : 0.96)
        return Color(nsColor: base)
    }

    var surfaceContainer: Color {
        let base = isDark
            ? NSColor(hue: hue, saturation: 0.16 * saturationFactor, brightness: 0.30, alpha: transparency ? 0.82 : 0.96)
            : NSColor(hue: hue, saturation: 0.12 * saturationFactor, brightness: 0.91, alpha: transparency ? 0.78 : 0.95)
        return Color(nsColor: base)
    }

    var surfaceContainerHigh: Color {
        let base = isDark
            ? NSColor(hue: hue, saturation: 0.18 * saturationFactor, brightness: 0.38, alpha: transparency ? 0.86 : 0.98)
            : NSColor(hue: hue, saturation: 0.14 * saturationFactor, brightness: 0.86, alpha: transparency ? 0.82 : 0.98)
        return Color(nsColor: base)
    }

    var primary: Color {
        let base = isDark
            ? NSColor(hue: hue, saturation: 0.48 * max(0.2, saturationFactor), brightness: 0.86, alpha: 1.0)
            : NSColor(hue: hue, saturation: 0.62 * max(0.2, saturationFactor), brightness: 0.42, alpha: 1.0)
        return Color(nsColor: base)
    }

    var onPrimary: Color {
        isDark ? Color.black.opacity(0.88) : Color.white
    }

    var secondaryContainer: Color {
        let base = isDark
            ? NSColor(hue: hue, saturation: 0.28 * saturationFactor, brightness: 0.28, alpha: 0.85)
            : NSColor(hue: hue, saturation: 0.25 * saturationFactor, brightness: 0.84, alpha: 0.85)
        return Color(nsColor: base)
    }

    var onSurface: Color {
        isDark ? Color.white.opacity(0.92) : Color.black.opacity(0.88)
    }

    var onSurfaceVariant: Color {
        isDark ? Color.white.opacity(0.65) : Color.black.opacity(0.60)
    }

    var outlineVariant: Color {
        isDark ? Color.white.opacity(0.06) : Color.black.opacity(0.10)
    }

    static func extractDominantHex(from image: NSImage) -> String? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let size = 16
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

        var rSum = 0, gSum = 0, bSum = 0, count = 0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let r = Int(pixels[i])
            let g = Int(pixels[i + 1])
            let b = Int(pixels[i + 2])
            let lum = (r + g + b) / 3
            if lum > 25 && lum < 235 {
                rSum += r
                gSum += g
                bSum += b
                count += 1
            }
        }
        guard count > 0 else { return nil }
        return String(format: "#%02X%02X%02X", rSum / count, gSum / count, bSum / count)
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
