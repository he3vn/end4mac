import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Hosts the floating Desktop Menu (`DesktopMenu.qml` recreation) with its
/// wallpaper carousel, Wallpaper & style, Widgets submenu, and Settings rows.
@MainActor
final class DesktopMenuController {
    static let shared = DesktopMenuController()

    private var panel: NSPanel?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var keyMonitor: Any?

    private(set) var isOpen: Bool = false

    private init() {}

    func toggle(at screenPoint: CGPoint? = nil) {
        if isOpen {
            dismiss()
        } else {
            show(at: screenPoint)
        }
    }

    func show(at screenPoint: CGPoint? = nil) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        dismiss(animated: false)

        let totalWidth: CGFloat = 606
        let totalHeight: CGFloat = 460
        let root = DesktopMenuRootView { [weak self] in
            self?.dismiss()
        }
        let hosting = NSHostingView(rootView: root)
        hosting.frame = NSRect(x: 0, y: 0, width: totalWidth, height: totalHeight)

        let anchor = screenPoint ?? CGPoint(x: screen.frame.midX - 150, y: screen.frame.maxY - 64)
        var x = anchor.x - 160
        var y = anchor.y - totalHeight + 24
        x = max(screen.frame.minX + 12, min(x, screen.frame.maxX - totalWidth - 12))
        y = max(screen.frame.minY + 12, min(y, screen.frame.maxY - 52 - totalHeight))

        let panel = NSPanel(
            contentRect: NSRect(x: x, y: y, width: totalWidth, height: totalHeight),
            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.contentView = hosting

        panel.alphaValue = 0
        panel.orderFrontRegardless()
        self.panel = panel
        self.isOpen = true

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        installMonitors(for: panel)
    }

    func dismiss(animated: Bool = true) {
        removeMonitors()
        isOpen = false
        guard let panel else { return }
        self.panel = nil
        if !animated {
            panel.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0
        }, completionHandler: {
            Task { @MainActor in panel.orderOut(nil) }
        })
    }

    private func installMonitors(for panel: NSPanel) {
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.dismiss() }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            let w = event.window
            Task { @MainActor in
                guard let self, let panel = self.panel else { return }
                if w !== panel { self.dismiss() }
            }
            return event
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 {
                Task { @MainActor in self?.dismiss() }
                return nil
            }
            return event
        }
    }

    private func removeMonitors() {
        if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        globalMonitor = nil
        localMonitor = nil
        keyMonitor = nil
    }
}

private struct DesktopMenuRootView: View {
    @Bindable var state = ShellState.shared
    let onDismiss: () -> Void
    @State private var showWidgetsSubmenu = false
    @State private var appeared = false

    private var wallpaperItems: [String] {
        var paths: [String] = []
        if let current = state.effectiveWallpaperPath, FileManager.default.fileExists(atPath: current) {
            paths.append(current)
        }
        for p in state.recentWallpapers where !paths.contains(p) && FileManager.default.fileExists(atPath: p) {
            paths.append(p)
        }
        for preset in state.presets {
            if let wp = preset.wallpaperPath, !paths.contains(wp), FileManager.default.fileExists(atPath: wp) {
                paths.append(wp)
            }
        }
        return Array(paths.prefix(6))
    }

    var body: some View {
        let theme = state.theme
        HStack(alignment: .top, spacing: 8) {
            mainMenuCard(theme: theme)
                .scaleEffect(appeared ? 1.0 : 0.88, anchor: .top)
                .opacity(appeared ? 1.0 : 0.0)

            if showWidgetsSubmenu {
                widgetsSubmenu(theme: theme)
                    .transition(.scale(scale: 0.92, anchor: .topLeading).combined(with: .opacity))
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                appeared = true
            }
        }
    }

