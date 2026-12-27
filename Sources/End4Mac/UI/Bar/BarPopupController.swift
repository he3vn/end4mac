import AppKit
import SwiftUI

/// The dropdowns the built-in bar can show. Each one opens as a borderless,
/// arrow-less dark panel hanging directly below its bar widget, the way
/// StableBar popups do.
enum BarPopupKind: String, CaseIterable, Identifiable {
    case battery
    case sound
    case quickToggles
    case weather
    case notifications
    case media
    case clock

    var id: String { rawValue }

    /// Popup width, matching StableBar's own popup definitions:
    /// essentials battery/clock 320, sound 340, quick toggles 360,
    /// now playing 330.
    var width: CGFloat {
        switch self {
        case .battery: return 320
        case .sound: return 340
        case .quickToggles: return 360
        case .weather: return 320
        case .notifications: return 360
        case .media: return 330
        case .clock: return 320
        }
    }

    /// Fallback height used when AppKit can't measure the SwiftUI content.
    var fallbackHeight: CGFloat {
        switch self {
        case .battery: return 250
        case .sound: return 320
        case .quickToggles: return 340
        case .weather: return 260
        case .notifications: return 220
        case .media: return 300
        case .clock: return 400
        }
    }
}

/// Borderless panel that is allowed to become the key window, so text fields
/// inside popups (the Wi‑Fi password) actually receive typed keys.
private final class BarPopupPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Hosts the bar's dropdowns in their own floating panel, positioned under the
/// bar widget that opened them. Clicking outside, pressing Escape or switching
/// apps closes the active dropdown.
@MainActor
final class BarPopupController {
    static let shared = BarPopupController()

    private(set) var currentKind: BarPopupKind?
    private var panel: NSPanel?
    private var anchors: [BarPopupKind: CGRect] = [:]
    private weak var barWindow: NSWindow?
    private var barFrameProvider: (() -> NSRect?)?

    private var globalClickMonitor: Any?
    private var localClickMonitor: Any?
    private var keyMonitor: Any?
    private var appSwitchObserver: NSObjectProtocol?
    private var isDismissing = false

    private let gapBelowBar: CGFloat = 6
    private let screenMargin: CGFloat = 12

    private init() {}

    func configure(barWindow: NSWindow?) {
        self.barWindow = barWindow
    }

    func updateAnchors(_ raw: [String: CGRect]) {
        var updated: [BarPopupKind: CGRect] = [:]
        for (key, rect) in raw {
            if let kind = BarPopupKind(rawValue: key) {
                updated[kind] = rect
            }
        }
        anchors = updated
    }

    func anchorMidX(for kind: BarPopupKind) -> CGFloat? {
        anchors[kind]?.midX
    }

    func isShowing(_ kind: BarPopupKind) -> Bool {
        currentKind == kind
    }

    func toggle(_ kind: BarPopupKind) {
        if currentKind == kind {
            dismiss()
        } else {
            show(kind)
        }
    }

    func show(_ kind: BarPopupKind) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        closePanelImmediately()
        removeMonitors()

        let width = kind.width
        let root = BarPopupHost(kind: kind)
        let hosting = NSHostingView(rootView: root)
        hosting.frame = NSRect(x: 0, y: 0, width: width, height: kind.fallbackHeight)

        let panel = BarPopupPanel(
            contentRect: NSRect(x: 0, y: 0, width: width, height: kind.fallbackHeight),
            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.acceptsMouseMovedEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.contentView = hosting

        hosting.layoutSubtreeIfNeeded()
        let measured = hosting.fittingSize.height
        let height = measured >= 48 ? measured : kind.fallbackHeight
        let finalFrame = frameForPopup(kind: kind, width: width, height: height, screen: screen)

        panel.setFrame(finalFrame, display: true)
        self.panel = panel
        self.currentKind = kind

        // Fade + short slide in, like StableBar's popup transition.
        panel.alphaValue = 0
        var start = finalFrame
        start.origin.y += 7
        panel.setFrame(start, display: false)
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(finalFrame, display: true)
        }

