import AppKit
import ImageIO
import UniformTypeIdentifiers

enum ImageOutputFormat: String, CaseIterable, Identifiable {
    case png = "PNG"
    case jpg = "JPG"
    case webp = "WEBP"
    case avif = "AVIF"
    case heic = "HEIC"
    case tiff = "TIFF"
    case bmp = "BMP"
    case gif = "GIF"
    case pdf = "PDF"

    var id: String { rawValue }

    var fileExtension: String { rawValue.lowercased() }

    /// ImageIO destination type for formats the system can encode natively.
    var typeIdentifier: String? {
        switch self {
        case .png: return "public.png"
        case .jpg: return "public.jpeg"
        case .avif: return "public.avif"
        case .heic: return "public.heic"
        case .tiff: return "public.tiff"
        case .bmp: return "com.microsoft.bmp"
        case .gif: return "com.compuserve.gif"
        case .pdf, .webp: return nil
        }
    }
}

enum ImageConversionError: LocalizedError {
    case unreadable
    case encodingFailed(String)
    case missingWebPEncoder

    var errorDescription: String? {
        switch self {
        case .unreadable: return "Could not read this image"
        case .encodingFailed(let format): return "Could not encode as \(format)"
        case .missingWebPEncoder: return "WebP needs cwebp (brew install webp)"
        }
    }
}

enum ImageConverter {
    /// Converts an image file to the requested format and returns the output URL.
    static func convert(url: URL, to format: ImageOutputFormat) throws -> URL {
        guard let cgImage = loadCGImage(from: url) else { throw ImageConversionError.unreadable }
        let outputURL = uniqueOutputURL(for: url, format: format)

        switch format {
        case .webp:
            try encodeWebP(cgImage: cgImage, to: outputURL)
        case .pdf:
            try encodePDF(cgImage: cgImage, to: outputURL)
        case .jpg, .bmp, .gif, .png, .avif, .heic, .tiff:
            let sourceImage = (format == .jpg || format == .bmp) ? flatten(cgImage) : cgImage
            guard let type = format.typeIdentifier else { throw ImageConversionError.encodingFailed(format.rawValue) }
            guard let destination = CGImageDestinationCreateWithURL(outputURL as CFURL, type as CFString, 1, nil) else {
                throw ImageConversionError.encodingFailed(format.rawValue)
            }
            let options: CFDictionary?
            if format == .jpg || format == .avif || format == .heic {
                options = [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary
            } else {
                options = nil
            }
            CGImageDestinationAddImage(destination, sourceImage, options)
            guard CGImageDestinationFinalize(destination) else {
                throw ImageConversionError.encodingFailed(format.rawValue)
            }
        }
        return outputURL
    }

    private static func uniqueOutputURL(for url: URL, format: ImageOutputFormat) -> URL {
        let base = url.deletingPathExtension()
        let ext = format.fileExtension
        var candidate = base.appendingPathExtension(ext)
        let sameAsInput = candidate.standardizedFileURL == url.standardizedFileURL
        if sameAsInput || FileManager.default.fileExists(atPath: candidate.path) {
            let stem = base.lastPathComponent
            candidate = base.deletingLastPathComponent()
                .appendingPathComponent("\(stem)-converted")
                .appendingPathExtension(ext)
            var counter = 2
            while FileManager.default.fileExists(atPath: candidate.path) {
                candidate = base.deletingLastPathComponent()
                    .appendingPathComponent("\(stem)-converted-\(counter)")
                    .appendingPathExtension(ext)
                counter += 1
            }
        }
        return candidate
    }

    private static func loadCGImage(from url: URL) -> CGImage? {
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) {
            return image
        }
        // Fallback for formats ImageIO exposes via AppKit (PSD, older PDFs, icons…).
        guard let nsImage = NSImage(contentsOf: url) else { return nil }
        var rect = CGRect(origin: .zero, size: nsImage.size)
        return nsImage.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    private static func flatten(_ image: CGImage) -> CGImage {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return image }
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return image }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(rect)
        context.draw(image, in: rect)
        return context.makeImage() ?? image
    }

    private static func encodePDF(cgImage: CGImage, to url: URL) throws {
        var mediaBox = CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height)
        guard let consumer = CGDataConsumer(url: url as CFURL),
              let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw ImageConversionError.encodingFailed("PDF")
        }
        context.beginPDFPage(nil)
        context.draw(cgImage, in: mediaBox)
        context.endPDFPage()
        context.closePDF()
    }

    private static func encodeWebP(cgImage: CGImage, to url: URL) throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("End4MacConvert-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let tempPNG = tempDir.appendingPathComponent("source.png")
        guard let destination = CGImageDestinationCreateWithURL(tempPNG as CFURL, "public.png" as CFString, 1, nil) else {
            throw ImageConversionError.encodingFailed("WebP")
        }
        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else { throw ImageConversionError.encodingFailed("WebP") }

        if let encoder = findExecutable(names: ["cwebp"], extraPaths: ["/opt/homebrew/bin/cwebp", "/usr/local/bin/cwebp", "/opt/local/bin/cwebp"]) {
            try run(executable: encoder, arguments: [tempPNG.path, "-quiet", "-q", "90", "-o", url.path], format: "WebP")
            if FileManager.default.fileExists(atPath: url.path) { return }
        }
        if let ffmpeg = findExecutable(names: ["ffmpeg"], extraPaths: ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/opt/local/bin/ffmpeg"]) {
            try run(executable: ffmpeg, arguments: ["-y", "-loglevel", "error", "-i", tempPNG.path, "-c:v", "libwebp", "-quality", "90", url.path], format: "WebP")
            if FileManager.default.fileExists(atPath: url.path) { return }
        }
        throw ImageConversionError.missingWebPEncoder
    }

    private static func findExecutable(names: [String], extraPaths: [String]) -> String? {
        for path in extraPaths where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        let pathDirs = (ProcessInfo.processInfo.environment["PATH"] ?? "")
            .split(separator: ":")
            .map(String.init) + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        for name in names {
            for dir in pathDirs {
                let full = (dir as NSString).appendingPathComponent(name)
                if FileManager.default.isExecutableFile(atPath: full) { return full }
            }
        }
        return nil
    }

    private static func run(executable: String, arguments: [String], format: String) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw ImageConversionError.encodingFailed(format)
        }
    }
}
