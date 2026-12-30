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
    private var cornerPanel: NSPanel?
    private var screenObservers: [NSObjectProtocol] = []

    private var isPositioningPanels = false
    private var currentScale: CGFloat = 1

    private init() {}

    func start() {
        // End4Mac now ships its own built-in bar; StableBar is no longer needed.
        setupWidgetPanels()
        setupBarPanel()
        setupScreenCornerOverlay()
        setupNotificationPanel()
        observeSettingsToggle()
        observeLayoutRequests()
        observeBarAndScreen()
    }

    // MARK: - Built-in bar

    private func setupBarPanel() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let barFrame = barFrame(for: screen)
        // The bar lives on the desktop background layer with the widgets:
        // behind every app window (never floating on top of them), but above
        // the wallpaper, on every regular Desktop Space.
        let panel = makePanel(frame: barFrame, level: NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 2))
        // Never float over a full-screen app: the bar overlays only the
        // desktop Spaces it belongs to.
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.contentView = NSHostingView(rootView: TopBarView())
        panel.orderFrontRegardless()
        barPanel = panel
        BarPopupController.shared.configure(barWindow: panel)
    }

    /// Frame of the built-in bar: top of the screen by default, bottom when
    /// the person picks Bottom in Settings → Quick → Bar & Screen.
    private func barFrame(for screen: NSScreen) -> NSRect {
        let height: CGFloat = 44
        let state = ShellState.shared
        let atBottom = state.barPosition == .bottom
        let y: CGFloat
        if atBottom {
            // Preset 3's bottom bar floats just above the Dock so both stay
            // visible (frame_010 raised to leave room for the Dock).
            let dockInset = max(0, screen.visibleFrame.minY - screen.frame.minY)
            y = screen.frame.minY + (state.glassStyleEnabled ? dockInset + 8 : 0)
        } else {
            y = screen.frame.maxY - height
        }
        return NSRect(x: screen.frame.minX, y: y, width: screen.frame.width, height: height)
    }

    private func repositionBar() {
        guard let panel = barPanel, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        panel.setFrame(barFrame(for: screen), display: true)
    }

    // MARK: - Rounded screen corners

    private func setupScreenCornerOverlay() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let panel = NSPanel(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        panel.contentView = ScreenCornerMaskView(frame: NSRect(origin: .zero, size: screen.frame.size))
        cornerPanel = panel
        refreshScreenCorners()
    }

    /// Black corner masks drawn over the four screen corners, shown according
    /// to Settings → Quick → Screen round corner (No / Yes / When not fullscreen).
    private func refreshScreenCorners() {
        guard let panel = cornerPanel else { return }
        let mode = ShellState.shared.screenRoundCorner
        let screen = mainScreen ?? NSScreen.main ?? NSScreen.screens.first
        let visible: Bool
        switch mode {
        case .no: visible = false
        case .yes: visible = true
        case .whenNotFullscreen: visible = !hasFullscreenWindow()
        }
        guard visible else {
            panel.orderOut(nil)
            return
        }
        if let screen {
            panel.setFrame(screen.frame, display: false)
            panel.contentView?.frame = NSRect(origin: .zero, size: screen.frame.size)
        }
        panel.orderFrontRegardless()
    }

    private func hasFullscreenWindow() -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
              let screen = mainScreen ?? NSScreen.main ?? NSScreen.screens.first else { return false }
        let myPID = ProcessInfo.processInfo.processIdentifier
        let screenW = screen.frame.width
        let screenH = screen.frame.height
        for info in list {
            guard let owner = info[kCGWindowOwnerPID as String] as? Int32, owner != myPID,
                  let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let bounds = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let w = bounds["Width"], let h = bounds["Height"] else { continue }
            if w >= screenW - 2 && h >= screenH - 2 { return true }
        }
        return false
    }

    private func observeBarAndScreen() {
        observeBarPosition()
        observeScreenCornerSetting()
        let center = NotificationCenter.default
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            screenObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshScreenCorners() }
            })
        }
        screenObservers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.repositionBar()
                self?.refreshScreenCorners()
            }
        })
    }

    private func observeBarPosition() {
        withObservationTracking {
            _ = ShellState.shared.barPosition
            _ = ShellState.shared.glassStyleEnabled
            _ = ShellState.shared.roseStyleEnabled
        } onChange: { [weak self] in
            Task { @MainActor in
                BarPopupController.shared.dismiss(animated: false)
                self?.repositionBar()
                self?.observeBarPosition()
            }
        }
    }

    private func observeScreenCornerSetting() {
        withObservationTracking {
            _ = ShellState.shared.screenRoundCorner
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.refreshScreenCorners()
                self?.observeScreenCornerSetting()
            }
        }
    }

    // MARK: - Desktop widgets (one free-moving panel per widget)

    private func setupWidgetPanels() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        // Widgets live on the desktop background layer, behind every app
        // window, like the wallpaper itself.
        let widgetLevel = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue - 2)
        let scale = max(0.55, min(1.0, screen.frame.height / 1080.0))
        currentScale = scale
        widgetScale = scale
        mainScreen = screen

        for id in DesktopWidgetID.allCases {
            let designSize = currentDesignSize(for: id)
            let size = CGSize(width: round(designSize.width * scale), height: round(designSize.height * scale))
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

    private func currentDesignSize(for id: DesktopWidgetID) -> CGSize {
        ShellState.shared.activeDesignSize(for: id)
    }

    private func applyWidgetState(animated: Bool = false) {
        let state = ShellState.shared
        for id in DesktopWidgetID.allCases {
            guard let panel = widgetPanels[id] else { continue }
            let enabled = state.enabledWidgets.contains(id.widgetKind)
            if enabled {
                panel.isMovableByWindowBackground = false
                if animated && !panel.isVisible {
                    panel.alphaValue = 0
                    panel.orderFrontRegardless()
                    NSAnimationContext.runAnimationGroup { ctx in
                        ctx.duration = 0.42
                        ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                        panel.animator().alphaValue = 1
                    }
                } else {
                    panel.alphaValue = 1
                    panel.orderFrontRegardless()
                }
            } else {
                if animated && panel.isVisible {
                    NSAnimationContext.runAnimationGroup({ ctx in
                        ctx.duration = 0.24
                        panel.animator().alphaValue = 0
                    }, completionHandler: {
                        Task { @MainActor in panel.orderOut(nil); panel.alphaValue = 1 }
                    })
                } else {
                    panel.orderOut(nil)
                }
            }
        }
    }

    private func animateWidgetsToSavedPositions() {
        guard let screen = mainScreen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        isPositioningPanels = true
        applyWidgetState(animated: true)

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.55
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            for id in DesktopWidgetID.allCases {
                guard let panel = widgetPanels[id] else { continue }
                let designSize = currentDesignSize(for: id)
                let size = CGSize(width: round(designSize.width * currentScale), height: round(designSize.height * currentScale))
                let origin = initialOrigin(for: id, size: size, screen: screen, scale: currentScale)
                panel.animator().setFrame(NSRect(origin: origin, size: size), display: true)
            }
        }, completionHandler: {
            Task { @MainActor in
                self.isPositioningPanels = false
            }
        })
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
        let state = ShellState.shared
        let presetPositions: [String: [Double]]? = state.roseStyleEnabled
            ? ShellState.preset4Positions()
            : (state.glassStyleEnabled
               ? ShellState.preset3Positions()
               : (state.activePresetID == "preset_2" ? ShellState.preset2Positions() : nil))
        isPositioningPanels = true
        for id in DesktopWidgetID.allCases {
            guard let panel = widgetPanels[id] else { continue }
            let size = currentDesignSize(for: id)
            let scaled = CGSize(width: round(size.width * currentScale), height: round(size.height * currentScale))
            var topLeft: CGPoint
            if let coords = presetPositions?[id.rawValue], coords.count == 2 {
                topLeft = CGPoint(
                    x: screen.frame.minX + coords[0] * Double(currentScale),
                    y: screen.frame.minY + coords[1] * Double(currentScale)
                )
                UserDefaults.standard.set(["x": Double(topLeft.x), "top": Double(topLeft.y)], forKey: "end4mac.widget.\(id.rawValue)")
            } else {
                topLeft = CGPoint(
                    x: screen.frame.minX + id.defaultTopLeft.x * currentScale,
                    y: screen.frame.minY + id.defaultTopLeft.y * currentScale
                )
                UserDefaults.standard.removeObject(forKey: "end4mac.widget.\(id.rawValue)")
            }
            panel.setFrame(NSRect(origin: cocoaOrigin(topLeft: topLeft, size: scaled, screen: screen), size: scaled), display: true)
        }
        UserDefaults.standard.removeObject(forKey: "end4mac.panel.left")
        UserDefaults.standard.removeObject(forKey: "end4mac.panel.right")
        isPositioningPanels = false
    }

    private func observeLayoutRequests() {
        NotificationCenter.default.addObserver(forName: .resetWidgetPositions, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.resetWidgetPositions() }
        }
        NotificationCenter.default.addObserver(forName: .animateWidgetPositions, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.animateWidgetsToSavedPositions() }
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

/// Draws black outside a rounded rectangle, leaving the screen's rounded
/// corners visible as black cut-outs on top of everything.
private final class ScreenCornerMaskView: NSView {
    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let radius: CGFloat = 16
        let path = NSBezierPath(rect: bounds)
        path.append(NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius))
        path.windingRule = .evenOdd
        NSColor.black.setFill()
        path.fill()
    }
}

/// Borderless settings window that is allowed to become key/main so SwiftUI
/// TextFields inside it receive keyboard input.
private final class SettingsPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
