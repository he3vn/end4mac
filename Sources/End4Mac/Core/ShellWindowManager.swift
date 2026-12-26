import AppKit
import SwiftUI

@MainActor
final class ShellWindowManager {
    static let shared = ShellWindowManager()

    private var widgetPanels: [DesktopWidgetID: NSPanel] = [:]
    private weak var mainScreen: NSScreen?
    private var widgetScale: CGFloat = 1
    private var toastPanel: NSPanel?
    private var barPanel: NSPanel?
    private var dockPanel: NSPanel?
    private var settingsPanel: NSPanel?
    private var statusItem: NSStatusItem?

    private var isPositioningPanels = false
    private var currentScale: CGFloat = 1

    private init() {}

    func start() {
        // End4Mac now ships its own built-in bar; StableBar is no longer needed.
        setupWidgetPanels()
        setupBarPanel()
        setupNotificationPanel()
        observeSettingsToggle()
        observeLayoutRequests()
    }

    // MARK: - Built-in bar

    private func setupBarPanel() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let barHeight: CGFloat = 44
        let barFrame = NSRect(
            x: screen.frame.minX,
            y: screen.frame.maxY - barHeight,
            width: screen.frame.width,
            height: barHeight
        )
        let panel = makePanel(frame: barFrame, level: NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1))
        // Show on every regular Desktop, but never float over a full-screen
        // app: the bar overlays only the desktop Spaces it belongs to.
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.contentView = NSHostingView(rootView: TopBarView().frame(width: screen.frame.width, height: barHeight))
        panel.orderFrontRegardless()
        barPanel = panel
        BarPopupController.shared.configure(barWindow: panel)
    }

    // MARK: - Desktop widgets (one free-moving panel per widget)

    private func setupWidgetPanels() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let widgetLevel = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 2)
        let scale = max(0.55, min(1.0, screen.frame.height / 1080.0))
        currentScale = scale
        widgetScale = scale
        mainScreen = screen

        for id in DesktopWidgetID.allCases {
            let size = CGSize(width: round(id.designSize.width * scale), height: round(id.designSize.height * scale))
            let origin = initialOrigin(for: id, size: size, screen: screen, scale: scale)
            let panel = makePanel(frame: NSRect(origin: origin, size: size), level: widgetLevel)
            // Widgets belong to the desktop too — hidden while an app is full screen.
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
            panel.isMovableByWindowBackground = false
            panel.contentView = NSHostingView(rootView: ScaledWidgetPanel(id: id, scale: scale))
            widgetPanels[id] = panel

            NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.widgetMoved(id) }
            }
        }

        applyWidgetState()
        observeWidgetState()
    }

    /// Top-left point (x, y from the top of the screen) of a widget: the saved
    /// position when there is one, otherwise its 1080p default scaled to this screen.
    private func initialOrigin(for id: DesktopWidgetID, size: CGSize, screen: NSScreen, scale: CGFloat) -> CGPoint {
        let defaultTopLeft = CGPoint(
            x: screen.frame.minX + id.defaultTopLeft.x * scale,
            y: screen.frame.minY + id.defaultTopLeft.y * scale
        )
        var topLeft = defaultTopLeft
        if let saved = UserDefaults.standard.dictionary(forKey: "end4mac.widget.\(id.rawValue)"),
           let x = saved["x"] as? Double, let top = saved["top"] as? Double {
            let clampedX = min(max(CGFloat(x), screen.frame.minX - size.width + 80), screen.frame.maxX - 80)
            let clampedTop = min(max(CGFloat(top), screen.frame.minY), screen.frame.maxY - 60)
            topLeft = CGPoint(x: clampedX, y: clampedTop)
        }
        return cocoaOrigin(topLeft: topLeft, size: size, screen: screen)
    }

    private func cocoaOrigin(topLeft: CGPoint, size: CGSize, screen: NSScreen) -> CGPoint {
        CGPoint(x: topLeft.x, y: screen.frame.maxY - topLeft.y - size.height)
    }

    private func applyWidgetState() {
        let state = ShellState.shared
        for id in DesktopWidgetID.allCases {
            guard let panel = widgetPanels[id] else { continue }
            if state.enabledWidgets.contains(id.widgetKind) {
                panel.isMovableByWindowBackground = false
                panel.orderFrontRegardless()
            } else {
                panel.orderOut(nil)
            }
        }
    }

    /// Watches the enabled widget set and Free/Lock mode, updating the panels.
    private func observeWidgetState() {
        withObservationTracking {
            _ = ShellState.shared.enabledWidgets
            _ = ShellState.shared.lockWidgetPositions
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.applyWidgetState()
                self?.observeWidgetState()
            }
        }
    }

    private func widgetMoved(_ id: DesktopWidgetID) {
        guard !isPositioningPanels, let panel = widgetPanels[id], let screen = mainScreen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        // Leave widgets reachable even after a resolution change.
        var frame = panel.frame
        let minX = screen.frame.minX - frame.width + 80
        let maxX = screen.frame.maxX - 80
        let minY = screen.frame.minY
        let maxY = screen.frame.maxY - 60
        if frame.minX < minX || frame.minX > maxX || frame.minY < minY || frame.minY > maxY {
            frame.origin.x = min(max(frame.minX, minX), maxX)
            frame.origin.y = min(max(frame.minY, minY), maxY)
            isPositioningPanels = true
            panel.setFrameOrigin(frame.origin)
            isPositioningPanels = false
        }
        let top = screen.frame.maxY - panel.frame.maxY
        UserDefaults.standard.set(["x": Double(panel.frame.minX), "top": Double(top)], forKey: "end4mac.widget.\(id.rawValue)")
    }

    private func resetWidgetPositions() {
        guard let screen = mainScreen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        isPositioningPanels = true
        for id in DesktopWidgetID.allCases {
            guard let panel = widgetPanels[id] else { continue }
            let size = panel.frame.size
            let defaultTopLeft = CGPoint(x: screen.frame.minX + id.defaultTopLeft.x * currentScale, y: screen.frame.minY + id.defaultTopLeft.y * currentScale)
            panel.setFrameOrigin(cocoaOrigin(topLeft: defaultTopLeft, size: size, screen: screen))
            UserDefaults.standard.removeObject(forKey: "end4mac.widget.\(id.rawValue)")
        }
        UserDefaults.standard.removeObject(forKey: "end4mac.panel.left")
        UserDefaults.standard.removeObject(forKey: "end4mac.panel.right")
        isPositioningPanels = false
    }

    private func observeLayoutRequests() {
        NotificationCenter.default.addObserver(forName: .resetWidgetPositions, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.resetWidgetPositions() }
        }
    }

    // MARK: - Notifications

    private func setupNotificationPanel() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let cardWidth: CGFloat = 330
        let cardHeight: CGFloat = 64
        let frame = NSRect(
            x: screen.frame.maxX - 24 - cardWidth,
            y: screen.frame.maxY - 44 - 10 - cardHeight,
            width: cardWidth,
            height: cardHeight
        )
        let panel = makePanel(frame: frame, level: NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue + 1))
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.ignoresMouseEvents = false
        panel.contentView = NSHostingView(rootView: ToastOverlayView())
        toastPanel = panel
    }

    /// Called by ShellState whenever a notification card is posted/dismissed.
    func showToastPanel() {
        toastPanel?.orderFrontRegardless()
    }

    func hideToastPanel() {
        toastPanel?.orderOut(nil)
    }

    // MARK: - Settings

    func showSettingsPanel() {
        if settingsPanel == nil {
            guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
            let size = NSSize(width: 980, height: 600)
            let frame = NSRect(
                x: screen.frame.midX - size.width / 2,
                y: screen.frame.midY - size.height / 2,
                width: size.width,
                height: size.height
            )
            let panel = SettingsPanel(
                contentRect: frame,
                styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless, .closable],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.isMovableByWindowBackground = true
            panel.becomesKeyOnlyIfNeeded = false
            panel.hidesOnDeactivate = false
            panel.level = .floating
            panel.contentView = NSHostingView(rootView: SettingsHubView())
            settingsPanel = panel
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsPanel?.makeKeyAndOrderFront(nil)
        settingsPanel?.makeKey()
    }

    private func observeSettingsToggle() {
        withObservationTracking {
            _ = ShellState.shared.showSettingsWindow
        } onChange: { [weak self] in
            Task { @MainActor in
                if ShellState.shared.showSettingsWindow {
                    self?.showSettingsPanel()
                } else {
                    self?.settingsPanel?.orderOut(nil)
                }
                self?.observeSettingsToggle()
            }
        }
    }

    private func makePanel(frame: NSRect, level: NSWindow.Level) -> NSPanel {
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.acceptsMouseMovedEvents = true
        panel.level = level
        return panel
    }
}

/// Borderless settings window that is allowed to become key/main so SwiftUI
/// TextFields inside it receive keyboard input.
private final class SettingsPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