        installMonitors(for: panel)
    }

    func dismiss(animated: Bool = true) {
        guard let panel, currentKind != nil else { return }
        removeMonitors()
        currentKind = nil
        self.panel = nil
        if !animated {
            panel.orderOut(nil)
            return
        }
        isDismissing = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.12
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        }, completionHandler: {
            Task { @MainActor in
                panel.orderOut(nil)
                self.isDismissing = false
            }
        })
    }

    /// Make the popup the key window and bring End4Mac forward so a text field
    /// inside it (Wi‑Fi password) can be typed into right away.
    func focusForTyping() {
        guard let panel else { return }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    /// Re-measure and reposition the open popup after its content changes size.
    func refreshLayout() {
        guard let panel, let kind = currentKind,
              let hosting = panel.contentView as? NSHostingView<BarPopupHost>,
              let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        hosting.layoutSubtreeIfNeeded()
        let measured = hosting.fittingSize.height
        guard measured >= 48 else { return }
        let frame = frameForPopup(kind: kind, width: kind.width, height: measured, screen: screen)
        guard abs(frame.height - panel.frame.height) > 0.5 || abs(frame.origin.x - panel.frame.origin.x) > 0.5 else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(frame, display: true)
        }
    }

    // MARK: - Geometry

    private func frameForPopup(kind: BarPopupKind, width: CGFloat, height: CGFloat, screen: NSScreen) -> NSRect {
        let barFrame = barWindow?.frame ?? barFrameProvider?() ?? NSRect(
            x: screen.frame.minX,
            y: screen.frame.maxY - 44,
            width: screen.frame.width,
            height: 44
        )
        let anchorMid: CGFloat
        if let saved = anchors[kind] {
            anchorMid = barFrame.minX + saved.midX
        } else {
            anchorMid = barFrame.minX + fallbackAnchorRatio(kind) * barFrame.width
        }
        var x = anchorMid - width / 2
        x = max(screen.frame.minX + screenMargin, min(x, screen.frame.maxX - screenMargin - width))
        // Popups hang below a top bar and open above a bottom bar.
        let barAtBottom = barFrame.midY < screen.frame.midY
        let y = barAtBottom
            ? barFrame.maxY + gapBelowBar
            : barFrame.minY - gapBelowBar - height
        return NSRect(x: x, y: y, width: width, height: height)
    }

    private func fallbackAnchorRatio(_ kind: BarPopupKind) -> CGFloat {
        switch kind {
        case .battery: return 0.03
        case .sound: return 0.06
        case .quickToggles: return 0.085
        case .weather: return 0.42
        case .notifications: return 0.12
        case .media: return 0.93
        case .clock: return 0.56
        }
    }

    // MARK: - Dismissal

    private func installMonitors(for panel: NSPanel) {
        // Developer hook: keep the popup open for automated screenshots even
        // while other apps are being clicked.
        if CommandLine.arguments.contains("--test-keep-popup") { return }
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                // Keep the popup open while a Wi‑Fi join is in flight: the
                // system keychain or location prompt takes the click, and the
                // popup must still show the result (or the password field).
                guard QuickSystem.shared.connectingWiFiSSID == nil else { return }
                self?.dismiss()
            }
        }
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            let window = event.window
            Task { @MainActor in
                guard let self, let panel = self.panel else { return }
                if window !== panel && window !== self.barWindow {
                    self.dismiss()
                }
            }
            return event
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 { // Escape
                Task { @MainActor in self?.dismiss() }
                return nil
            }
            return event
        }
        appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            // Activating End4Mac itself (to type in a popup text field) must
            // not dismiss the popup; only switching to another app does.
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.processIdentifier == ProcessInfo.processInfo.processIdentifier { return }
            Task { @MainActor in self?.dismiss() }
        }
    }

    private func removeMonitors() {
        if let globalClickMonitor { NSEvent.removeMonitor(globalClickMonitor) }
        if let localClickMonitor { NSEvent.removeMonitor(localClickMonitor) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let appSwitchObserver { NSWorkspace.shared.notificationCenter.removeObserver(appSwitchObserver) }
        globalClickMonitor = nil
        localClickMonitor = nil
        keyMonitor = nil
        appSwitchObserver = nil
    }

    private func closePanelImmediately() {
        removeMonitors()
        panel?.orderOut(nil)
        panel = nil
        currentKind = nil
    }
}

/// Root SwiftUI view hosted inside the popup panel.
struct BarPopupHost: View {
    let kind: BarPopupKind

    var body: some View {
        BarPopupContent(kind: kind)
    }
}

/// Captures the bar-widget frames so popups can anchor under their widget.
struct BarPopupAnchorKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

extension View {
    /// Reports this view's frame inside the bar's named coordinate space.
    func barPopupAnchor(_ kind: BarPopupKind) -> some View {
        background(
            GeometryReader { proxy in
                Color.clear.preference(
                    key: BarPopupAnchorKey.self,
                    value: [kind.rawValue: proxy.frame(in: .named("end4mac.bar"))]
                )
            }
        )
    }
}