    private func mainMenuCard(theme: MaterialTheme) -> some View {
        VStack(spacing: 4) {
            // Top wallpaper carousel card
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(wallpaperItems, id: \.self) { path in
                        let isActive = path == state.effectiveWallpaperPath
                        Button {
                            state.setWallpaper(url: URL(fileURLWithPath: path), updateSeed: true, animate: true)
                            onDismiss()
                        } label: {
                            ZStack {
                                if let img = NSImage(contentsOfFile: path) {
                                    Image(nsImage: img)
                                        .resizable()
                                        .interpolation(.medium)
                                        .scaledToFill()
                                } else {
                                    theme.surfaceContainerHigh
                                }
                                if isActive {
                                    Circle()
                                        .fill(theme.primary)
                                        .frame(width: 26, height: 26)
                                        .overlay(
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 11, weight: .bold))
                                                .foregroundStyle(theme.onPrimary)
                                        )
                                }
                            }
                            .frame(width: 118, height: 106)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        pickWallpaper()
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "plus")
                                .font(.system(size: 18, weight: .semibold))
                            Text("Choose…")
                                .font(.system(size: 10.5, weight: .medium))
                        }
                        .foregroundStyle(theme.onSurface)
                        .frame(width: 82, height: 106)
                        .background(theme.surfaceContainerHigh)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(8)
            }
            .frame(height: 122)
            .background(
                ZStack {
                    VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                    Color(red: 0.13, green: 0.11, blue: 0.10).opacity(0.88)
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8))

            // Grouped pill rows matching DesktopMenu.qml
            VStack(spacing: 2) {
                menuRow(
                    icon: "paintpalette",
                    title: "Wallpaper & style",
                    isFirst: true,
                    isLast: false,
                    theme: theme
                ) {
                    onDismiss()
                    state.selectedSettingsTab = .quick
                    state.showSettingsWindow = true
                }

                menuRow(
                    icon: "square.grid.2x2",
                    title: "Widgets",
                    isFirst: false,
                    isLast: false,
                    isHighlighted: showWidgetsSubmenu,
                    theme: theme
                ) {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.84)) {
                        showWidgetsSubmenu.toggle()
                    }
                }
                .onHover { inside in
                    if inside {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.84)) {
                            showWidgetsSubmenu = true
                        }
                    }
                }

                menuRow(
                    icon: "gearshape",
                    title: "Settings",
                    isFirst: false,
                    isLast: true,
                    theme: theme
                ) {
                    onDismiss()
                    state.showSettingsWindow = true
                }
            }
        }
        .padding(8)
        .frame(width: 332)
        .background(
            ZStack {
                VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                Color(red: 0.11, green: 0.10, blue: 0.09).opacity(0.92)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.36), radius: 18, y: 8)
    }

    private func menuRow(
        icon: String,
        title: String,
        isFirst: Bool,
        isLast: Bool,
        isHighlighted: Bool = false,
        theme: MaterialTheme,
        action: @escaping () -> Void
    ) -> some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: isFirst ? 16 : 6,
            bottomLeadingRadius: isLast ? 16 : 6,
            bottomTrailingRadius: isLast ? 16 : 6,
            topTrailingRadius: isFirst ? 16 : 6,
            style: .continuous
        )
        return Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 13.5, weight: .medium))
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5, weight: .semibold))
                    .opacity(0.45)
            }
            .foregroundStyle(theme.onSurface)
            .padding(.horizontal, 14)
            .frame(height: 46)
            .background(isHighlighted ? Color.white.opacity(0.14) : Color.white.opacity(0.06))
            .clipShape(shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
    }

    private func widgetsSubmenu(theme: MaterialTheme) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(isOn: $state.lockWidgetPositions) {
                Label("Lock widget positions", systemImage: "lock")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(theme.onSurface)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)

            Divider().opacity(0.18).padding(.vertical, 2)

            widgetSwitch("Weather", icon: "sun.max", kind: .weather, theme: theme)
            widgetSwitch("Clock", icon: "clock", kind: .clock, theme: theme)
            widgetSwitch("Media", icon: "music.note", kind: .media, theme: theme)
            widgetSwitch("Image Converter", icon: "photo.badge.arrow.down", kind: .imageConverter, theme: theme)
            resourcesSwitch(theme: theme)
            widgetSwitch("Calendar", icon: "calendar", kind: .calendar, theme: theme)
            widgetSwitch("World Clock", icon: "globe", kind: .worldClock, theme: theme)
            widgetSwitch("User Card", icon: "person.crop.circle", kind: .userCard, theme: theme)
            widgetSwitch("Avatar", icon: "person.crop.square", kind: .avatar, theme: theme)
        }
        .padding(12)
        .frame(width: 264)
        .background(
            ZStack {
                VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                Color(red: 0.11, green: 0.10, blue: 0.09).opacity(0.94)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.34), radius: 16, y: 8)
        .padding(.top, 148)
    }

    private func widgetSwitch(_ title: String, icon: String, kind: WidgetKind, theme: MaterialTheme) -> some View {
        Toggle(isOn: Binding(
            get: { state.enabledWidgets.contains(kind) },
            set: { _ in state.toggleWidget(kind) }
        )) {
            Label(title, systemImage: icon)
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(theme.onSurface)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
    }

    private func resourcesSwitch(theme: MaterialTheme) -> some View {
        let anyOn = state.enabledWidgets.contains(.cpu)
            || state.enabledWidgets.contains(.ram)
            || state.enabledWidgets.contains(.battery)
        return Toggle(isOn: Binding(
            get: { anyOn },
            set: { on in
                withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
                    if on {
                        state.enabledWidgets.insert(.cpu)
                        state.enabledWidgets.insert(.ram)
                        state.enabledWidgets.insert(.battery)
                    } else {
                        state.enabledWidgets.remove(.cpu)
                        state.enabledWidgets.remove(.ram)
                        state.enabledWidgets.remove(.battery)
                    }
                }
            }
        )) {
            Label("Resources", systemImage: "cpu")
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(theme.onSurface)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
    }

    private func pickWallpaper() {
        onDismiss()
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            state.setWallpaper(url: url, updateSeed: true, animate: true)
            state.showToast(title: "Wallpaper updated", subtitle: url.lastPathComponent, icon: "photo")
        }
    }
}
