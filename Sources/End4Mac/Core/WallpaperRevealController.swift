import AppKit
import SwiftUI

/// Plays the oval-open wallpaper transition (expanding ellipse from center)
/// over the desktop layer while macOS updates the real desktop wallpaper
/// underneath, then tears itself down so zero idle RAM is kept.
@MainActor
final class WallpaperRevealController {
    static let shared = WallpaperRevealController()

    private var panel: NSPanel?
    private var generation: Int = 0

    private init() {}

    func reveal(newPath: String, oldPath: String?) {
        guard FileManager.default.fileExists(atPath: newPath),
              let newImage = NSImage(contentsOfFile: newPath) else { return }
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }

        let oldImage: NSImage? = {
            if let oldPath, oldPath != newPath, FileManager.default.fileExists(atPath: oldPath) {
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

        let view = WallpaperOvalRevealView(oldImage: oldImage, newImage: newImage)
        window.contentView = NSHostingView(rootView: view)
        window.orderFrontRegardless()
        panel = window

        // Tear down cleanly after the oval expansion finishes so the real
        // macOS desktop wallpaper sits underneath with zero memory overhead.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1050))
            guard self.generation == currentGen else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
                window.animator().alphaValue = 0
            }, completionHandler: {
                Task { @MainActor in
                    guard self.generation == currentGen else { return }
                    window.orderOut(nil)
                    self.panel = nil
                }
            })
        }
    }
}

private struct WallpaperOvalRevealView: View {
    let oldImage: NSImage?
    let newImage: NSImage

    @State private var scale: CGFloat = 0.01
    @State private var opacity: Double = 1.0

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let oldImage {
                    Image(nsImage: oldImage)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                }
                Image(nsImage: newImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .mask(
                        Ellipse()
                            .frame(
                                width: geo.size.width * 1.45 * scale,
                                height: geo.size.height * 1.45 * scale
                            )
                            .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    )
            }
            .opacity(opacity)
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.88)) {
                scale = 1.0
            }
        }
    }
}
