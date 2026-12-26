import AppKit
import SwiftUI

/// Plays the oval-open wallpaper transition (expanding ellipse from center)
/// over the desktop layer while macOS updates the real desktop wallpaper
/// underneath, then removes itself cleanly with zero double-flash.
@MainActor
final class WallpaperRevealController {
    static let shared = WallpaperRevealController()

    private var panel: NSPanel?
    private var generation: Int = 0

    private init() {}

    func reveal(newPath: String, oldPath: String?, applyDesktopImage: @escaping @MainActor () -> Void) {
        guard FileManager.default.fileExists(atPath: newPath),
              let newImage = NSImage(contentsOfFile: newPath) else {
            applyDesktopImage()
            return
        }
        guard oldPath != newPath else {
            applyDesktopImage()
            return
        }
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            applyDesktopImage()
            return
        }

        let oldImage: NSImage? = {
            if let oldPath, FileManager.default.fileExists(atPath: oldPath) {
                return NSImage(contentsOfFile: oldPath)
            }
            return nil
        }()

        generation += 1
        let currentGen = generation

        panel?.orderOut(nil)
        panel = nil

        let level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        let window = NSPanel(
            contentRect: screen.frame,
            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.level = level
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]

        let model = WallpaperRevealModel(oldImage: oldImage, newImage: newImage)
        window.contentView = NSHostingView(rootView: WallpaperOvalRevealView(model: model))
        window.orderFrontRegardless()
        panel = window

        // Step 1: let the oldImage frame paint on screen, then swap the real
        // macOS desktop wallpaper silently behind it before starting the oval.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(35))
            guard self.generation == currentGen else { return }
            applyDesktopImage()

            try? await Task.sleep(for: .milliseconds(25))
            guard self.generation == currentGen else { return }
            withAnimation(.timingCurve(0.25, 0.9, 0.35, 1.0, duration: 0.62)) {
                model.scale = 1.0
            }

            // Once the oval finishes expanding, drop oldImage and the mask so
            // newImage covers the desktop edge-to-edge cleanly.
            try? await Task.sleep(for: .milliseconds(640))
            guard self.generation == currentGen else { return }
            model.revealComplete = true

            // Wait for macOS's WallpaperAgent to finish committing the new
            // wallpaper texture before removing the overlay so the old desktop
            // wallpaper can never flash back through.
            let targetStdPath = URL(fileURLWithPath: newPath).standardizedFileURL.path
            var waited = 0
            while waited < 1500 {
                let current = NSWorkspace.shared.desktopImageURL(for: screen)?.standardizedFileURL.path
                if current == targetStdPath { break }
                try? await Task.sleep(for: .milliseconds(60))
                guard self.generation == currentGen else { return }
                waited += 60
            }
            // Extra settle buffer for WallpaperAgent's async GPU swap.
            try? await Task.sleep(for: .milliseconds(500))
            guard self.generation == currentGen else { return }

            withAnimation(.easeOut(duration: 0.14)) {
                model.overlayOpacity = 0.0
            }

            try? await Task.sleep(for: .milliseconds(160))
            guard self.generation == currentGen else { return }
            window.orderOut(nil)
            window.contentView = nil
            self.panel = nil
        }
    }
}

@MainActor
@Observable
private final class WallpaperRevealModel {
    let oldImage: NSImage?
    let newImage: NSImage
    var scale: CGFloat = 0.001
    var revealComplete: Bool = false
    var overlayOpacity: Double = 1.0

    init(oldImage: NSImage?, newImage: NSImage) {
        self.oldImage = oldImage
        self.newImage = newImage
    }
}

private struct WallpaperOvalRevealView: View {
    var model: WallpaperRevealModel

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if !model.revealComplete, let oldImage = model.oldImage {
                    Image(nsImage: oldImage)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }
                if model.revealComplete {
                    Image(nsImage: model.newImage)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                } else {
                    Image(nsImage: model.newImage)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .mask(
                            Ellipse()
                                .frame(
                                    width: geo.size.width * 1.44 * model.scale,
                                    height: geo.size.height * 1.44 * model.scale
                                )
                                .position(x: geo.size.width / 2, y: geo.size.height / 2)
                        )
                }
            }
            .opacity(model.overlayOpacity)
        }
        .ignoresSafeArea()
    }
}
