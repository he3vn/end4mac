import AppKit
import Carbon
import Combine
import SwiftUI

/// Every element of the built-in bar. Each can be dragged sideways inside the
/// bar while Arrange mode is on; the middle group is centred by default and the
/// media pill hugs the right edge.
enum BarItemID: String, CaseIterable, Codable {
    case battery
    case volume
    case mic
    case wifi
    case bluetooth
    case notifications
    case leaderLeft
    case workspace
    case weather
    case focus
    case date
    case input
    case leaderRight
    case media
}

private struct BarItemWidthKey: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]

    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Built-in End4Mac bar, modelled on the reference frame:
/// transparent wallpaper-hugging bar with a battery capsule, status icons,
/// Desktop/Workspace label, weather, focus timer, date, input source,
/// dotted leaders and the now-playing pill flush to the far right.
struct TopBarView: View {
    @Bindable var state = ShellState.shared
    var monitor = SystemMonitor.shared
    var spaces = SpacesService.shared
    var quick = QuickSystem.shared
    var focus = FocusTimerController.shared
    var runningApps = RunningAppsObserver.shared
    @State private var now = Date()
    @State private var inputLanguage = "us"
    @State private var measuredWidths: [String: CGFloat] = [:]
    @State private var hoveredItem: BarItemID?
    @State private var draggingItem: BarItemID?

    private let timer = Timer.publish(every: 20, on: .main, in: .common).autoconnect()

    private let barInk = Color.white.opacity(0.96)
    private let barMuted = Color.white.opacity(0.62)
    /// Distance between the media pill and the right edge of the screen: 2pt,
    /// so the pill sits flush against the very edge like the reference bar.
    private let trailingInset: CGFloat = 2
    private let itemSpacing: CGFloat = 10

    /// Extra side margin for the floating bar styles (Float, Islands) so the
    /// bar's content sits inside its floating glass card.
    private var sideInset: CGFloat {
        switch state.barStyle {
        case .hug, .m3: return 0
        case .float: return 20
        case .islands: return 8
        }
    }
    private var leftEdgeInset: CGFloat { 6 + sideInset }
    private var rightEdgeInset: CGFloat { trailingInset + sideInset }

    var body: some View {
        Group {
            if state.roseStyleEnabled {
                roseTopBar
            } else if state.glassStyleEnabled {
                glassBottomBar
            } else if state.barStyle == .islands {
                islandsPresetBar
            } else {
                GeometryReader { geo in
                    let barWidth = geo.size.width
                    let barHeight = geo.size.height
                    let layout = makeLayout(barWidth: barWidth)

                    ZStack(alignment: .topLeading) {
                        barBackdrop(layout: layout, barWidth: barWidth, barHeight: barHeight)
                        ForEach(BarItemID.allCases, id: \.self) { id in
                            if isAvailable(id, widths: measuredWidths), let x = layout.centers[id] {
                                arrangedItem(id, layout: layout)
                                    .fixedSize()
                                    .position(x: x, y: barHeight / 2)
                            }
                        }
                    }
                    .frame(width: barWidth, height: barHeight, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .contextMenu { barMenuItems }
                    .animation(.spring(response: 0.24, dampingFraction: 0.82), value: state.barItemSlots)
                    .coordinateSpace(name: "end4mac.bar")
                    .onPreferenceChange(BarItemWidthKey.self) { widths in
                        if widths != measuredWidths { measuredWidths = widths }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
        .foregroundStyle(barInk)
        .shadow(color: .black.opacity(0.42), radius: 2, y: 1)
        .onPreferenceChange(BarPopupAnchorKey.self) { anchors in
            Task { @MainActor in
                BarPopupController.shared.updateAnchors(anchors)
            }
        }
        .onReceive(timer) { date in
            let cal = Calendar.current
            if cal.component(.minute, from: date) != cal.component(.minute, from: now) {
                now = date
            }
            let lang = currentInputLanguage()
            if lang != inputLanguage {
                inputLanguage = lang
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)) { _ in
            spaces.refresh()
        }
    }

    // MARK: - Preset 2 Islands Bar (frame_009.jpg 1:1)

    private var islandsPresetBar: some View {
        let islandFill = Color(red: 0.24, green: 0.20, blue: 0.17).opacity(0.92)
        let innerDarkPill = state.widgetBackgroundColor.opacity(0.92)
        let innerCreamPill = state.widgetAccentColor
        let creamIconInk = Color(red: 0.31, green: 0.22, blue: 0.15)
        let softCreamInk = state.widgetTextColor
        let displayName = state.userCardName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? monitor.username
            : state.userCardName

        return GeometryReader { geo in
            // frame_009 proportions: Left, Center, and Right capsules all hug
            // their content cleanly; the Center capsule sits dead-center.
            ZStack {
            // Left and Right islands anchored to screen edges
            HStack(spacing: 0) {
                // Left Island: [ <> ] + quick tools + Avatar/User pill
                HStack(spacing: 4) {
                    Button {
                        DesktopMenuController.shared.toggle(at: NSEvent.mouseLocation)
                    } label: {
                        Image(systemName: "chevron.left.forwardslash.chevron.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(creamIconInk)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(innerCreamPill))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Desktop Menu (Wallpapers & Widgets)")

                    islandToolButton("magnifyingglass", tint: softCreamInk.opacity(0.68), help: "Mission Control") { quick.openMissionControl() }
                    islandToolButton("music.note", tint: softCreamInk.opacity(0.68), help: "Media") { openPopup(.media) }
                    islandToolButton("pencil", tint: softCreamInk.opacity(0.68), help: "Settings") {
                        BarPopupController.shared.dismiss(animated: false)
                        state.showSettingsWindow = true
                    }
                    islandToolButton("photo", tint: softCreamInk.opacity(0.68), help: "Wallpapers & Presets") {
                        DesktopMenuController.shared.toggle(at: NSEvent.mouseLocation)
                    }

                    Button {
                        BarPopupController.shared.dismiss(animated: false)
                        state.selectedSettingsTab = .profile
                        state.showSettingsWindow = true
                    } label: {
                        HStack(spacing: 7) {
                            Group {
                                if let img = state.userCardAvatarImage {
                                    Image(nsImage: img).resizable().interpolation(.high).scaledToFill()
                                } else {
                                    Image(systemName: "person.fill").font(.system(size: 11))
                                }
                            }
                            .frame(width: 27, height: 27)
                            .clipShape(Circle())

                            VStack(alignment: .leading, spacing: -1) {
                                Text(displayName)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(softCreamInk)
                                    .lineLimit(1)
                                Text(monitor.macOSVersion)
                                    .font(.system(size: 9.5, weight: .regular))
                                    .foregroundStyle(softCreamInk.opacity(0.7))
                                    .lineLimit(1)
                            }
                            .fixedSize()
                        }
                        .padding(.leading, 3.5)
                        .padding(.trailing, 11)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(innerDarkPill))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Open Avatar & Profile Settings")
                }
                .padding(.horizontal, 5)
                .frame(height: 36)
                .background(Capsule().fill(islandFill))
                .overlay(Capsule().strokeBorder(Color(red: 0.14, green: 0.11, blue: 0.09).opacity(0.85), lineWidth: 1.2))

                Spacer(minLength: 8)

                // Right Island: quick tools + cream system capsule + gradient battery + CPU badge + power
                HStack(spacing: 4) {
                    islandToolButton("viewfinder", tint: softCreamInk.opacity(0.72), help: "Screenshot selection") {
                        let task = Process()
                        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                        task.arguments = ["-i", "-c"]
                        try? task.run()
                    }
                    islandToolButton("eyedropper", tint: softCreamInk.opacity(0.72), help: "Wallpaper & Colors") {
                        BarPopupController.shared.dismiss(animated: false)
                        state.selectedSettingsTab = .quick
                        state.showSettingsWindow = true
                    }
                    islandToolButton("keyboard", tint: softCreamInk.opacity(0.72), help: "Input source (\(inputLanguage))") {
                        openPopup(.clock)
                    }
                    islandToolButton(state.isDark ? "sun.max" : "moon", tint: softCreamInk.opacity(0.72), help: "Toggle Light / Dark") {
                        state.automaticTheme = false
                        withAnimation(.spring(response: 0.28)) { state.isDark.toggle() }
                    }

                    // Signature frame_009 warm cream capsule: sound, mic, wifi, bluetooth, bell, battery
                    HStack(spacing: 6) {
                        volumeItem
                        micItem
                        wifiItem
                        bluetoothItem
                        notificationsItem
                        if monitor.hasBattery {
                            Button {
                                openPopup(.battery)
                            } label: {
                                BatteryCapsule(percent: monitor.batteryPercent, charging: monitor.isCharging, warm: true)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .barPopupAnchor(.battery)
                        }
                    }
                    .foregroundStyle(creamIconInk)
                    .shadow(color: .clear, radius: 0)
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(Capsule().fill(innerCreamPill))

                    // Weather pill (replaces redundant system resources badge)
                    Button {
                        openPopup(.weather)
                    } label: {
                        HStack(spacing: 5) {
                            ZStack {
                                Circle()
                                    .fill(innerCreamPill)
                                    .frame(width: 21, height: 21)
                                Image(systemName: monitor.weatherSymbolName)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(creamIconInk)
                            }
                            Text(monitor.temperatureText)
                                .font(.system(size: 11.5, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(softCreamInk)
                                .lineLimit(1)
                                .fixedSize()
                        }
                        .padding(.leading, 4)
                        .padding(.trailing, 8)
                        .frame(height: 28)
                        .background(Capsule().fill(innerDarkPill))
                        .contentShape(Capsule())
                        .fixedSize()
                    }
                    .buttonStyle(.plain)
                    .barPopupAnchor(.weather)
                    .help(monitor.hasWeather ? "\(monitor.cityDisplay) • \(monitor.weatherCondition)" : "Weather")

                    // Clean Power button: single cream scalloped seal with dark power icon
                    Button {
                        PowerMenuPresenter.present()
                    } label: {
                        ZStack {
                            Image(systemName: "seal.fill")
                                .font(.system(size: 27))
                                .foregroundStyle(innerCreamPill)
                            Image(systemName: "power")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(creamIconInk)
                        }
                        .frame(width: 28, height: 28)
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Power options (Lock, Sleep, Restart, Shut Down)")
                }
                .padding(.horizontal, 5)
                .frame(height: 36)
                .background(Capsule().fill(islandFill))
                .overlay(Capsule().strokeBorder(Color(red: 0.14, green: 0.11, blue: 0.09).opacity(0.85), lineWidth: 1.2))
            }

            // Center Island: mathematically dead-center on the display and
            // content-hugging like the left/right islands — crisp leaders
            // (~82pt, shrinking smoothly only if many shortcuts are added) and
            // snug 8pt icon spacing, never stretched across empty space.
            let maxCenterWidth = min(640, max(360, geo.size.width * 0.335))
            let appCount = max(1, islandsAppCount)
            let iconSlot: CGFloat = 25
            let appSpacing: CGFloat = 8
            let appStripWidth = CGFloat(appCount) * iconSlot + CGFloat(max(0, appCount - 1)) * appSpacing
            let maxLeader: CGFloat = 82
            let leaderWidth = min(
                maxLeader,
                max(40, (maxCenterWidth - 12 - 20 - appStripWidth) / 2)
            )
            HStack(spacing: 10) {
                leaderPill(width: leaderWidth, tint: softCreamInk)
                islandsAppStrip(spacing: appSpacing)
                leaderPill(width: leaderWidth, tint: softCreamInk)
            }
            .padding(.horizontal, 6)
            .frame(height: 36)
            .background(Capsule().fill(islandFill))
            .overlay(Capsule().strokeBorder(Color(red: 0.14, green: 0.11, blue: 0.09).opacity(0.85), lineWidth: 1.2))
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: 44)
        .coordinateSpace(name: "end4mac.bar")
        .contentShape(Rectangle())
        .contextMenu { barMenuItems }
    }

    /// How many app icons the Center island's app strip will show.
    private var islandsAppCount: Int {
        let hasAppShortcuts = state.barShortcuts.contains { $0.kind == .app }
        if hasAppShortcuts { return state.barShortcuts.count }
        return min(9, monitor.dockApps.count)
    }

    /// One dotted/equalizer leader inside the Center island. Width is computed
    /// from the available space so the leaders cap at the frame's length and
    /// shrink when more shortcuts are added; the lighter warm-brown capsule
    /// matches frame_009 (leaders lighter than the dark outer capsule).
    private func leaderPill(width: CGFloat, tint: Color) -> some View {
        HStack(spacing: 0) {
            if monitor.hasMedia && monitor.isMediaPlaying {
                LeaderEqualizer(
                    width: max(20, width - 16),
                    height: 12,
                    tint: tint.opacity(0.85)
                )
                .frame(width: max(20, width - 16), height: 12)
            } else {
                DottedLeader()
                    .frame(width: max(20, width - 16), height: 10)
                    .opacity(0.85)
            }
        }
        .frame(width: width, height: 26)
        .background(Capsule().fill(Color(red: 0.36, green: 0.295, blue: 0.245).opacity(0.98)))
    }

    private func islandToolButton(_ symbol: String, tint: Color? = nil, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(tint ?? barMuted)
                .frame(width: 22, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    @ViewBuilder
    private func islandsAppStrip(spacing: CGFloat) -> some View {
        let appShortcuts = state.barShortcuts.filter { $0.kind == .app }
        if !appShortcuts.isEmpty {
            HStack(spacing: spacing) {
                ForEach(state.barShortcuts) { shortcut in
                    shortcutItem(shortcut)
                }
            }
        } else {
            HStack(spacing: spacing) {
                ForEach(monitor.dockApps.prefix(9)) { app in
                    Button {
                        monitor.activateOrLaunch(bundleIdentifier: app.bundleIdentifier)
                    } label: {
                        ZStack(alignment: .bottom) {
                            Image(nsImage: app.icon)
                                .resizable()
                                .interpolation(.high)
                                .frame(width: 23, height: 23)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            Circle()
                                .fill(Color.white.opacity(app.isActive ? 0.95 : (app.isRunning ? 0.55 : 0)))
                                .frame(width: 3, height: 3)
                                .offset(y: 4)
                        }
                        .frame(width: 24, height: 28)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(app.name)
                }
            }
        }
    }


    // MARK: - Preset 4 Rose Top Bar (frame_017.jpg, measured 1:1)

    private var roseTopBar: some View {
        let ink = RosePalette.ink
        let light = RosePalette.light
        let softInk = RosePalette.secondary
        let chip = RosePalette.card.opacity(0.97)
        let chipFill = LinearGradient(
            colors: [Color(red: 0.505, green: 0.295, blue: 0.255), Color(red: 0.455, green: 0.247, blue: 0.212)],
            startPoint: .top, endPoint: .bottom
        )
        let darkShell = Color(red: 43.0 / 255, green: 37.0 / 255, blue: 36.0 / 255).opacity(0.95)
        let darkInk = RosePalette.darkInk

        let displayName = state.userCardName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? monitor.usernameAtHost
            : state.userCardName
        let customStatus = state.userCardStatus.trimmingCharacters(in: .whitespacesAndNewlines)
        let osLabel: String = {
            let parts = monitor.macOSVersion.split(separator: " ")
            guard let first = parts.first else { return monitor.macOSVersion }
            let version = (parts.dropFirst().first ?? "").split(separator: ".").prefix(2).joined(separator: ".")
            return version.isEmpty ? String(first) : "\(first) \(version)"
        }()
        let profileSub: String = customStatus.isEmpty ? osLabel : customStatus

        return ZStack {
            // Left cluster: dark capsule with power disc, 4 tools, coral leader
            ZStack(alignment: .topLeading) {
                Capsule().fill(darkShell).frame(width: 303, height: 31)

                Button {
                    DesktopMenuController.shared.toggle(at: NSEvent.mouseLocation)
                } label: {
                    ZStack {
                        Circle()
                            .fill(light)
                            .frame(width: 24.5, height: 24.5)
                        Image(systemName: "chevron.left.forwardslash.chevron.right")
                            .font(.system(size: 9.2, weight: .bold))
                            .foregroundStyle(darkInk)
                    }
                    .frame(width: 24.5, height: 24.5)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .offset(x: 7, y: 3.5)
                .help("Desktop Menu (Wallpapers & Widgets)")

                roseToolButton("camera.aperture", color: ink.opacity(0.32), help: "Mission Control") { quick.openMissionControl() }
                    .offset(x: 36, y: 3.5)
                roseToolButton("music.note", color: light.opacity(0.28), help: "Media") { openPopup(.media) }
                    .offset(x: 67.5, y: 3.5)
                roseToolButton("square.and.pencil", color: ink.opacity(0.30), help: "Settings") {
                    BarPopupController.shared.dismiss(animated: false)
                    state.showSettingsWindow = true
                }
                    .offset(x: 96, y: 3.5)
                Button {
                    DesktopMenuController.shared.toggle(at: NSEvent.mouseLocation)
                } label: {
                    RosePhotoToolGlyph(color: ink.opacity(0.30))
                        .frame(width: 14.5, height: 14.5)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Wallpapers & Presets")
                .offset(x: 127.5, y: 3.5)

                roseLeaderPill(width: 144, height: 24, fill: chipFill, dotColor: light.opacity(0.56))
                    .offset(x: 156, y: 3.5)
            }
            .frame(width: 303, height: 31)
            .frame(maxWidth: .infinity, alignment: .leading)
            .offset(x: 6, y: 2.5)

            // Center cluster: workspace, input, date/time, profile — dead center
            HStack(spacing: 0) {
                Button {
                    quick.openMissionControl()
                } label: {
                    HStack(spacing: 6) {
                        ZStack {
                            Circle().fill(light).frame(width: 22.5, height: 22.5)
                            Image(systemName: "camera.aperture")
                                .font(.system(size: 13.2, weight: .bold))
                                .foregroundStyle(darkInk)
                        }
                        GlassLabel("\(spaces.activeIndex)", size: 15.8, weight: .medium, scale: 0.96, color: light.opacity(0.88))
                    }
                    .padding(.leading, 6)
                    .frame(width: 58, height: 31, alignment: .leading)
                    .background(Capsule().fill(chipFill))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Workspace \(spaces.activeIndex) — Mission Control")

                GlassLabel(inputLanguage, size: 13.6, weight: .medium, scale: 0.98, color: light.opacity(0.76))
                    .frame(width: 33, height: 31)
                    .background(Capsule().fill(chipFill))
                    .padding(.leading, 4.5)
                    .help("Input source")

                Button {
                    openPopup(.clock)
                } label: {
                    HStack(spacing: 0) {
                        GlassLabel(roseDate(now), size: 15.2, weight: .regular, scale: 1.02, color: light.opacity(0.90))
                        Spacer(minLength: 0)
                        GlassLabel(roseTime(now), size: 13.6, weight: .bold, scale: 0.94, color: darkInk.opacity(0.95))
                            .frame(width: 50, height: 22.5)
                            .background(Capsule().fill(light))
                    }
                    .padding(.leading, 9)
                    .padding(.trailing, 5)
                    .frame(width: 145, height: 31)
                    .background(Capsule().fill(chipFill))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .barPopupAnchor(.clock)
                .padding(.leading, 4.5)
                .help("Date & time")

                Button {
                    BarPopupController.shared.dismiss(animated: false)
                    state.selectedSettingsTab = .profile
                    state.showSettingsWindow = true
                } label: {
                    HStack(spacing: 5) {
                        Group {
                            if let img = state.userCardAvatarImage {
                                Image(nsImage: img).resizable().interpolation(.high).scaledToFill()
                            } else {
                                Image(systemName: "person.fill").font(.system(size: 11))
                            }
                        }
                        .frame(width: 27, height: 27)
                        .clipShape(Circle())

                        VStack(alignment: .leading, spacing: -1.5) {
                            Text(displayName)
                                .font(GlassFont.rubik(12.6, .medium))
                                .foregroundStyle(light.opacity(0.86))
                                .lineLimit(1)
                                .minimumScaleFactor(0.68)
                            Text(profileSub)
                                .font(GlassFont.rubik(11.6, .regular))
                                .foregroundStyle(softInk.opacity(0.76))
                                .lineLimit(1)
                                .minimumScaleFactor(0.62)
                        }
                        .frame(width: 54, alignment: .leading)
                    }
                    .padding(.leading, 4)
                    .padding(.trailing, 2.5)
                    .frame(width: 91.5, height: 31)
                    .background(
                        Capsule().fill(
                            LinearGradient(
                                colors: [Color(red: 0.40, green: 0.30, blue: 0.285), Color(red: 0.53, green: 0.42, blue: 0.405)],
                                startPoint: .top, endPoint: .bottom
                            )
                        )
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.leading, 11.5)
                .help("Open Avatar & Profile Settings")
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .offset(y: 2.5)

            // Right cluster: leader, weather, battery, coral system capsule, power seal
            HStack(spacing: 0) {
                roseLeaderPill(width: 141, height: 24, fill: chipFill, dotColor: light.opacity(0.56))

                Button {
                    openPopup(.weather)
                } label: {
                    HStack(spacing: 0) {
                        GlassLabel(monitor.temperatureText, size: 13.8, weight: .regular, scale: 0.92, color: light.opacity(0.70))
                        Spacer(minLength: 0)
                        ZStack {
                            Circle().fill(light).frame(width: 24.5, height: 24.5)
                            Image(systemName: monitor.weatherSymbolName)
                                .font(.system(size: 12.4, weight: .semibold))
                                .foregroundStyle(darkInk)
                        }
                    }
                    .padding(.leading, 9.5)
                    .padding(.trailing, 4.5)
                    .frame(width: 75, height: 31)
                    .background(Capsule().fill(chipFill))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .barPopupAnchor(.weather)
                .padding(.leading, 6)
                .help(monitor.hasWeather ? "\(monitor.cityDisplay) • \(monitor.weatherCondition)" : "Weather")

                Button {
                    openPopup(.battery)
                } label: {
                    ZStack {
                        if monitor.hasBattery {
                            let pct = max(0, min(100, monitor.batteryPercent))
                            // Frame_017 battery: bright rounded body holding the
                            // digits, a muted empty cap on the right and a nub.
                            let bodyW: CGFloat = 20, bodyH: CGFloat = 18, tailW: CGFloat = 6.5
                            ZStack {
                                HStack(spacing: -2.5) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .fill(light.opacity(0.46))
                                            .frame(width: bodyW, height: bodyH)
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .fill(light)
                                            .frame(width: bodyW, height: bodyH)
                                    }
                                    RoundedRectangle(cornerRadius: 4.2, style: .continuous)
                                        .fill(light.opacity(0.46))
                                        .frame(width: tailW, height: bodyH)
                                }
                                .frame(width: bodyW + tailW - 2.5, height: bodyH)
                                .offset(x: -3.2)
                                Text("\(pct)")
                                    .font(GlassFont.rubik(12.8, .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(darkInk.opacity(0.66))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                                    .frame(width: bodyW, height: bodyH)
                                    .offset(x: -3.2)
                                RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                                    .fill(light.opacity(monitor.isCharging ? 1.0 : 0.92))
                                    .frame(width: 2.4, height: 9.0)
                                    .offset(x: 12.2)
                            }
                        } else {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 12, weight: .regular))
                                .foregroundStyle(light)
                        }
                    }
                    .frame(width: 47, height: 31)
                    .background(Capsule().fill(chipFill))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .barPopupAnchor(.battery)
                .padding(.leading, 6)
                .help("Battery • \(monitor.batteryPercent)%\(monitor.isCharging ? " • Charging" : "")")

                HStack(spacing: 0) {
                    roseSystemIcon(
                        monitor.isMuted || monitor.volumePercent == 0
                            ? "speaker.slash"
                            : (monitor.volumePercent < 34 ? "speaker.wave.1"
                               : (monitor.volumePercent < 67 ? "speaker.wave.2" : "speaker.wave.3")),
                        help: "Volume \(monitor.volumePercent)%",
                        darkInk: darkInk.opacity(0.92)
                    ) { openPopup(.sound) }
                    .barPopupAnchor(.sound)

                    roseSystemIcon(
                        monitor.micMuted ? "mic.slash" : "mic",
                        help: monitor.micMuted ? "Microphone muted — sound controls" : "Microphone on — sound controls",
                        darkInk: darkInk.opacity(0.92)
                    ) { openPopup(.sound) }

                    roseSystemIcon(quick.wifiPower ? "wifi" : "wifi.slash", help: "Wi‑Fi & quick toggles", darkInk: darkInk.opacity(0.92)) {
                        openPopup(.quickToggles)
                    }
                    .barPopupAnchor(.quickToggles)

                    Button {
                        quick.toggleBluetooth()
                    } label: {
                        BluetoothGlyph()
                            .stroke(style: StrokeStyle(lineWidth: 1.55, lineCap: .round, lineJoin: .round))
                            .frame(width: 9.6, height: 13.0)
                            .opacity(quick.bluetoothPower ? 1.0 : 0.42)
                            .frame(width: 23.2, height: 31)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(darkInk.opacity(0.92))
                    .help(quick.bluetoothPower ? "Bluetooth on — click to turn off" : "Bluetooth off — click to turn on")

                    roseSystemIcon("bell.fill", help: "Notifications", darkInk: darkInk.opacity(0.92)) {
                        if !BarPopupController.shared.isShowing(.notifications) {
                            state.unreadNotificationCount = 0
                        }
                        openPopup(.notifications)
                    }
                    .barPopupAnchor(.notifications)
                }
                .frame(width: 116, height: 31)
                .background(Capsule().fill(Color(red: 0.945, green: 0.695, blue: 0.64)))
                .padding(.leading, 4)

                Button {
                    PowerMenuPresenter.present()
                } label: {
                    ZStack {
                        RosetteShape(lobes: 12, amplitude: 0.04)
                            .fill(light)
                            .frame(width: 30, height: 30)
                        Circle()
                            .fill(darkInk.opacity(0.94))
                            .frame(width: 21, height: 21)
                        Image(systemName: "power")
                            .font(.system(size: 13.2, weight: .bold))
                            .foregroundStyle(light)
                    }
                    .frame(width: 30, height: 30)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .padding(.leading, 4.5)
                .help("Power options (Lock, Sleep, Restart, Shut Down)")
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .offset(x: -12, y: 2.5)
        }
        .frame(maxWidth: .infinity, maxHeight: 44)
        .coordinateSpace(name: "end4mac.bar")
        .contentShape(Rectangle())
        .contextMenu { barMenuItems }
    }

    private func roseSystemIcon(_ symbol: String, help: String, darkInk: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.4, weight: .medium))
                .foregroundStyle(darkInk)
                .frame(width: 23.2, height: 31)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func roseToolSize(_ symbol: String) -> CGFloat {
        switch symbol {
        case "camera.aperture": return 13.6
        case "music.note": return 13.8
        case "square.and.pencil": return 13.4
        default: return 13.8
        }
    }

    private func roseToolButton(_ symbol: String, color: Color, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: roseToolSize(symbol), weight: .regular))
                .foregroundStyle(color)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func roseLeaderPill<F: ShapeStyle>(width: CGFloat, height: CGFloat, fill: F, dotColor: Color) -> some View {
        ZStack {
            Capsule().fill(fill)
            DottedLeader(dash: [0.01, 5.75], lineWidth: 2.35, dotColor: dotColor)
                .frame(width: max(24, width - 14), height: 10)
        }
        .frame(width: width, height: height)
        .allowsHitTesting(false)
    }

    private func roseDate(_ date: Date) -> String {
        Self.glassDateFormatter.string(from: date)
    }

    private func roseTime(_ date: Date) -> String {
        Self.glassTimeFormatter.string(from: date)
    }

    // MARK: - Preset 3 Glass Bottom Bar (frame_010.jpg, raised above the Dock)

    private var glassBottomBar: some View {
        // Palette sampled straight from frame_010.jpg.
        let ink = Color(red: 226.0 / 255, green: 228.0 / 255, blue: 236.0 / 255)
        let softInk = Color(red: 0.72, green: 0.74, blue: 0.80)
        let chip = Color(red: 78.0 / 255, green: 82.0 / 255, blue: 95.0 / 255).opacity(0.90)
        let whiteChip = Color(red: 191.0 / 255, green: 193.0 / 255, blue: 209.0 / 255)
        let darkInk = Color(red: 0.16, green: 0.17, blue: 0.22)
        let displayName = state.userCardName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? monitor.usernameAtHost
            : state.userCardName
        let customStatus = state.userCardStatus.trimmingCharacters(in: .whitespacesAndNewlines)
        // The bar shows the OS name under the user name on frame_010 (the
        // user card itself shows uptime when statusMode is Uptime).
        let osLabel: String = {
            let parts = monitor.macOSVersion.split(separator: " ")
            guard let first = parts.first else { return monitor.macOSVersion }
            let version = (parts.dropFirst().first ?? "").split(separator: ".").prefix(2).joined(separator: ".")
            return version.isEmpty ? String(first) : "\(first) \(version)"
        }()
        let statusLine = customStatus.isEmpty ? osLabel : customStatus

        return ZStack {
            // Left cluster: Desktop Menu disc, quick tools, dotted leader pill
            HStack(spacing: 0) {
                Button {
                    DesktopMenuController.shared.toggle(at: NSEvent.mouseLocation)
                } label: {
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(darkInk)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(whiteChip))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Desktop Menu (Wallpapers & Widgets)")

                glassToolButton("camera.aperture", ink: ink, help: "Mission Control") { quick.openMissionControl() }
                glassToolButton("music.note", ink: ink, help: "Media") { openPopup(.media) }
                glassToolButton("square.and.pencil", ink: ink, help: "Settings") {
                    BarPopupController.shared.dismiss(animated: false)
                    state.showSettingsWindow = true
                }
                glassToolButton("photo", ink: ink, help: "Wallpapers & Presets") {
                    DesktopMenuController.shared.toggle(at: NSEvent.mouseLocation)
                }

                glassLeaderPill(width: 140, height: 30, fill: chip)
                    .padding(.leading, 1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Center cluster: workspace, input source, date/time, profile — dead center
            HStack(spacing: 5) {
                Button {
                    quick.openMissionControl()
                } label: {
                    HStack(spacing: 3) {
                        ZStack {
                            Circle().fill(whiteChip).frame(width: 22, height: 22)
                            Image(systemName: "globe")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(darkInk)
                        }
                        GlassLabel("\(spaces.activeIndex)", size: 16.5, weight: .semibold, scale: 0.97, color: ink)
                    }
                    .padding(.leading, 6)
                    .frame(width: 58, height: 32, alignment: .leading)
                    .background(Capsule().fill(chip))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Workspace \(spaces.activeIndex) — Mission Control")

                GlassLabel(inputLanguage, size: 13.2, weight: .medium, color: ink.opacity(0.86))
                    .frame(width: 32, height: 32)
                    .background(Capsule().fill(chip))
                    .help("Input source")

                Button {
                    openPopup(.clock)
                } label: {
                    HStack(spacing: 6) {
                        GlassLabel(glassDate(now), size: 14.2, weight: .regular, scale: 1.0, color: ink.opacity(0.92))
                        GlassLabel(glassTime(now), size: 14.0, weight: .semibold, scale: 0.97, color: darkInk)
                            .frame(width: 55, height: 29)
                            .background(Capsule().fill(whiteChip))
                    }
                    .padding(.leading, 13)
                    .padding(.trailing, 2)
                    .frame(height: 32)
                    .background(Capsule().fill(chip))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .barPopupAnchor(.clock)
                .help("Date & time")

                Button {
                    BarPopupController.shared.dismiss(animated: false)
                    state.selectedSettingsTab = .profile
                    state.showSettingsWindow = true
                } label: {
                    HStack(spacing: 4) {
                        Group {
                            if let img = state.userCardAvatarImage {
                                Image(nsImage: img).resizable().interpolation(.high).scaledToFill()
                            } else {
                                Image(systemName: "person.fill").font(.system(size: 11))
                            }
                        }
                        .frame(width: 27, height: 27)
                        .clipShape(Circle())

                        VStack(alignment: .leading, spacing: -1) {
                            Text(displayName)
                                .font(GlassFont.rubik(13.6, .medium))
                                .foregroundStyle(ink.opacity(0.86))
                                .lineLimit(1)
                                .minimumScaleFactor(0.70)
                            Text(statusLine)
                                .font(GlassFont.rubik(12.8, .regular))
                                .foregroundStyle(softInk.opacity(0.76))
                                .lineLimit(1)
                                .minimumScaleFactor(0.55)
                        }
                        .frame(width: 60, alignment: .leading)
                    }
                    .padding(.leading, 5)
                    .padding(.trailing, 6)
                    .frame(height: 32)
                    .background(Capsule().fill(chip))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Open Avatar & Profile Settings")
            }
            .offset(x: 2)
            .frame(maxWidth: .infinity, alignment: .center)

            // Right cluster: leader pill, weather, battery, light system capsule, power seal
            HStack(spacing: 4) {
                glassLeaderPill(width: 144, height: 30, fill: chip)

                Button {
                    openPopup(.weather)
                } label: {
                    HStack(spacing: 0) {
                        GlassLabel(monitor.temperatureText, size: 14.8, weight: .medium, scale: 0.98, color: ink.opacity(0.62))
                        Spacer(minLength: 0)
                        ZStack {
                            Circle().fill(whiteChip).frame(width: 28, height: 28)
                            Image(systemName: monitor.weatherSymbolName)
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(darkInk)
                        }
                    }
                    .padding(.leading, 10)
                    .padding(.trailing, 3)
                    .frame(width: 84, height: 32)
                    .background(Capsule().fill(chip))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .barPopupAnchor(.weather)
                .help(monitor.hasWeather ? "\(monitor.cityDisplay) • \(monitor.weatherCondition)" : "Weather")

                Button {
                    openPopup(.battery)
                } label: {
                    HStack(spacing: 2) {
                        if monitor.hasBattery {
                            let pct = max(0, min(100, monitor.batteryPercent))
                            ZStack {
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(whiteChip)
                                Text("\(pct)")
                                    .font(GlassFont.rubik(11.5, .bold))
                                    .monospacedDigit()
                                    .foregroundStyle(darkInk.opacity(0.92))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                                    .frame(width: 21, height: 16)
                            }
                            .frame(width: 22, height: 16)
                            RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                                .fill(whiteChip.opacity(monitor.isCharging ? 1.0 : 0.88))
                                .frame(width: 2.2, height: 7.5)
                        } else {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(ink)
                        }
                    }
                    .padding(.horizontal, 5)
                    .frame(height: 32)
                    .background(Capsule().fill(chip))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .barPopupAnchor(.battery)
                .help("Battery • \(monitor.batteryPercent)%\(monitor.isCharging ? " • Charging" : "")")

                HStack(spacing: 0) {
                    glassSystemIcon(
                        monitor.isMuted || monitor.volumePercent == 0
                            ? "speaker.slash.fill"
                            : (monitor.volumePercent < 34 ? "speaker.wave.1.fill"
                               : (monitor.volumePercent < 67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill")),
                        help: "Volume \(monitor.volumePercent)%",
                        darkInk: darkInk
                    ) { openPopup(.sound) }
                    .barPopupAnchor(.sound)

                    glassSystemIcon(
                        monitor.micMuted ? "mic.slash.fill" : "mic.fill",
                        help: monitor.micMuted ? "Microphone muted — sound controls" : "Microphone on — sound controls",
                        darkInk: darkInk
                    ) { openPopup(.sound) }

                    glassSystemIcon(quick.wifiPower ? "wifi" : "wifi.slash", help: "Wi‑Fi & quick toggles", darkInk: darkInk) {
                        openPopup(.quickToggles)
                    }
                    .barPopupAnchor(.quickToggles)

                    Button {
                        quick.toggleBluetooth()
                    } label: {
                        BluetoothGlyph()
                            .stroke(style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                            .frame(width: 9.5, height: 12.5)
                            .opacity(quick.bluetoothPower ? 1.0 : 0.42)
                            .frame(width: 21, height: 33)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(darkInk)
                    .help(quick.bluetoothPower ? "Bluetooth on — click to turn off" : "Bluetooth off — click to turn on")

                    glassSystemIcon("bell.fill", help: "Notifications", darkInk: darkInk) {
                        if !BarPopupController.shared.isShowing(.notifications) {
                            state.unreadNotificationCount = 0
                        }
                        openPopup(.notifications)
                    }
                    .barPopupAnchor(.notifications)
                }
                .frame(width: 113, height: 33)
                .background(Capsule().fill(whiteChip))

                Button {
                    PowerMenuPresenter.present()
                } label: {
                    ZStack {
                        RosetteShape(lobes: 8, amplitude: 0.085)
                            .fill(whiteChip)
                            .frame(width: 35, height: 35)
                        Circle()
                            .fill(darkInk.opacity(0.94))
                            .frame(width: 22, height: 22)
                        Image(systemName: "power")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(whiteChip)
                    }
                    .frame(width: 35, height: 35)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Power options (Lock, Sleep, Restart, Shut Down)")
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.leading, 11)
        .padding(.trailing, 13)
        .frame(maxWidth: .infinity, maxHeight: 44)
        .coordinateSpace(name: "end4mac.bar")
        .contentShape(Rectangle())
        .contextMenu { barMenuItems }
    }

    private func glassSystemIcon(_ symbol: String, help: String, darkInk: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.2, weight: .regular))
                .foregroundStyle(darkInk)
                .frame(width: 21, height: 33)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func glassToolButton(_ symbol: String, ink: Color, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.50))
                .frame(width: 31, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func glassLeaderPill(width: CGFloat, height: CGFloat = 30, fill: Color) -> some View {
        HStack(spacing: 0) {
            DottedLeader(dash: [0.6, 3.3])
                .frame(width: max(24, width - 34), height: 10)
                .opacity(0.78)
        }
        .frame(width: width, height: height)
        .background(
            ZStack {
                Capsule().fill(Color(red: 0.14, green: 0.16, blue: 0.22).opacity(0.52))
                Capsule().fill(fill)
            }
        )
        .allowsHitTesting(false)
    }

    private func glassDate(_ date: Date) -> String {
        Self.glassDateFormatter.string(from: date)
    }

    private func glassTime(_ date: Date) -> String {
        Self.glassTimeFormatter.string(from: date)
    }

    private static let glassDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "EEE, dd/MM"
        return df
    }()

    private static let glassTimeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return df
    }()

    // MARK: - Layout

    private func isAvailable(_ id: BarItemID, widths: [String: CGFloat]) -> Bool {
        if id == .battery { return monitor.hasBattery }
        return true
    }

    private func fallbackWidth(_ id: BarItemID) -> CGFloat {
        switch id {
        case .battery: return 62
        case .volume, .mic, .wifi, .bluetooth, .notifications: return 22
        case .leaderLeft: return 56
        case .workspace: return 84
        case .weather: return 62
        case .focus: return 134
        case .date: return 150
        case .input: return 20
        case .leaderRight: return 120
        case .media: return 110
        }
    }

    private func itemWidth(_ id: BarItemID, _ widths: [String: CGFloat]) -> CGFloat {
        widths[id.rawValue] ?? fallbackWidth(id)
    }

    /// The numbered, pre-determined spots of the bar and where each item sits.
    private struct BarLayout {
        /// Item id → default numbered spot (0-based, left to right).
        var defaultSlots: [String: Int]
        /// Spot number → its fixed x centre in the bar.
        var slotCenters: [Int: CGFloat]
        /// Item id → the spot number it currently occupies.
        var slotNumber: [String: Int]
        /// Item id → the x centre it is drawn at.
        var centers: [BarItemID: CGFloat]
    }

    /// The fixed spots, in the reference order: the status cluster on the left,
    /// weather / focus / date / input centred as a group, and leader / media
    /// pinned to the right edge. Each spot is numbered 1…N. Moving an
    /// item never changes these centres; it only swaps which item sits where.
    private func defaultItemCenters(barWidth: CGFloat) -> [BarItemID: CGFloat] {
        let widths = measuredWidths
        guard barWidth > 0 else { return [:] }
        var centers: [BarItemID: CGFloat] = [:]

        // Left: battery, sound, mic, Wi‑Fi, Bluetooth, notifications, leader, workspace.
        let leftIDs: [BarItemID] = [.battery, .volume, .mic, .wifi, .bluetooth, .notifications, .leaderLeft, .workspace]
        var x: CGFloat = 14 + sideInset
        for id in leftIDs where isAvailable(id, widths: widths) {
            let w = itemWidth(id, widths)
            centers[id] = x + w / 2
            x += w + itemSpacing
        }

        // Centre: weather · focus · date · input.
        let centerIDs: [BarItemID] = [.weather, .focus, .date, .input]
        let centerGaps: [CGFloat] = [12, 24, 14]
        let centerWidths = centerIDs.map { itemWidth($0, widths) }
        let centerTotal = centerWidths.reduce(0, +) + centerGaps.reduce(0, +)
        var cx = barWidth / 2 - centerTotal / 2
        for (index, id) in centerIDs.enumerated() {
            centers[id] = cx + centerWidths[index] / 2
            cx += centerWidths[index] + (index < centerGaps.count ? centerGaps[index] : 0)
        }

        // Right: leader, media — the media pill sits at the very edge.
        let rightIDs: [BarItemID] = [.leaderRight, .media]
        let rightWidths = rightIDs.map { itemWidth($0, widths) }
        let rightTotal = rightWidths.reduce(0, +) + itemSpacing * CGFloat(rightIDs.count - 1)
        var rx = barWidth - rightEdgeInset - rightTotal
        for (index, id) in rightIDs.enumerated() {
            centers[id] = rx + rightWidths[index] / 2
            rx += rightWidths[index] + itemSpacing
        }
        return centers
    }

    private func makeLayout(barWidth: CGFloat) -> BarLayout {
        let ordered = BarItemID.allCases.filter { isAvailable($0, widths: measuredWidths) }
        let defaults = defaultItemCenters(barWidth: barWidth)
        var slotCenters: [Int: CGFloat] = [:]
        var defaultSlots: [String: Int] = [:]
        for (index, id) in ordered.enumerated() {
            defaultSlots[id.rawValue] = index
            slotCenters[index] = defaults[id] ?? 0
        }
        // Apply the person's swaps on top of the default numbering, keeping
        // every spot occupied by exactly one item.
        var slots = defaultSlots
        for id in ordered {
            let key = id.rawValue
            guard let wanted = state.barItemSlots[key], let current = slots[key], wanted != current else { continue }
            let target = min(max(wanted, 0), max(ordered.count - 1, 0))
            if let occupant = slots.first(where: { $0.value == target && $0.key != key })?.key {
                slots[occupant] = current
            }
            slots[key] = target
        }
        var raw: [BarItemID: CGFloat] = [:]
        for id in ordered {
            let slot = slots[id.rawValue] ?? 0
            raw[id] = slotCenters[slot] ?? 0
        }
        // Default arrangement: items already sit exactly on their spots. After a
        // swap, a wider item can crowd its neighbours, so nudge items apart just
        // enough to never overlap or leave the bar, keeping every item as close
        // to its numbered spot as possible (and the right-most item flush right).
        // Resolve overlaps in slot order (left to right), not in enum order.
        let bySlot = ordered.sorted { (slots[$0.rawValue] ?? 0) < (slots[$1.rawValue] ?? 0) }
        let centers = resolvedCenters(ordered: bySlot, raw: raw, barWidth: barWidth)
        return BarLayout(defaultSlots: defaultSlots, slotCenters: slotCenters, slotNumber: slots, centers: centers)
    }

    /// Pushes items apart where a swap made them overlap. Items keep their order
    /// and stay as close as possible to their spot's anchor.
    private func resolvedCenters(ordered: [BarItemID], raw: [BarItemID: CGFloat], barWidth: CGFloat) -> [BarItemID: CGFloat] {
        let count = ordered.count
        guard count > 0 else { return [:] }
        let gap: CGFloat = 10
        let halves = ordered.map { itemWidth($0, measuredWidths) / 2 }
        var xs = ordered.enumerated().map { index, id -> CGFloat in
            let half = halves[index]
            let minX = half + leftEdgeInset
            let maxX = max(minX, barWidth - rightEdgeInset - half)
            return min(max(raw[id] ?? 0, minX), maxX)
        }
        func forward() {
            guard count > 1 else { return }
            for i in 1..<count {
                xs[i] = max(xs[i], xs[i - 1] + halves[i - 1] + gap + halves[i])
            }
        }
        forward()
        if count > 1 {
            for i in stride(from: count - 2, through: 0, by: -1) {
                xs[i] = min(xs[i], xs[i + 1] - halves[i + 1] - gap - halves[i])
            }
        }
        forward()
        // If the row is still wider than the space after its anchors, slide the
        // overflow left as one block, then keep it inside the left margin.
        let overflow = xs[count - 1] + halves[count - 1] - (barWidth - rightEdgeInset)
        if overflow > 0 {
            for i in xs.indices { xs[i] -= overflow }
        }
        let underflow = (halves[0] + leftEdgeInset) - xs[0]
        if underflow > 0 {
            for i in xs.indices { xs[i] += underflow }
        }
        var result: [BarItemID: CGFloat] = [:]
        for (index, id) in ordered.enumerated() { result[id] = xs[index] }
        return result
    }

    /// The pre-determined spot nearest to the pointer.
    private func nearestSlot(to x: CGFloat, layout: BarLayout) -> Int? {
        layout.slotCenters.min { abs($0.value - x) < abs($1.value - x) }?.key
    }

    /// Wraps one bar element: measures it, reports its popup anchor, and while
    /// Arrange mode is on gives it a numbered, draggable highlight. Dragging
    /// snaps the item to the nearest numbered spot and swaps with the item
    /// already there, so items only ever land on the pre-determined spots.
    @ViewBuilder
    private func arrangedItem(_ id: BarItemID, layout: BarLayout) -> some View {
        if state.isArrangingBar {
            let isDragging = draggingItem == id
            let isHovered = hoveredItem == id
            let slot = (layout.slotNumber[id.rawValue] ?? 0) + 1
            groupedItem(id)
                .background(widthReader(id))
                .padding(.horizontal, 4)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 9)
                        .fill(Color.white.opacity(isDragging ? 0.30 : (isHovered ? 0.17 : 0.09)))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(Color.white.opacity(isDragging ? 0.6 : 0.22), lineWidth: 0.6)
                )
                .overlay(alignment: .topLeading) {
                    Text("\(slot)")
                        .font(.system(size: 8, weight: .heavy))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.95))
                        .padding(.horizontal, 3.5)
                        .padding(.vertical, 0.5)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5))
                        .offset(x: -5, y: -7)
                        .allowsHitTesting(false)
                }
                .scaleEffect(isDragging ? 1.08 : 1)
                .shadow(color: .black.opacity(isDragging ? 0.38 : 0), radius: isDragging ? 9 : 0, y: isDragging ? 4 : 0)
                .animation(.easeOut(duration: 0.12), value: isDragging)
                .onHover { inside in
                    if inside { hoveredItem = id } else if hoveredItem == id { hoveredItem = nil }
                }
                .highPriorityGesture(
                    DragGesture(minimumDistance: 1, coordinateSpace: .named("end4mac.bar"))
                        .onChanged { value in
                            draggingItem = id
                            guard let target = nearestSlot(to: value.location.x, layout: layout) else { return }
                            state.moveBarItem(id.rawValue, toSlot: target, defaultSlots: layout.defaultSlots)
                            state.persistBarItemSlots()
                        }
                        .onEnded { _ in
                            draggingItem = nil
                            state.persistBarItemSlots()
                        }
                )
                .help("Spot \(slot) — drag sideways to swap this item with another spot")
                .zIndex(isDragging ? 10 : 1)
        } else {
            groupedItem(id)
                .background(widthReader(id))
        }
    }

    /// Applies the Group style from Settings → Quick → Bar & Screen:
    /// No (items free on the wallpaper), Pills (grouped widgets share a
    /// subtle capsule) or Separated (every interactive item gets its own pill).
    @ViewBuilder
    private func groupedItem(_ id: BarItemID) -> some View {
        switch state.groupStyle {
        case .no:
            barItem(id)
        case .separated:
            if id == .battery || id == .leaderLeft || id == .leaderRight {
                barItem(id)
            } else {
                barItem(id)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule(style: .continuous).fill(Color.white.opacity(0.13)))
            }
        case .pills:
            if [.workspace, .weather, .focus, .date, .media].contains(id) {
                barItem(id)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Capsule(style: .continuous).fill(Color.white.opacity(0.13)))
            } else {
                barItem(id)
            }
        }
    }

    /// Bar style backdrop from Settings → Quick → Bar & Screen:
    /// Hug (transparent, hugs the wallpaper — the reference look),
    /// Float (one floating glass capsule), Islands (a glass capsule behind
    /// each group) and M3 (a full-width tinted Material bar).
    @ViewBuilder
    private func barBackdrop(layout: BarLayout, barWidth: CGFloat, barHeight: CGFloat) -> some View {
        let theme = state.theme
        switch state.barStyle {
        case .hug:
            EmptyView()
        case .float:
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .fill(Color.white.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.13), lineWidth: 0.8)
                )
                .frame(width: max(0, barWidth - 24), height: 34)
                .position(x: barWidth / 2, y: barHeight / 2)
                .allowsHitTesting(false)
        case .islands:
            let groups: [[BarItemID]] = [
                [.battery, .volume, .mic, .wifi, .bluetooth, .notifications],
                [.workspace, .weather, .focus, .date, .input],
                [.leaderRight, .media]
            ]
            ForEach(Array(groups.enumerated()), id: \.offset) { _, ids in
                let rects = ids.compactMap { id -> (CGFloat, CGFloat)? in
                    guard isAvailable(id, widths: measuredWidths), let c = layout.centers[id] else { return nil }
                    let w = itemWidth(id, measuredWidths)
                    return (c - w / 2, c + w / 2)
                }
                if let minX = rects.map({ $0.0 }).min(), let maxX = rects.map({ $0.1 }).max() {
                    let w = max(0, maxX - minX + 18)
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(Color.white.opacity(0.10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.7)
                        )
                        .frame(width: w, height: 32)
                        .position(x: (minX + maxX) / 2, y: barHeight / 2)
                        .allowsHitTesting(false)
                }
            }
        case .m3:
            // Always a dark tinted surface so the bar's white ink stays readable.
            let fill = theme.isDark
                ? theme.surfaceContainer.opacity(0.94)
                : Color.black.opacity(0.72)
            UnevenRoundedRectangle(
                topLeadingRadius: state.barPosition == .bottom ? 18 : 0,
                bottomLeadingRadius: state.barPosition == .bottom ? 0 : 18,
                bottomTrailingRadius: state.barPosition == .bottom ? 0 : 18,
                topTrailingRadius: state.barPosition == .bottom ? 18 : 0,
                style: .continuous
            )
            .fill(fill)
            .overlay(alignment: state.barPosition == .bottom ? .top : .bottom) {
                Rectangle()
                    .fill(theme.outlineVariant.opacity(2.0))
                    .frame(height: 0.6)
            }
            .frame(width: barWidth, height: barHeight)
            .allowsHitTesting(false)
        }
    }

    private func widthReader(_ id: BarItemID) -> some View {
        GeometryReader { proxy in
            Color.clear.preference(key: BarItemWidthKey.self, value: [id.rawValue: proxy.size.width])
        }
    }

    // MARK: - Items

    @ViewBuilder
    private func barItem(_ id: BarItemID) -> some View {
        switch id {
        case .battery:
            batteryItem
        case .volume:
            volumeItem
        case .mic:
            micItem
        case .wifi:
            wifiItem
        case .bluetooth:
            bluetoothItem
        case .notifications:
            notificationsItem
        case .leaderLeft:
            DottedLeader()
                .frame(width: 56, height: 10)
                .opacity(0.8)
        case .workspace:
            workspaceItem
        case .weather:
            weatherItem
        case .focus:
            shortcutsItem
        case .date:
            dateItem
        case .input:
            Text(inputLanguage)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.85))
                .help("Input source")
        case .leaderRight:
            // While audio plays the dotted leader's dots turn into bouncing
            // volume bars; when nothing plays it stays the reference dots.
            if monitor.hasMedia && monitor.isMediaPlaying {
                LeaderEqualizer(width: 120, height: 12)
            } else {
                DottedLeader()
                    .frame(width: 120, height: 10)
                    .opacity(0.8)
            }
        case .media:
            mediaItem
        }
    }

    private var batteryItem: some View {
        Button {
            openPopup(.battery)
        } label: {
            // Reference frame: a battery-shaped capsule with the charge level
            // filled from the left, the percentage number inside it and the
            // little terminal nub on the right — not a separate icon.
            BatteryCapsule(percent: monitor.batteryPercent, charging: monitor.isCharging)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .barPopupAnchor(.battery)
        .help("Battery • \(monitor.batteryPercent)%\(monitor.isCharging ? " • Charging" : "")")
    }

    private var volumeItem: some View {
        barIconButton(
            symbol: monitor.isMuted || monitor.volumePercent == 0
                ? "speaker.slash.fill"
                : (monitor.volumePercent < 34 ? "speaker.wave.1.fill"
                   : (monitor.volumePercent < 67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill")),
            help: "Volume \(monitor.volumePercent)%"
        ) {
            openPopup(.sound)
        }
        .barPopupAnchor(.sound)
    }

    private var micItem: some View {
        barIconButton(
            symbol: monitor.micMuted ? "mic.slash.fill" : "mic.fill",
            help: monitor.micMuted ? "Microphone muted — sound controls" : "Microphone on — sound controls"
        ) {
            openPopup(.sound)
        }
    }

    private var wifiItem: some View {
        barIconButton(symbol: quick.wifiPower ? "wifi" : "wifi.slash", help: "Wi‑Fi & quick toggles") {
            openPopup(.quickToggles)
        }
        .barPopupAnchor(.quickToggles)
    }

    private var bluetoothItem: some View {
        Button {
            quick.toggleBluetooth()
        } label: {
            BluetoothGlyph()
                .stroke(style: StrokeStyle(lineWidth: 1.55, lineCap: .round, lineJoin: .round))
                .frame(width: 11, height: 14)
                .opacity(quick.bluetoothPower ? 1.0 : 0.42)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(quick.bluetoothPower ? "Bluetooth on — click to turn off" : "Bluetooth off — click to turn on")
    }

    private var notificationsItem: some View {
        Button {
            if !BarPopupController.shared.isShowing(.notifications) {
                state.unreadNotificationCount = 0
            }
            openPopup(.notifications)
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "bell.fill")
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 22, height: 22)
                if state.unreadNotificationCount > 0 {
                    Text(state.unreadNotificationCount > 9 ? "9+" : "\(state.unreadNotificationCount)")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Color(red: 0.1, green: 0.12, blue: 0.12))
                        .frame(minWidth: 13, minHeight: 13)
                        .padding(.horizontal, 1)
                        .background(Circle().fill(Color.white.opacity(0.95)))
                        .offset(x: 6, y: -5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .barPopupAnchor(.notifications)
        .help("Notifications")
    }

    private var workspaceItem: some View {
        Button {
            if !state.isArrangingBar { quick.openMissionControl() }
        } label: {
            VStack(alignment: .leading, spacing: -1) {
                Text("Desktop")
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(barMuted)
                Text("Workspace \(spaces.activeIndex)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(barInk)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Mission Control")
    }

    private var weatherItem: some View {
        Button {
            openPopup(.weather)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: monitor.weatherSymbolName)
                    .font(.system(size: 14, weight: .medium))
                Text(monitor.temperatureText)
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .barPopupAnchor(.weather)
        .help(monitor.hasWeather ? "\(monitor.cityDisplay) • \(monitor.weatherCondition)" : "Weather")
    }

    private var dateItem: some View {
        Button {
            openPopup(.clock)
        } label: {
            Text(barDate(now))
                .font(.system(size: 13.5, weight: .semibold))
                .monospacedDigit()
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .barPopupAnchor(.clock)
        .help("Date & time")
    }

    /// Right-click menu for the bar itself (the settings gear is no longer an
    /// item in the bar — this menu, a Settings shortcut in the strip, or
    /// Settings → Bar reach everything it used to).
    @ViewBuilder
    private var barMenuItems: some View {
        Button("Desktop Menu…") {
            DesktopMenuController.shared.show(at: NSEvent.mouseLocation)
        }
        Divider()
        Button(state.isArrangingBar ? "Finish Arranging Bar" : "Arrange Bar Items…") {
            withAnimation(.easeInOut(duration: 0.15)) {
                state.isArrangingBar.toggle()
            }
            if state.isArrangingBar {
                state.showToast(
                    title: "Arrange bar items",
                    subtitle: "Drag an item to the spot number you want, then right-click the bar → Finish Arranging",
                    icon: "arrow.left.and.right"
                )
            }
        }
        Button(state.lockWidgetPositions ? "Unlock Desktop Widgets" : "Lock Desktop Widgets") {
            state.lockWidgetPositions.toggle()
        }
        Divider()
        Button("Reset Bar Layout") {
            state.resetBarItemSlots()
            state.showToast(title: "Bar layout reset", subtitle: "All bar items returned to their default spots", icon: "arrow.counterclockwise")
        }
        Button("Reset Widget Positions") {
            NotificationCenter.default.post(name: .resetWidgetPositions, object: nil)
            state.showToast(title: "Widget positions reset", subtitle: "Every widget returned to its default spot", icon: "arrow.counterclockwise")
        }
        Divider()
        Button("End4Mac Settings…") {
            BarPopupController.shared.dismiss(animated: false)
            state.showSettingsWindow = true
        }
    }

    private var mediaItem: some View {
        Button {
            if !state.isArrangingBar { openPopup(.media) }
        } label: {
            HStack(spacing: 7) {
                ZStack {
                    // Inverted badge: solid white disc with the music note cut
                    // out in dark ink. It stays the same whether a track is
                    // playing, paused or nothing is loaded — the pause/play
                    // control lives in the Media popup.
                    Circle()
                        .fill(Color.white.opacity(monitor.hasMedia ? 0.95 : 0.80))
                        .frame(width: 22, height: 22)
                    Image(systemName: "music.note")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(Color(red: 0.10, green: 0.12, blue: 0.12).opacity(monitor.hasMedia ? 0.95 : 0.75))
                }
                Text(mediaPillTitle)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(monitor.hasMedia ? barInk : Color.white.opacity(0.82))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .barPopupAnchor(.media)
        .help(monitor.hasMedia ? "\(monitor.mediaTitle) — \(monitor.mediaArtist)" : "No media playing")
    }

    /// The pill's title, kept short so a long track name never pushes the bar
    /// around; the full title is in the popup and the tooltip.
    private var mediaPillTitle: String {
        let raw = monitor.hasMedia ? monitor.mediaTitle : "No media"
        guard raw.count > 32 else { return raw }
        return String(raw.prefix(31)).trimmingCharacters(in: .whitespaces) + "…"
    }

    // MARK: - Focus timer (five 5-minute blocks of a 25-minute focus session)

    private var elapsedFocusSeconds: Int {
        max(0, min(focus.sessionLength, focus.sessionLength - focus.remaining))
    }

    private var completedBlocks: Int {
        if focus.isFinished { return 5 }
        return min(5, elapsedFocusSeconds / 300)
    }

    private var focusHasStarted: Bool {
        focus.isRunning || focus.isPausedWithProgress || focus.isFinished
    }

    private var focusStatusText: String {
        if focus.isFinished { return "Focus session complete — click to start another" }
        if focus.isRunning { return "Focus • \(focus.timeText) left — click to pause, right-click to reset" }
        if focus.isPausedWithProgress { return "Focus paused • \(focus.timeText) left — click to resume, right-click to reset" }
        return "Focus timer • click to start a 25-minute session"
    }

    /// The Pomodoro shortcut: the five 5-minute dots plus countdown (the
    /// original centre of the bar). Click starts/pauses, right-click resets.
    private var pomodoroShortcut: some View {
        Button {
            if !state.isArrangingBar { focus.toggle() }
        } label: {
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    ForEach(0..<5, id: \.self) { index in
                        focusBlock(index)
                    }
                }
                if focusHasStarted {
                    Text(focus.isFinished ? "Done" : focus.timeText)
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(focus.isFinished ? 0.92 : 0.74))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(focus.isRunning ? "Pause Focus" : (focus.isFinished ? "Start New Session" : "Start Focus")) {
                focus.toggle()
            }
            Button("Reset Focus") {
                focus.reset()
            }
            Button("Remove Pomodoro from Bar") {
                state.removeBarShortcut(id: BarShortcut(kind: .pomodoro).id)
            }
            Divider()
            shortcutAddMenuItems
        }
        .help(focusStatusText)
    }

    /// One of the five 5-minute blocks, drawn like the reference bar's
    /// numbered circles 1…5: blocks reached so far are solid white discs with
    /// the number cut out, the rest are faint numbers. Block 1 is lit on an
    /// idle timer, so the bar matches frame 001 even before a session starts.
    @ViewBuilder
    private func focusBlock(_ index: Int) -> some View {
        let number = index + 1
        let filled = focus.isFinished || index <= completedBlocks
        Text("\(number)")
            .font(.system(size: filled ? 12.5 : 11.5, weight: filled ? .bold : .medium, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(
                filled
                    ? Color(red: 0.07, green: 0.12, blue: 0.12).opacity(0.92)
                    : Color.white.opacity(0.34)
            )
            .frame(width: 23, height: 23)
            .background(
                Circle()
                    .fill(Color.white.opacity(filled ? 0.96 : 0))
            )
            .contentShape(Circle())
    }

    // MARK: - Shortcut strip (customizable: apps, Pomodoro and other tools)

    /// The middle strip between weather and date. It defaults to the five-dot
    /// Pomodoro timer, and can hold any mix of apps (shown with their real
    /// icons) and built-in shortcuts. Right-click it — or use Settings → Bar —
    /// to add or remove shortcuts.
    @ViewBuilder
    private var shortcutsItem: some View {
        if state.barShortcuts.isEmpty {
            Button {
                guard !state.isArrangingBar else { return }
                BarPopupController.shared.dismiss(animated: false)
                state.selectedSettingsTab = .bar
                state.showSettingsWindow = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.78))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.white.opacity(0.10)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .contextMenu { shortcutAddMenuItems }
            .help("No shortcuts yet — click to customize, or right-click to add apps and shortcuts")
        } else {
            HStack(spacing: 9) {
                ForEach(state.barShortcuts) { shortcut in
                    shortcutItem(shortcut)
                }
            }
            .contentShape(Rectangle())
            .contextMenu { shortcutAddMenuItems }
            .help("Bar shortcuts — right-click to add apps, Pomodoro or other shortcuts")
        }
    }

    @ViewBuilder
    private func shortcutItem(_ shortcut: BarShortcut) -> some View {
        switch shortcut.kind {
        case .pomodoro:
            pomodoroShortcut
        case .app:
            let isRunning = runningApps.isRunning(shortcut)
            Button {
                guard !state.isArrangingBar else { return }
                ShortcutApp.open(shortcut)
            } label: {
                ZStack(alignment: .bottom) {
                    Image(nsImage: ShortcutApp.icon(for: shortcut))
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 21, height: 21)
                        .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                    // Dock-like running dot: lit while the app is running.
                    Circle()
                        .fill(Color.white.opacity(0.88))
                        .frame(width: 3, height: 3)
                        .offset(y: 4.5)
                        .opacity(isRunning ? 1 : 0)
                }
                .frame(height: 25)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button("Open \(ShortcutApp.displayName(shortcut))") { ShortcutApp.open(shortcut) }
                Button("Bring to Front") {
                    guard let app = NSWorkspace.shared.runningApplications.first(where: {
                        ($0.bundleIdentifier != nil && $0.bundleIdentifier == shortcut.bundleID)
                            || ($0.bundleURL != nil && $0.bundleURL?.path == shortcut.path)
                    }) else { return }
                    ShortcutApp.bringToFront(app, shortcut: shortcut)
                }
                .disabled(!isRunning)
                Button("Quit \(ShortcutApp.displayName(shortcut))") { ShortcutApp.quit(shortcut) }
                    .disabled(!isRunning)
                Divider()
                Button("Remove from Bar") { state.removeBarShortcut(id: shortcut.id) }
                Divider()
                shortcutAddMenuItems
            }
            .help(isRunning ? "\(ShortcutApp.displayName(shortcut)) • running — click to switch to it" : "\(ShortcutApp.displayName(shortcut)) • click to open")
        default:
            Button {
                guard !state.isArrangingBar else { return }
                performShortcut(shortcut.kind)
            } label: {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(isShortcutActive(shortcut.kind) ? 0.28 : 0.16))
                        .frame(width: 24, height: 24)
                    Image(systemName: shortcut.kind.symbol)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(barInk)
                }
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button(shortcut.kind.title) { performShortcut(shortcut.kind) }
                Button("Remove from Bar") { state.removeBarShortcut(id: shortcut.id) }
                Divider()
                shortcutAddMenuItems
            }
            .help(shortcut.kind.title)
        }
    }

    private func isShortcutActive(_ kind: BarShortcut.Kind) -> Bool {
        switch kind {
        case .media: return monitor.hasMedia && monitor.isMediaPlaying
        case .pomodoro: return focus.isRunning
        default: return false
        }
    }

    private func performShortcut(_ kind: BarShortcut.Kind) {
        switch kind {
        case .pomodoro: focus.toggle()
        case .media: monitor.mediaPlayPause()
        case .lockScreen: quick.lockScreen()
        case .missionControl: quick.openMissionControl()
        case .settings:
            BarPopupController.shared.dismiss(animated: false)
            state.showSettingsWindow = true
        case .app: break
        }
    }

    /// Right-click menu entries shared by the strip and each shortcut: add a
    /// running or chosen app icon, add a built-in shortcut, or open Settings.
    @ViewBuilder
    private var shortcutAddMenuItems: some View {
        let existing = Set(state.barShortcuts.map(\.id))
        Menu("Add App") {
            let running = ShortcutApp.runningApps(excluding: existing)
            if running.isEmpty {
                Text("All running apps are already in the bar")
            } else {
                ForEach(running) { app in
                    Button {
                        state.addBarShortcut(BarShortcut(kind: .app, bundleID: app.bundleID, name: app.name))
                    } label: {
                        Label {
                            Text(app.name)
                        } icon: {
                            Image(nsImage: app.icon)
                        }
                    }
                }
            }
            Divider()
            Button("Choose App…") { state.chooseShortcutApps() }
        }
        Menu("Add Shortcut") {
            let present = Set(state.barShortcuts.filter { $0.kind.isBuiltin }.map(\.kind))
            ForEach(BarShortcut.Kind.builtins.filter { !present.contains($0) }) { kind in
                Button {
                    state.addBarShortcut(BarShortcut(kind: kind))
                } label: {
                    Label(kind.title, systemImage: kind.symbol)
                }
            }
            if present.count == BarShortcut.Kind.builtins.count {
                Text("All built-in shortcuts are already in the bar")
            }
        }
        Divider()
        Button("Customize Bar Shortcuts…") {
            BarPopupController.shared.dismiss(animated: false)
            state.selectedSettingsTab = .bar
            state.showSettingsWindow = true
        }
    }

    // MARK: - Helpers

    private func openPopup(_ kind: BarPopupKind) {
        guard !state.isArrangingBar else { return }
        if kind == .notifications {
            NSApp.activate(ignoringOtherApps: true)
        }
        BarPopupController.shared.toggle(kind)
    }

    private func barIconButton(symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func barDate(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "EEE, dd/MM • h:mm a"
        return df.string(from: date)
    }

    private func currentInputLanguage() -> String {
        guard let inputSource = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return "us" }
        var sourceID = ""
        if let ptr = TISGetInputSourceProperty(inputSource, kTISPropertyInputSourceID) {
            sourceID = Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
        }
        let lowered = sourceID.lowercased()
        // Friendly two-letter codes for common layouts.
        let known: [(String, String)] = [
            ("abc-azerty", "fr"), ("azerty", "fr"), ("french", "fr"),
            ("british", "gb"), ("british-pc", "gb"),
            ("german", "de"), ("spanish", "es"), ("italian", "it"),
            ("portuguese", "pt"), ("russian", "ru"), ("korean", "ko"),
            ("japanese", "ja"), ("pinyin", "zh"), ("stroke", "zh"),
            ("arabic", "ar"), ("hebrew", "he"), ("thai", "th"),
            ("abc", "us"), ("us", "us")
        ]
        for (needle, code) in known where lowered.contains(needle) {
            return code
        }
        if let ptr = TISGetInputSourceProperty(inputSource, kTISPropertyInputSourceLanguages),
           let languages = Unmanaged<CFArray>.fromOpaque(ptr).takeUnretainedValue() as? [String],
           let first = languages.first, !first.isEmpty {
            return String(first.prefix(2)).lowercased()
        }
        if let last = sourceID.split(separator: ".").last {
            let code = String(last).lowercased()
            return String(code.prefix(2))
        }
        return "us"
    }
}

/// Dotted leader line matching the reference bar.
private struct DottedLeader: View {
    var dash: [CGFloat] = [0.4, 4.6]
    var lineWidth: CGFloat = 1.4
    var dotColor: Color = Color.white.opacity(0.38)

    var body: some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height / 2))
            path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            context.stroke(
                path,
                with: .color(dotColor),
                style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, dash: dash)
            )
        }
        .allowsHitTesting(false)
    }
}

/// Battery-shaped percentage capsule from the reference frame: rounded body
/// filled from the left up to the current charge, the number printed inside
/// and a small terminal nub on the trailing edge.
private struct BatteryCapsule: View {
    let percent: Int
    let charging: Bool
    var warm: Bool = false

    var body: some View {
        let level = max(0, min(100, percent))
        let width: CGFloat = 29
        let height: CGFloat = 17
        let ink = warm ? Color(red: 0.95, green: 0.88, blue: 0.82) : Color(red: 0.12, green: 0.14, blue: 0.14).opacity(0.92)
        let nub = warm ? Color(red: 0.31, green: 0.22, blue: 0.15).opacity(0.82) : Color.white.opacity(0.62)

        HStack(spacing: 1.8) {
            ZStack(alignment: .leading) {
                if warm {
                    // Inverted espresso battery pill sitting cleanly inside the cream/peach capsule
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(Color(red: 0.31, green: 0.22, blue: 0.15).opacity(0.45))
                    Rectangle()
                        .fill(Color(red: 0.31, green: 0.22, blue: 0.15))
                        .frame(width: max(4, width * CGFloat(level) / 100.0))
                } else {
                    RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                        .fill(
                            LinearGradient(
                                stops: [
                                    .init(color: Color.white.opacity(charging ? 0.96 : 0.92), location: 0.0),
                                    .init(color: Color.white.opacity(charging ? 0.86 : 0.80), location: 0.55),
                                    .init(color: Color.white.opacity(charging ? 0.72 : 0.60), location: 1.0)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                }
                Text("\(level)")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ink)
                    .frame(width: width, height: height, alignment: .center)
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .strokeBorder(warm ? Color(red: 0.31, green: 0.22, blue: 0.15).opacity(0.6) : Color.white.opacity(0.45), lineWidth: 0.7)
            )
            RoundedRectangle(cornerRadius: 1.0, style: .continuous)
                .fill(nub)
                .frame(width: 1.8, height: 7.5)
        }
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery \(level) percent\(charging ? ", charging" : "")")
    }
}

/// The dotted leader when audio is playing: 24 small rounded volume bars
/// driven purely by Core Animation (`transform.scale.y`) on the GPU compositor.
/// Zero SwiftUI invalidations, zero AppKit layout flushes, and zero main-thread
/// wakeups while audio plays.
private struct LeaderEqualizer: NSViewRepresentable {
    var width: CGFloat = 120
    var height: CGFloat = 12
    var tint: Color = Color.white.opacity(0.82)

    func makeNSView(context: Context) -> LeaderEqualizerNSView {
        let view = LeaderEqualizerNSView(width: width, height: height, color: NSColor(tint))
        view.setContentHuggingPriority(.required, for: .horizontal)
        view.setContentHuggingPriority(.required, for: .vertical)
        return view
    }

    func updateNSView(_ nsView: LeaderEqualizerNSView, context: Context) {
        nsView.configure(width: width, height: height, color: NSColor(tint))
    }
}

private final class LeaderEqualizerNSView: NSView {
    private static let count = 24
    private static let barWidth: CGFloat = 1.8

    private var barLayers: [CALayer] = []
    private var currentWidth: CGFloat
    private var currentHeight: CGFloat
    private var currentColor: NSColor

    init(width: CGFloat, height: CGFloat, color: NSColor) {
        self.currentWidth = width
        self.currentHeight = height
        self.currentColor = color
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: height))
        wantsLayer = true
        layer?.masksToBounds = false
        buildBars()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize {
        NSSize(width: currentWidth, height: currentHeight)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func configure(width: CGFloat, height: CGFloat, color: NSColor) {
        let needsLayout = (width != currentWidth || height != currentHeight)
        currentWidth = width
        currentHeight = height
        currentColor = color

        let cgColor = color.cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for bar in barLayers {
            bar.backgroundColor = cgColor
        }
        CATransaction.commit()

        if needsLayout {
            invalidateIntrinsicContentSize()
            layoutBars()
        }
    }

    override func layout() {
        super.layout()
        layoutBars()
    }

    private func buildBars() {
        guard let root = layer else { return }
        let cgColor = currentColor.cgColor
        for index in 0..<Self.count {
            let bar = CALayer()
            bar.backgroundColor = cgColor
            bar.cornerRadius = Self.barWidth / 2
            bar.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            root.addSublayer(bar)
            barLayers.append(bar)

            let anim = CABasicAnimation(keyPath: "transform.scale.y")
            let minScale = CGFloat(0.18 + Double((index * 3) % 5) * 0.03)
            let maxScale = CGFloat(0.72 + Double((index * 5) % 4) * 0.09)
            anim.fromValue = minScale
            anim.toValue = maxScale
            anim.duration = 0.36 + Double((index * 7) % 11) * 0.048
            anim.autoreverses = true
            anim.repeatCount = .infinity
            anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            anim.timeOffset = Double(index) * 0.17
            anim.isRemovedOnCompletion = false
            bar.add(anim, forKey: "pulse")
        }
        layoutBars()
    }

    private func layoutBars() {
        let pitch = currentWidth / CGFloat(Self.count)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in barLayers.enumerated() {
            let x = CGFloat(index) * pitch + pitch / 2
            bar.bounds = CGRect(x: 0, y: 0, width: Self.barWidth, height: currentHeight)
            bar.position = CGPoint(x: x, y: currentHeight / 2)
        }
        CATransaction.commit()
    }
}

/// Native context menu for the top-bar Power button (works reliably inside
/// non-activating NSPanel without requiring Accessibility permissions).
@MainActor
final class PowerMenuPresenter: NSObject {
    static let shared = PowerMenuPresenter()

    static func present() {
        let menu = NSMenu()

        let lock = NSMenuItem(title: "Lock Screen", action: #selector(lockAction), keyEquivalent: "")
        lock.target = shared
        lock.image = NSImage(systemSymbolName: "lock.fill", accessibilityDescription: "Lock Screen")
        menu.addItem(lock)

        let sleep = NSMenuItem(title: "Sleep", action: #selector(sleepAction), keyEquivalent: "")
        sleep.target = shared
        sleep.image = NSImage(systemSymbolName: "moon.fill", accessibilityDescription: "Sleep")
        menu.addItem(sleep)

        menu.addItem(.separator())

        let restart = NSMenuItem(title: "Restart…", action: #selector(restartAction), keyEquivalent: "")
        restart.target = shared
        restart.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Restart")
        menu.addItem(restart)

        let shutDown = NSMenuItem(title: "Shut Down…", action: #selector(shutDownAction), keyEquivalent: "")
        shutDown.target = shared
        shutDown.image = NSImage(systemSymbolName: "power", accessibilityDescription: "Shut Down")
        menu.addItem(shutDown)

        let mouse = NSEvent.mouseLocation
        menu.popUp(positioning: nil, at: NSPoint(x: mouse.x - 12, y: mouse.y - 16), in: nil)
    }

    @objc private func lockAction() { QuickSystem.shared.lockScreen() }
    @objc private func sleepAction() { QuickSystem.shared.sleepSystem() }
    @objc private func restartAction() { QuickSystem.shared.restartSystem() }
    @objc private func shutDownAction() { QuickSystem.shared.shutDownSystem() }
}

/// Simple Bluetooth rune (SF Symbols has no `bluetooth` glyph).
struct BluetoothGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var path = Path()
        path.move(to: CGPoint(x: w * 0.42, y: h * 0.02))
        path.addLine(to: CGPoint(x: w * 0.42, y: h * 0.98))
        path.move(to: CGPoint(x: w * 0.42, y: h * 0.02))
        path.addLine(to: CGPoint(x: w * 0.88, y: h * 0.30))
        path.addLine(to: CGPoint(x: w * 0.12, y: h * 0.70))
        path.move(to: CGPoint(x: w * 0.42, y: h * 0.98))
        path.addLine(to: CGPoint(x: w * 0.88, y: h * 0.70))
        path.addLine(to: CGPoint(x: w * 0.12, y: h * 0.30))
        return path
    }
}
