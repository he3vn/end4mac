import AppKit
import Combine
import Darwin
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Shared styling

private let widgetCardColor = Color(red: 64.0 / 255.0, green: 78.0 / 255.0, blue: 78.0 / 255.0)
private let widgetDarkInk = Color(red: 0.16, green: 0.22, blue: 0.22)
private let widgetCardRadius: CGFloat = 24

// Palette note: every widget reads its card color and inks from ShellState
// (`widgetBackgroundColor`, `widgetInkPrimary/Secondary/Tertiary`, `widgetAccentColor`)
// so the color wells in Settings restyle the whole desktop, not just the User Card.

enum WidgetAssets {
    static let circleAvatar: NSImage? = load("circle-avatar")
    static let userAvatar: NSImage? = load("user-avatar")
    static let userCardBackdrop: NSImage? = load("usercard-backdrop")

    private static func load(_ name: String) -> NSImage? {
        if let url = Bundle.main.url(forResource: name, withExtension: "png"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        // Development fallback when running the raw binary from the source tree.
        let devPaths = [
            "End4Mac/Resources/\(name).png",
            "Resources/\(name).png"
        ]
        for path in devPaths where FileManager.default.fileExists(atPath: path) {
            if let image = NSImage(contentsOfFile: path) { return image }
        }
        return nil
    }
}

private struct WidgetCardModifier: ViewModifier {
    var cornerRadius: CGFloat = widgetCardRadius
    var tint: Color = .clear

    func body(content: Content) -> some View {
        content
            .background(
                ZStack {
                    if ShellState.shared.transparencyEnabled {
                        VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                        ShellState.shared.widgetBackgroundColor.opacity(0.94)
                    } else {
                        // Transparency off: solid widget cards.
                        ShellState.shared.widgetBackgroundColor
                    }
                    tint
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.05), lineWidth: 1)
            )
    }
}

private extension View {
    func widgetCard(cornerRadius: CGFloat = widgetCardRadius, tint: Color = .clear) -> some View {
        modifier(WidgetCardModifier(cornerRadius: cornerRadius, tint: tint))
    }
}

// MARK: - Desktop widgets (free-form, one panel per widget)

/// Every desktop widget is its own little window, so each one (the whole CPU
/// tile, the RAM tile, the battery tile, the clock, media, weather, the user
/// card, world clock, converter) can be dragged wherever the person likes.
enum DesktopWidgetID: String, CaseIterable, Identifiable {
    case userCard, worldClock, imageConverter, clock, media, weather, cpu, ram, battery, calendar, avatar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .userCard: return "User Card"
        case .worldClock: return "World Clock"
        case .imageConverter: return "Image Converter"
        case .clock: return "Clock"
        case .media: return "Media"
        case .weather: return "Weather"
        case .cpu: return "CPU"
        case .ram: return "RAM"
        case .battery: return "Battery"
        case .calendar: return "Calendar"
        case .avatar: return "Avatar"
        }
    }

    var widgetKind: WidgetKind {
        switch self {
        case .userCard: return .userCard
        case .worldClock: return .worldClock
        case .imageConverter: return .imageConverter
        case .clock: return .clock
        case .media: return .media
        case .weather: return .weather
        case .cpu: return .cpu
        case .ram: return .ram
        case .battery: return .battery
        case .calendar: return .calendar
        case .avatar: return .avatar
        }
    }

    /// Size in 1080p design points.
    var designSize: CGSize {
        switch self {
        case .userCard: return CGSize(width: 276, height: 372)
        case .worldClock, .imageConverter, .calendar: return CGSize(width: 276, height: 244)
        case .clock: return CGSize(width: 420, height: 300)
        case .media: return CGSize(width: 420, height: 114)
        case .weather: return CGSize(width: 420, height: 116)
        case .cpu, .ram, .battery: return CGSize(width: 132, height: 118)
        case .avatar: return CGSize(width: 136, height: 136)
        }
    }

    /// Default top-left corner in 1080p design points (x from the left edge,
    /// y from the top of the screen).
    var defaultTopLeft: CGPoint {
        switch self {
        case .userCard: return CGPoint(x: 24, y: 48)
        case .worldClock: return CGPoint(x: 24, y: 432)
        case .imageConverter: return CGPoint(x: 24, y: 696)
        case .clock: return CGPoint(x: 1476, y: 372)
        case .media: return CGPoint(x: 1476, y: 684)
        case .weather: return CGPoint(x: 1476, y: 816)
        case .cpu: return CGPoint(x: 1476, y: 948)
        case .ram: return CGPoint(x: 1620, y: 948)
        case .battery: return CGPoint(x: 1764, y: 948)
        case .calendar: return CGPoint(x: 1186, y: 804)
        case .avatar: return CGPoint(x: 340, y: 48)
        }
    }
}

/// Hosts one desktop widget inside its own borderless panel. While positions
/// are unlocked (Free mode) pressing anywhere on the widget and dragging moves
/// just that widget — no grip or handle needed. Buttons still click normally;
/// only a real drag moves the panel. The position is saved when the drag ends.
struct DesktopWidgetPanelView: View {
    @Bindable var state = ShellState.shared
    var monitor = SystemMonitor.shared
    let id: DesktopWidgetID
    @State private var now = Date()
    @State private var panelWindow: NSWindow?
    @State private var dragStartOrigin: CGPoint?
    @State private var dragStartMouse: CGPoint?
    private let clockTimer = Timer.publish(every: 15, on: .main, in: .common).autoconnect()
    /// Only widgets that display a live clock need the minute tick; the other
    /// panels stay completely idle (no per-widget timer wakeups).
    private var needsClockTick: Bool {
        switch id {
        case .clock, .worldClock, .calendar, .userCard: return true
        default: return false
        }
    }

    var body: some View {
        let theme = state.theme
        let activeDesignSize = state.activeDesignSize(for: id)
        content(theme: theme)
            .frame(width: activeDesignSize.width, height: activeDesignSize.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .background(WidgetWindowReader { window in
                if panelWindow !== window { panelWindow = window }
            })
            .contextMenu {
                Button("Desktop Menu…") {
                    DesktopMenuController.shared.show(at: NSEvent.mouseLocation)
                }
                Button(state.lockWidgetPositions ? "Unlock Widgets" : "Lock Widgets") {
                    state.lockWidgetPositions.toggle()
                }
                Divider()
                Button("End4Mac Settings…") {
                    state.showSettingsWindow = true
                }
            }
            .highPriorityGesture(widgetDragGesture, including: state.lockWidgetPositions ? .none : .all)
            .onReceive(clockTimer) { date in
                guard needsClockTick else { return }
                let cal = Calendar.current
                if !cal.isDate(date, equalTo: now, toGranularity: .minute) {
                    now = date
                }
            }
    }

    /// Dragging anywhere on an unlocked widget moves its panel by the drag
    /// distance. The delta comes from the pointer's screen position rather
    /// than the gesture's window-relative translation: moving the panel
    /// under the cursor used to feed back into the next drag sample and made
    /// the widget twitch around the pointer. `minimumDistance` keeps ordinary
    /// clicks on buttons working.
    private var widgetDragGesture: some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { _ in
                guard !state.lockWidgetPositions, let panelWindow else { return }
                let mouse = NSEvent.mouseLocation
                if dragStartOrigin == nil {
                    dragStartOrigin = panelWindow.frame.origin
                    dragStartMouse = mouse
                    return
                }
                guard let origin = dragStartOrigin, let startMouse = dragStartMouse else { return }
                panelWindow.setFrameOrigin(CGPoint(
                    x: origin.x + (mouse.x - startMouse.x),
                    y: origin.y + (mouse.y - startMouse.y)
                ))
            }
            .onEnded { _ in
                dragStartOrigin = nil
                dragStartMouse = nil
            }
    }

    @ViewBuilder
    private func content(theme: MaterialTheme) -> some View {
        if state.roseStyleEnabled {
            roseContent(theme: theme)
        } else if state.glassStyleEnabled {
            glassContent(theme: theme)
        } else {
            switch id {
            case .userCard:
            if state.userCardCompactStyle {
                UserCardWidget(theme: theme, state: state, monitor: monitor)
                    .frame(width: 276, height: 244, alignment: .topLeading)
                    .clipShape(RoundedRectangle(cornerRadius: widgetCardRadius, style: .continuous))
            } else {
                ZStack(alignment: .topLeading) {
                    BigCircleAvatarView(state: state)
                        .frame(width: 276, height: 276)
                    UserCardWidget(theme: theme, state: state, monitor: monitor)
                        .offset(y: 120)
                }
            }
        case .worldClock:
            WorldClockWidget(theme: theme, now: now, city: monitor.cityDisplay)
        case .imageConverter:
            ImageConverterWidget(theme: theme, state: state)
        case .clock:
            BigClockWidget(theme: theme, now: now)
        case .media:
            MediaWidget(theme: theme)
        case .weather:
            WeatherWidget(theme: theme, monitor: monitor)
        case .calendar:
            CalendarWidget(theme: theme, now: now)
        case .cpu:
            ResourceTileWidget(
                title: "CPU",
                value: "\(monitor.cpuPercent)%",
                shape: "hexagon.fill",
                icon: "waveform.path",
                tint: .clear
            )
        case .ram:
            ResourceTileWidget(
                title: "RAM",
                value: "\(monitor.ramPercent)%",
                shape: "seal.fill",
                icon: "memorychip",
                tint: Color(red: 0.42, green: 0.30, blue: 0.36).opacity(0.12)
            )
        case .battery:
            ResourceTileWidget(
                title: "Battery",
                value: monitor.hasBattery ? "\(monitor.batteryPercent)%" : "AC",
                shape: "seal.fill",
                icon: monitor.isCharging ? "bolt.fill" : "battery.75",
                tint: Color(red: 0.22, green: 0.40, blue: 0.42).opacity(0.12)
            )
        case .avatar:
            EmptyView()
            }
        }
    }

    @ViewBuilder
    private func roseContent(theme: MaterialTheme) -> some View {
        switch id {
        case .userCard: RoseUserCardWidget(theme: theme, state: state, monitor: monitor)
        case .worldClock: RoseWorldClockWidget(now: now, city: monitor.cityDisplay)
        case .imageConverter: RoseImageConverterWidget(theme: theme, state: state)
        case .clock: RoseBigClockWidget(now: now)
        case .media: RoseMediaWidget(theme: theme, monitor: monitor)
        case .weather: RoseWeatherWidget(theme: theme, monitor: monitor)
        case .calendar: RoseCalendarWidget(now: now)
        case .cpu: RoseResourceTileWidget(title: "CPU", value: "\(monitor.cpuPercent)%", icon: "waveform.path")
        case .ram: RoseResourceTileWidget(title: "RAM", value: "\(monitor.ramPercent)%", icon: "memorychip")
        case .battery:
            RoseResourceTileWidget(
                title: "Battery",
                value: monitor.hasBattery ? "\(monitor.batteryPercent)%" : "AC",
                icon: monitor.isCharging ? "bolt.fill" : "battery.75"
            )
        case .avatar: RoseAvatarWidget(state: state)
        }
    }

    @ViewBuilder
    private func glassContent(theme: MaterialTheme) -> some View {
        switch id {
        case .userCard: GlassUserCardWidget(theme: theme, state: state, monitor: monitor)
        case .worldClock: GlassWorldClockWidget(now: now)
        case .imageConverter: ImageConverterWidget(theme: theme, state: state)
        case .clock: GlassBigClockWidget(now: now)
        case .media: GlassMediaWidget(theme: theme, monitor: monitor)
        case .weather: GlassWeatherWidget(theme: theme, monitor: monitor)
        case .calendar: GlassCalendarTileWidget(now: now)
        case .cpu:
            GlassResourceTileWidget(title: "CPU", value: "\(monitor.cpuPercent)%", icon: "waveform.path")
        case .ram:
            GlassResourceTileWidget(title: "RAM", value: "\(monitor.ramPercent)%", icon: "memorychip")
        case .battery:
            GlassResourceTileWidget(
                title: "Battery",
                value: monitor.hasBattery ? "\(monitor.batteryPercent)%" : "AC",
                icon: monitor.isCharging ? "bolt.fill" : "battery.75"
            )
        case .avatar:
            GlassAvatarWidget(state: state)
        }
    }
}

/// Fits a widget's 1080p design onto smaller displays.
struct ScaledWidgetPanel: View {
    @Bindable var state = ShellState.shared
    let id: DesktopWidgetID
    let scale: CGFloat

    var body: some View {
        let designSize = state.activeDesignSize(for: id)
        DesktopWidgetPanelView(id: id)
            .frame(width: designSize.width, height: designSize.height, alignment: .topLeading)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: designSize.width * scale, height: designSize.height * scale, alignment: .topLeading)
    }
}

/// Hands the SwiftUI view its hosting `NSWindow` so a drag inside the widget
/// can move the panel that holds it.
private struct WidgetWindowReader: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> ReaderView {
        ReaderView()
    }

    func updateNSView(_ nsView: ReaderView, context: Context) {
        nsView.onWindow = onWindow
        nsView.resolve()
    }

    final class ReaderView: NSView {
        var onWindow: ((NSWindow) -> Void)?
        private weak var reported: NSWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            resolve()
        }

        func resolve() {
            guard let window, window !== reported else { return }
            reported = window
            let callback = onWindow
            let resolved = window
            DispatchQueue.main.async {
                callback?(resolved)
            }
        }
    }
}

struct ToastOverlayView: View {
    @Bindable var state = ShellState.shared

    var body: some View {
        if let toast = state.activeToast {
            ToastPillView(toast: toast, theme: state.theme) {
                state.dismissActiveToast()
            }
        }
    }
}

// MARK: - User card

private struct BigCircleAvatarView: View {
    var state: ShellState

    var body: some View {
        Group {
            if let image = state.userCardCircleImage {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else if let path = state.effectiveWallpaperPath,
                      let image = NSImage(contentsOfFile: path) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Circle().fill(Color.black.opacity(0.25))
            }
        }
        .frame(width: 276, height: 276)
        .clipShape(Circle())
    }
}

private struct UserCardWidget: View {
    let theme: MaterialTheme
    var state: ShellState
    var monitor: SystemMonitor

    private var userDisplay: String {
        let custom = state.userCardName.trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? monitor.usernameAtHost : custom
    }
    private var quipDisplay: String {
        let custom = state.descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? monitor.weatherQuip : custom
    }
    /// The line under the name: a custom status if one was typed, otherwise
    /// the live time since boot (Uptime) or the macOS version (Distro) —
    /// the Settings → Quick → "Description text" choice.
    private var uptimeDisplay: String {
        let custom = state.userCardStatus.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty { return custom }
        return state.statusMode == "Uptime" ? monitor.uptimeText : monitor.macOSVersion
    }

    var body: some View {
        let compact = state.userCardCompactStyle
        let h: CGFloat = compact ? 244 : 252
        ZStack(alignment: .topLeading) {
            backdrop(height: h)
            contentBox(height: compact ? 168 : 154, offsetY: compact ? 62 : 80)
            avatarAndName(offsetY: compact ? 32 : 48)
        }
        .frame(width: 276, height: h, alignment: .topLeading)
    }

    private func backdrop(height: CGFloat) -> some View {
        ZStack(alignment: .top) {
            VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
            if state.userCardCircleImagePath != nil, let image = state.userCardCircleImage {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: 276, height: height)
                    .blur(radius: 28)
                    .saturation(1.15)
            } else if let image = WidgetAssets.userCardBackdrop {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: 276, height: height)
            } else if let image = WidgetAssets.circleAvatar {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 276, height: 276)
                    .scaleEffect(1.12, anchor: .top)
                    .blur(radius: 26)
                    .saturation(1.25)
                    .offset(y: -120)
                    .opacity(0.95)
            }
            state.userCardBackgroundColor.opacity(0.12)
        }
        .frame(width: 276, height: height)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: widgetCardRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: widgetCardRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.05), lineWidth: 1)
        )
    }

    private func contentBox(height: CGFloat, offsetY: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(state.userCardBackgroundColor.opacity(0.93))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.05), lineWidth: 1)
                )

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "cloud")
                        .font(.system(size: 13, weight: .medium))
                    Text("• \(quipDisplay)")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(state.widgetInkSecondary)
                .padding(.top, 55)

                Spacer(minLength: 0)
                actionButtons
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
        }
        .frame(width: 240, height: height)
        .offset(x: 18, y: offsetY)
    }

    private var actionButtons: some View {
        HStack(spacing: 8) {
            Button(action: lockScreen) {
                HStack(spacing: 6) {
                    Image(systemName: "lock")
                        .font(.system(size: 14, weight: .medium))
                    Text("Lock")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(state.userCardAccentInk)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(state.userCardAccentColor)
                .clipShape(Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Lock Screen")

            Button {
                state.showSettingsWindow = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(state.widgetInkSecondary)
                    .frame(width: 40, height: 40)
                    .overlay(Circle().strokeBorder(state.widgetInkSecondary.opacity(0.75), lineWidth: 1))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("End4Mac Settings")

            Button(action: shutdown) {
                Image(systemName: "power")
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(state.widgetInkSecondary)
                    .frame(width: 40, height: 40)
                    .overlay(Circle().strokeBorder(state.widgetInkSecondary.opacity(0.75), lineWidth: 1))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Shut Down…")
        }
    }

    private func avatarAndName(offsetY: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 13) {
            ZStack {
                Circle()
                    .fill(Color(red: 0.64, green: 0.72, blue: 0.70).opacity(0.85))
                    .frame(width: 74, height: 74)
                if let image = state.userCardAvatarImage {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: 70, height: 70)
                        .saturation(state.userCardAvatarImagePath == nil ? 0.82 : 1.0)
                        .brightness(state.userCardAvatarImagePath == nil ? -0.05 : 0.0)
                        .clipShape(Circle())
                } else {
                    Circle()
                        .fill(Color.white.opacity(0.16))
                        .frame(width: 68, height: 68)
                        .overlay(
                            Image(systemName: "person.fill")
                                .font(.system(size: 26))
                                .foregroundStyle(Color.white.opacity(0.8))
                        )
                }
            }
            .frame(width: 74, height: 74)

            VStack(alignment: .leading, spacing: 3) {
                Text(userDisplay)
                    .font(.system(size: 14.5, weight: .medium, design: .rounded))
                    .foregroundStyle(state.widgetInkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(uptimeDisplay)
                    .font(.system(size: 11.5, weight: .regular, design: .rounded))
                    .foregroundStyle(state.widgetInkFaint)
                    .lineLimit(1)
            }
            .padding(.top, 41)

            Spacer(minLength: 0)
        }
        .frame(width: 224, alignment: .leading)
        .offset(x: 34, y: offsetY)
    }

    private func lockScreen() {
        typealias LockFunction = @convention(c) () -> Int32
        if let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_NOW) {
            if let symbol = dlsym(handle, "SACLockScreenImmediate") {
                let lock = unsafeBitCast(symbol, to: LockFunction.self)
                _ = lock()
                return
            }
            dlclose(handle)
        }
        // Fallback: Ctrl+Cmd+Q triggers macOS Lock Screen.
        runAppleScript("tell application \"System Events\" to keystroke \"q\" using {control down, command down}")
    }

    private func shutdown() {
        runAppleScript("tell application \"System Events\" to shut down")
    }

    private func runAppleScript(_ source: String) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = ["-e", source]
        try? task.run()
    }
}

// MARK: - World clock

private struct WorldClockWidget: View {
    let theme: MaterialTheme
    let now: Date
    let city: String

    private var cities: [WorldClockCity] {
        ShellState.shared.worldClockCities
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "mappin")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(ShellState.shared.widgetInkPrimary)
                Text(city)
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(ShellState.shared.widgetInkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer()
                Button {
                    ShellState.shared.showSettingsWindow = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 13, weight: .regular))
                        .foregroundStyle(ShellState.shared.widgetInkTertiary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("World Clock settings")
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)

            Text(timeString(now, tz: .current, format: "h:mm a"))
                .font(.system(size: 40, weight: .bold, design: .rounded))
                .foregroundStyle(ShellState.shared.widgetInkPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 12)
                .padding(.top, 10)

            Text(timeString(now, tz: .current, format: "EEEE, MMMM d yyyy"))
                .font(.system(size: 12, weight: .regular, design: .rounded))
                .foregroundStyle(ShellState.shared.widgetInkTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, 12)
                .padding(.top, 1)

            VStack(spacing: 14) {
                ForEach(Array(stride(from: 0, to: min(cities.count, 4), by: 2)), id: \.self) { row in
                    HStack(alignment: .top, spacing: 18) {
                        ForEach(0..<2, id: \.self) { column in
                            let index = row + column
                            if index < cities.count {
                                tzCell(cities[index])
                                    .frame(width: 107, alignment: .leading)
                            } else {
                                Spacer().frame(width: 107)
                            }
                        }
                    }
                }
            }
            .padding(.leading, 22)
            .padding(.top, 14)

            Spacer(minLength: 0)
        }
        .frame(width: 276, height: 244)
        .widgetCard()
    }

    private func tzCell(_ city: WorldClockCity) -> some View {
        let tz = TimeZone(identifier: city.timeZoneID) ?? .current
        let localHour = Calendar.current.dateComponents(in: tz, from: now).hour ?? 12
        let isNight = localHour < 6 || localHour >= 18
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 0) {
                Text(city.name)
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(ShellState.shared.widgetInkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 4)
                Text(offsetString(tz, date: now))
                    .font(.system(size: 8, weight: .medium, design: .rounded))
                    .foregroundStyle(ShellState.shared.widgetInkTertiary)
                    .lineLimit(1)
            }
            HStack(spacing: 5) {
                Text(timeString(now, tz: tz, format: "hh:mm a"))
                    .font(.system(size: 18.5, weight: .bold, design: .rounded))
                    .foregroundStyle(ShellState.shared.widgetInkPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Image(systemName: isNight ? "moon.fill" : "sun.max.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(ShellState.shared.widgetInkTertiary)
            }
        }
    }

    private func offsetString(_ tz: TimeZone, date: Date) -> String {
        let seconds = tz.secondsFromGMT(for: date)
        let sign = seconds >= 0 ? "+" : "-"
        let absolute = abs(seconds)
        let hours = absolute / 3600
        let minutes = (absolute % 3600) / 60
        if minutes == 0 { return "UTC\(sign)\(hours)" }
        return String(format: "UTC%@%d:%02d", sign, hours, minutes)
    }

    private func timeString(_ date: Date, tz: TimeZone, format: String) -> String {
        let df = DateFormatter()
        df.timeZone = tz
        df.dateFormat = format
        return df.string(from: date)
    }
}

// MARK: - Image converter

private struct ImageConverterWidget: View {
    let theme: MaterialTheme
    var state: ShellState
    @State private var isTargeted = false
    @State private var isConverting = false

    private var format: ImageOutputFormat {
        ImageOutputFormat(rawValue: state.converterFormat) ?? .png
    }

    var body: some View {
        if state.glassStyleEnabled {
            glassBody
        } else {
            legacyBody
        }
    }

    /// Preset 3 glass converter card measured from frame_010.jpg: 277x251,
    /// Rubik format header, 24pt-radius drop zone, large footer.
    private var glassBody: some View {
        let ink = Color(red: 226.0 / 255, green: 228.0 / 255, blue: 236.0 / 255)
        let secondary = Color(red: 0.72, green: 0.74, blue: 0.80)
        return VStack(spacing: 0) {
            Text("PNG JPG WEBP AVIF BMP PDF TIFF")
                .font(GlassFont.rubik(14.2, .regular))
                .tracking(0.2)
                .foregroundStyle(secondary.opacity(0.40))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 18)

            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color.white.opacity(0.015))
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(
                        Color.white.opacity(isTargeted ? 0.95 : 0.50),
                        lineWidth: isTargeted ? 1.8 : 1.2
                    )

                VStack(spacing: 3) {
                    Group {
                        if isConverting {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 24, weight: .regular))
                                .foregroundStyle(ink.opacity(0.84))
                        } else {
                            ConverterPhotoGlyph(color: ink.opacity(0.86))
                                .frame(width: 26, height: 26)
                        }
                    }
                    .frame(height: 30)
                    .offset(y: -5)
                    VStack(spacing: 1) {
                        Text(isConverting ? "Converting…" : "Drop image(s) here")
                        Text("to convert to .\(format.rawValue)")
                    }
                    .font(GlassFont.rubik(15, .regular))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(ink.opacity(0.34))
                }
                .offset(y: 7)
            }
            .frame(height: 144)
            .padding(.horizontal, 17)
            .padding(.top, 13)
            .contentShape(Rectangle())
            .onTapGesture {
                pickFiles()
            }
            .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
                handleDrop(providers)
                return true
            }

            Spacer(minLength: 0)

            HStack(spacing: 0) {
                Text("Convert to:")
                    .font(GlassFont.rubik(15.2, .regular))
                    .foregroundStyle(ink.opacity(0.46))
                    .fixedSize()
                    .frame(width: 101, alignment: .leading)
                Menu {
                    ForEach(ImageOutputFormat.allCases) { option in
                        Button {
                            state.converterFormat = option.rawValue
                        } label: {
                            if option == format {
                                Label(option.rawValue, systemImage: "checkmark")
                            } else {
                                Text(option.rawValue)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 15) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 16.5, weight: .regular))
                            .frame(width: 18, height: 18)
                        Text(format.rawValue)
                            .font(GlassFont.rubik(14.0, .bold))
                            .padding(.leading, 6)
                    }
                    .foregroundStyle(ink.opacity(0.88))
                    .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Choose output format")
                .frame(width: 109, alignment: .leading)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(secondary.opacity(0.72))
                    .frame(width: 10, alignment: .center)
            }
            .padding(.leading, 20)
            .padding(.trailing, 37)
            .padding(.bottom, 22)
        }
        .frame(width: 277, height: 251)
        .midnightGlassCard(cornerRadius: 32)
    }

    private var legacyBody: some View {
        VStack(spacing: 0) {
            Text("PNG • JPG • WEBP • AVIF • HEIC • BMP • GIF • PDF • TIFF")
                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                .foregroundStyle(ShellState.shared.widgetInkTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 17)

            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(
                        isTargeted ? ShellState.shared.widgetInkPrimary : ShellState.shared.widgetInkSecondary.opacity(0.85),
                        lineWidth: 1.2
                    )

                VStack(spacing: 8) {
                    Image(systemName: isConverting ? "arrow.triangle.2.circlepath" : "photo")
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(ShellState.shared.widgetInkSecondary)
                    Text(isConverting ? "Converting…" : "Drop image(s) here\nto convert to .\(format.rawValue)")
                        .font(.system(size: 13, weight: .regular, design: .rounded))
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                        .foregroundStyle(ShellState.shared.widgetInkSecondary)
                    Text("or click to choose files")
                        .font(.system(size: 9.5, weight: .regular, design: .rounded))
                        .foregroundStyle(ShellState.shared.widgetInkTertiary)
                }
                .offset(y: 10)
            }
            .frame(height: 120)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .contentShape(Rectangle())
            .onTapGesture {
                pickFiles()
            }
            .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
                handleDrop(providers)
                return true
            }

            Spacer(minLength: 0)

            HStack(spacing: 0) {
                Text("Convert to:")
                    .font(.system(size: 13, weight: .regular, design: .rounded))
                    .foregroundStyle(ShellState.shared.widgetInkSecondary)
                Spacer()
                Menu {
                    ForEach(ImageOutputFormat.allCases) { option in
                        Button {
                            state.converterFormat = option.rawValue
                        } label: {
                            if option == format {
                                Label(option.rawValue, systemImage: "checkmark")
                            } else {
                                Text(option.rawValue)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 12, weight: .semibold))
                        Text(format.rawValue)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .padding(.leading, 8)
                    }
                    .foregroundStyle(ShellState.shared.widgetInkPrimary)
                    .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Choose output format")
            }
            .padding(.leading, 20)
            .padding(.trailing, 36)
            .padding(.bottom, 24)
        }
        .frame(width: 276, height: 244)
        .widgetCard()
    }

    private func pickFiles() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .pdf]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK {
            convertAll(panel.urls)
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                    guard let data, let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                    Task { @MainActor in
                        convertAll([url])
                    }
                }
            } else {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in
                        convertAll([url])
                    }
                }
            }
        }
    }

    private func convertAll(_ urls: [URL]) {
        let target = format
        let files = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !files.isEmpty, !isConverting else { return }
        isConverting = true
        Task.detached(priority: .userInitiated) {
            var converted = 0
            var firstError: String?
            for url in files {
                do {
                    _ = try ImageConverter.convert(url: url, to: target)
                    converted += 1
                } catch {
                    if firstError == nil { firstError = error.localizedDescription }
                }
            }
            await MainActor.run {
                isConverting = false
                if converted > 0 {
                    state.showToast(
                        title: "Converted to \(target.rawValue)",
                        subtitle: converted == 1 ? files[0].deletingPathExtension().lastPathComponent : "\(converted) images saved next to the originals",
                        icon: "photo.on.rectangle"
                    )
                }
                if let firstError {
                    state.showToast(title: "Conversion failed", subtitle: firstError, icon: "exclamationmark.triangle")
                }
            }
        }
    }
}

// MARK: - Big clock

private struct BigClockWidget: View {
    let theme: MaterialTheme
    let now: Date

    var body: some View {
        let hour = format("hh")
        let minute = format("mm")
        let monthDay = format("MMM EEE").uppercased()
        let day = format("dd")
        let compact = ShellState.shared.clockCompactStyle

        if ShellState.shared.glassStyleEnabled {
            GlassBigClockWidget(now: now)
        } else if compact {
            // Preset 2 (frame_009.jpg): stacked 11 / 33 + Wed, 22/07 directly under it
            VStack(spacing: -18) {
                Text(hour)
                Text(minute)
                Text(format("EEE, dd/MM"))
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .padding(.top, 18)
            }
            .font(.system(size: 76, weight: .black, design: .rounded))
            .foregroundStyle(Color(red: 0.35, green: 0.29, blue: 0.24).opacity(0.95))
            .shadow(color: Color.white.opacity(0.32), radius: 2, y: 1)
            .frame(width: 420, height: 240, alignment: .center)
        } else {
            ZStack(alignment: .top) {
                VStack(spacing: -30) {
                    Text(hour)
                    Text(minute)
                }
                .font(.system(size: 88, weight: .black, design: .rounded))
                .foregroundStyle(ShellState.shared.widgetInkPrimary.opacity(0.8))
                .shadow(color: ShellState.shared.widgetInkPrimary.opacity(0.45), radius: 0.6, x: 0, y: 0)
                .shadow(color: Color.black.opacity(0.16), radius: 6, x: 0, y: 3)
                .offset(y: -12)

                VStack(spacing: 0) {
                    Text(monthDay)
                        .font(.system(size: 15.5, weight: .bold, design: .rounded))
                        .foregroundStyle(ShellState.shared.widgetAccentInk)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(ShellState.shared.widgetAccentColor)
                    Text(day)
                        .font(.system(size: 58, weight: .bold, design: .rounded))
                        .foregroundStyle(ShellState.shared.widgetInkPrimary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(ShellState.shared.widgetBackgroundColor.opacity(0.95))
                }
                .frame(width: 132, height: 120)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .frame(width: 420, height: 300)
        }
    }

    private func format(_ format: String) -> String {
        let df = DateFormatter()
        df.dateFormat = format
        return df.string(from: now)
    }
}

// MARK: - Media

private struct MediaWidget: View {
    let theme: MaterialTheme
    var monitor: SystemMonitor = .shared

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Artwork block on the left
            ZStack {
                Color.white.opacity(0.085)
                Image(systemName: "music.note")
                    .font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(ShellState.shared.widgetInkPrimary.opacity(0.85))
            }
            .frame(width: 120, height: 120)
            .clipShape(
                UnevenRoundedRectangle(
                    topLeadingRadius: widgetCardRadius,
                    bottomLeadingRadius: widgetCardRadius,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 0,
                    style: .continuous
                )
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(monitor.hasMedia ? monitor.mediaTitle : "No media")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundStyle(ShellState.shared.widgetInkSecondary)
                Text(monitor.hasMedia ? monitor.mediaArtist : "Nothing playing")
                    .font(.system(size: 13, weight: .regular, design: .rounded))
                    .foregroundStyle(ShellState.shared.widgetInkTertiary)
            }
            .lineLimit(1)
            .padding(.leading, 136)
            .padding(.top, 11)

            HStack(spacing: 2) {
                Button {
                    monitor.mediaPrevious()
                } label: {
                    Image(systemName: "backward.end.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(ShellState.shared.widgetInkSecondary)
                        .frame(width: 32, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Previous")

                Button {
                    monitor.mediaPlayPause()
                } label: {
                    ZStack {
                        Image(systemName: "seal.fill")
                            .font(.system(size: 46))
                            .foregroundStyle(ShellState.shared.widgetAccentColor)
                        Image(systemName: monitor.isMediaPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(ShellState.shared.widgetAccentInk)
                            .offset(x: monitor.isMediaPlaying ? 0 : 1.5)
                    }
                    .frame(width: 46, height: 46)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(monitor.isMediaPlaying ? "Pause" : "Play")

                Button {
                    monitor.mediaNext()
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(ShellState.shared.widgetInkSecondary)
                        .frame(width: 32, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Next")
            }
            .padding(.horizontal, 8)
            .frame(height: 40)
            .background(Color.white.opacity(0.1))
            .clipShape(Capsule())
            .offset(x: 276, y: 64)
        }
        .frame(width: 420, height: 114, alignment: .topLeading)
        .widgetCard()
    }
}

// MARK: - Weather

private struct WeatherWidget: View {
    let theme: MaterialTheme
    var monitor: SystemMonitor

    var body: some View {
        let thumbPath = ShellState.shared.weatherThumbnailPath
        let thumbImg = thumbPath.flatMap { ShellState.cachedImage(at: $0) }

        if ShellState.shared.glassStyleEnabled {
            GlassWeatherWidget(theme: theme, monitor: monitor)
        } else if let thumbImg {
            // Preset 2 (frame_009 / Santa Rosa): portrait card peeks out from
            // behind the left edge of the rounded weather card. Clicking opens
            // the Desktop Menu / Widgets dropdown right below it.
            ZStack(alignment: .leading) {
                Image(nsImage: thumbImg)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: 112, height: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8)
                    )
                    .offset(x: 0, y: 0)

                ZStack(alignment: .topLeading) {
                    Text(monitor.temperatureText)
                        .font(.system(size: 27, weight: .bold, design: .rounded))
                        .foregroundStyle(ShellState.shared.widgetInkPrimary.opacity(0.95))
                        .offset(x: 20, y: 14)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(monitor.cityDisplay)
                            .font(.system(size: 13.5, weight: .medium, design: .rounded))
                            .foregroundStyle(ShellState.shared.widgetInkSecondary)
                        Text(monitor.hasWeather ? monitor.weatherCondition : "Fetching weather…")
                            .font(.system(size: 13.5, weight: .regular, design: .rounded))
                            .foregroundStyle(ShellState.shared.widgetInkTertiary)
                    }
                    .lineLimit(1)
                    .offset(x: 20, y: 46)

                    ZStack {
                        Image(systemName: "seal.fill")
                            .font(.system(size: 46))
                            .foregroundStyle(ShellState.shared.widgetAccentColor)
                        Image(systemName: monitor.weatherSymbolName)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(ShellState.shared.widgetAccentInk)
                    }
                    .frame(width: 46, height: 46)
                    .offset(x: 254, y: 15)

                    HStack(spacing: 12) {
                        stat("humidity.fill", monitor.hasWeather ? "\(monitor.humidity)%" : "--")
                        stat("cloud.fill", monitor.hasWeather ? "\(monitor.cloudCover)%" : "--")
                        stat("wind", monitor.hasWeather ? String(format: "%.2f m/s", monitor.windSpeed) : "--")
                    }
                    .offset(x: 20, y: 90)
                }
                .frame(width: 318, height: 116, alignment: .topLeading)
                .widgetCard()
                .offset(x: 78, y: 0)
            }
            .frame(width: 396, height: 116, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                DesktopMenuController.shared.toggle(at: NSEvent.mouseLocation)
            }
        } else {
            ZStack(alignment: .topLeading) {
                Text(monitor.temperatureText)
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(ShellState.shared.widgetInkPrimary.opacity(0.92))
                    .offset(x: 14, y: 14)

                VStack(alignment: .leading, spacing: 1) {
                    Text(monitor.hasWeather ? monitor.weatherCondition : "Fetching weather…")
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(ShellState.shared.widgetInkSecondary)
                    Text(monitor.cityDisplay)
                        .font(.system(size: 13, weight: .regular, design: .rounded))
                        .foregroundStyle(ShellState.shared.widgetInkTertiary)
                }
                .lineLimit(1)
                .offset(x: 114, y: 18)

                ZStack {
                    Image(systemName: "seal.fill")
                        .font(.system(size: 46))
                        .foregroundStyle(ShellState.shared.widgetAccentColor)
                    Image(systemName: monitor.weatherSymbolName)
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(ShellState.shared.widgetAccentInk)
                }
                .frame(width: 46, height: 46)
                .offset(x: 352, y: 15)

                HStack(spacing: 9) {
                    stat("humidity.fill", monitor.hasWeather ? "\(monitor.humidity)%" : "--")
                    stat("cloud.fill", monitor.hasWeather ? "\(monitor.cloudCover)%" : "--")
                    stat("wind", monitor.hasWeather ? String(format: "%.1f m/s", monitor.windSpeed) : "--")
                    stat("eye.fill", monitor.hasWeather ? String(format: "%.1f km", monitor.visibilityKm) : "--")
                }
                .offset(x: 21, y: 86)

                VStack(alignment: .leading, spacing: 4) {
                    stat("sunrise.fill", monitor.sunrise)
                    stat("sunset.fill", monitor.sunset)
                }
                .offset(x: 341, y: 78)
            }
            .frame(width: 420, height: 116, alignment: .topLeading)
            .widgetCard()
        }
    }

    private func stat(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 8.5, weight: .semibold))
            Text(text)
                .font(.system(size: 9.5, weight: .medium, design: .rounded))
        }
        .foregroundStyle(ShellState.shared.widgetInkTertiary)
        .lineLimit(1)
    }
}

// MARK: - Resources

private struct ResourceTileWidget: View {
    let title: String
    let value: String
    let shape: String
    let icon: String
    let tint: Color

    var body: some View {
        ZStack(alignment: .topLeading) {
            ZStack {
                Image(systemName: shape)
                    .font(.system(size: 34))
                    .foregroundStyle(ShellState.shared.widgetAccentColor)
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(ShellState.shared.widgetAccentInk)
            }
            .frame(width: 34, height: 38)
            .offset(x: 132 - 13 - 34, y: 11)

            VStack(alignment: .leading, spacing: -4) {
                Text(value)
                    .font(.system(size: 23, weight: .bold, design: .rounded))
                    .foregroundStyle(ShellState.shared.widgetInkPrimary)
                Text(title)
                    .font(.system(size: 14, weight: .regular, design: .rounded))
                    .foregroundStyle(ShellState.shared.widgetInkPrimary.opacity(0.9))
            }
            .offset(x: 14, y: 61)
        }
        .frame(width: 132, height: 118, alignment: .topLeading)
        .widgetCard(tint: tint)
    }
}


// MARK: - Preset 3 "Glass" widgets (frame_010.jpg, measured 1:1 at 1920x1080)

/// Palette sampled from frame_010.jpg: matte slate cards, soft lavender-grey
/// chips/seals and off-white ink (never pure white).
private enum GlassPalette {
    static let card = Color(red: 74.0 / 255, green: 78.0 / 255, blue: 90.0 / 255)        // #4A4E5A
    static let light = Color(red: 191.0 / 255, green: 193.0 / 255, blue: 209.0 / 255)    // #BFC1D1
    static let ink = Color(red: 226.0 / 255, green: 228.0 / 255, blue: 236.0 / 255)      // #E2E4EC
    static let secondary = Color(red: 0.72, green: 0.74, blue: 0.80)
    static let darkInk = Color(red: 0.16, green: 0.17, blue: 0.22)
}

/// Outlined picture glyph on the converter drop zone (frame_010 shows a
/// thin square frame with a small sun and filled mountain, unlike SF's
/// solid rounded-rectangle `photo` symbol).
private struct ConverterPhotoGlyph: View {
    var color: Color

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let frame = CGRect(x: 1, y: 1, width: w - 2, height: h - 2)
            ctx.stroke(
                Path(roundedRect: frame, cornerRadius: 3.5),
                with: .color(color),
                style: StrokeStyle(lineWidth: 1.5, lineJoin: .round)
            )
            var mountain = Path()
            mountain.move(to: CGPoint(x: w * 0.14, y: h * 0.82))
            mountain.addLine(to: CGPoint(x: w * 0.40, y: h * 0.45))
            mountain.addLine(to: CGPoint(x: w * 0.56, y: h * 0.64))
            mountain.addLine(to: CGPoint(x: w * 0.68, y: h * 0.52))
            mountain.addLine(to: CGPoint(x: w * 0.86, y: h * 0.82))
            mountain.closeSubpath()
            ctx.fill(mountain, with: .color(color))
            let sun = CGRect(x: w * 0.64 - 1.8, y: h * 0.30 - 1.8, width: 3.6, height: 3.6)
            ctx.fill(Path(ellipseIn: sun), with: .color(color))
        }
    }
}

/// Shared glass card styling for Preset 3: matte slate fill with a heavy
/// blur so the wallpaper glows faintly through, no hairline highlight.
private struct MidnightGlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 24
    var blurStrength: Double = 0.975

    func body(content: Content) -> some View {
        content
            .background(
                ZStack {
                    if ShellState.shared.transparencyEnabled {
                        VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                        GlassPalette.card.opacity(blurStrength)
                    } else {
                        GlassPalette.card
                    }
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

private extension View {
    func midnightGlassCard(cornerRadius: CGFloat = 24) -> some View {
        modifier(MidnightGlassCardModifier(cornerRadius: cornerRadius))
    }
}

private struct GlassUserCardWidget: View {
    let theme: MaterialTheme
    var state: ShellState
    var monitor: SystemMonitor
    @State private var hostFrame: CGRect = .zero

    private var displayName: String {
        let custom = state.userCardName.trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? monitor.usernameAtHost : custom
    }
    private var quip: String {
        let custom = state.descriptionText.trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? monitor.weatherQuip : custom
    }
    private var statusLine: String {
        let custom = state.userCardStatus.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty { return custom }
        return state.statusMode == "Uptime" ? monitor.uptimeText : monitor.macOSVersion
    }

    var body: some View {
        let ink = GlassPalette.ink
        let light = GlassPalette.light
        ZStack(alignment: .topLeading) {
            // Outer frosted glass: live backdrop blur (the same HUD glass
            // effect Preset 1's user card uses) plus a heavily blurred crop of
            // the wallpaper behind this window, so the background colours
            // glow through the rounded glass container like frame_010.
            ZStack {
                if state.transparencyEnabled {
                    VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                    if let path = state.effectiveWallpaperPath, !hostFrame.isEmpty,
                       let img = glassWallpaperCrop(path: path, windowFrame: hostFrame, revision: state.wallpaperRevision) {
                        Image(nsImage: img)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 271, height: 215)
                    }
                    Color.white.opacity(0.02)
                } else {
                    GlassPalette.card
                }
            }
            .frame(width: 271, height: 215)

            // Inset slate panel with all-round rounded corners.
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(GlassPalette.card.opacity(0.97))
                .frame(width: 238, height: 152)
                .offset(x: 18, y: 46)

            // Avatar near the name (avatar/3.jpg)
            ZStack {
                Circle().fill(Color.white.opacity(0.10))
                if let image = state.userCardAvatarImage {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: 66, height: 66)
                        .clipShape(Circle())
                } else {
                    Image(systemName: "person.fill")
                        .font(.system(size: 27))
                        .foregroundStyle(ink.opacity(0.8))
                }
            }
            .frame(width: 66, height: 66)
            .offset(x: 38, y: 22)

            GlassLabel(displayName, size: 15.4, weight: .medium, scale: 0.90, color: ink.opacity(0.82))
                .offset(x: 121, y: 58)

            GlassLabel(statusLine, size: 12.6, weight: .regular, scale: 0.86, color: GlassPalette.secondary.opacity(0.68))
                .offset(x: 121, y: 79)

            HStack(spacing: 8) {
                Image(systemName: "cloud")
                    .font(.system(size: 15, weight: .medium))
                    .frame(width: 22)
                GlassLabel("• \(quip)", size: 15.5, weight: .regular, scale: 0.90, color: ink.opacity(0.82))
                Spacer(minLength: 0)
            }
            .foregroundStyle(ink.opacity(0.8))
            .frame(width: 214, alignment: .leading)
            .offset(x: 34, y: 113)

            HStack(spacing: 7) {
                Button(action: lockScreen) {
                    HStack(spacing: 7) {
                        Image(systemName: "lock")
                            .font(.system(size: 13.5, weight: .medium))
                        Text("Lock")
                            .font(GlassFont.rubik(19, .medium))
                            .scaleEffect(x: 0.95, y: 1, anchor: .center)
                    }
                    .foregroundStyle(GlassPalette.darkInk)
                    .frame(width: 113, height: 40)
                    .background(light)
                    .clipShape(Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Lock Screen")

                Button {
                    state.showSettingsWindow = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 15.5, weight: .medium))
                        .foregroundStyle(ink.opacity(0.88))
                        .frame(width: 42, height: 42)
                        .overlay(Circle().strokeBorder(ink.opacity(0.60), lineWidth: 1.4))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("End4Mac Settings")

                Button {
                    PowerMenuPresenter.present()
                } label: {
                    Image(systemName: "power")
                        .font(.system(size: 15.5, weight: .medium))
                        .foregroundStyle(ink.opacity(0.88))
                        .frame(width: 42, height: 42)
                        .overlay(Circle().strokeBorder(ink.opacity(0.60), lineWidth: 1.4))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Power options")
            }
            .offset(x: 35, y: 146)
        }
        .frame(width: 271, height: 215, alignment: .topLeading)
        .background(
            HostWindowFrameReader { frame in
                if hostFrame != frame { hostFrame = frame }
            }
            .allowsHitTesting(false)
        )
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 1.0)
                .allowsHitTesting(false)
        )
    }

    private func lockScreen() {
        typealias LockFunction = @convention(c) () -> Int32
        if let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_NOW) {
            if let symbol = dlsym(handle, "SACLockScreenImmediate") {
                let lock = unsafeBitCast(symbol, to: LockFunction.self)
                _ = lock()
                return
            }
            dlclose(handle)
        }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = ["-e", "tell application \"System Events\" to keystroke \"q\" using {control down, command down}"]
        try? task.run()
    }
}

/// Hand-only analog clock from the world-clock capsule: two thin white hands
/// and a small white hub on the card itself (no face, no ticks).
// MARK: - User card wallpaper glass helpers

struct HostWindowFrameReader: NSViewRepresentable {
    let onChange: (CGRect) -> Void

    final class Coordinator {
        var last: CGRect = .null
        var onChange: (CGRect) -> Void = { _ in }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        context.coordinator.onChange = onChange
        let view = NSView()
        DispatchQueue.main.async { [weak view] in
            guard let w = view?.window else { return }
            Self.report(w.frame, context.coordinator)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.onChange = onChange
        DispatchQueue.main.async { [weak nsView] in
            guard let w = nsView?.window else { return }
            Self.report(w.frame, context.coordinator)
        }
    }

    private static func report(_ frame: CGRect, _ c: Coordinator) {
        if c.last != frame {
            c.last = frame
            c.onChange(frame)
        }
    }
}

@MainActor
final class GlassWallpaperCache {
    static let shared = GlassWallpaperCache()
    private let cache = NSCache<NSString, NSImage>()
    private let context = CIContext(options: [.useSoftwareRenderer: false])

    func image(path: String, windowFrame: CGRect, revision: Int, outputSize: CGSize) -> NSImage? {
        let key = "\(path)|\(windowFrame.minX),\(windowFrame.minY),\(windowFrame.width),\(windowFrame.height)|\(revision)|\(outputSize.width)x\(outputSize.height)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let ns = NSImage(contentsOfFile: path) else { return nil }
        var rect = CGRect(origin: .zero, size: ns.size)
        guard let cg = ns.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        let iw = CGFloat(cg.width), ih = CGFloat(cg.height)

        let screen = NSScreen.main ?? NSScreen.screens.first
        let screenW = screen?.frame.width ?? 1920
        let screenH = screen?.frame.height ?? 1080
        // Fill-screen scaling of the wallpaper (top-left origin in screen points).
        let s = max(screenW / iw, screenH / ih)
        let drawW = iw * s, drawH = ih * s
        let offX = (screenW - drawW) / 2
        let offY = (screenH - drawH) / 2
        let topY = screenH - windowFrame.maxY
        let x0 = (windowFrame.minX - offX) / s
        let y0 = (topY - offY) / s
        let wpts = windowFrame.width, hpts = windowFrame.height
        let crop = CGRect(x: x0, y: y0, width: wpts / s, height: hpts / s)
            .intersection(CGRect(x: 0, y: 0, width: iw, height: ih))
        guard !crop.isNull, crop.width > 2, crop.height > 2 else { return nil }

        // CGImage crop uses a top-left origin; CIImage uses bottom-left.
        let ciCrop = CGRect(x: crop.minX, y: ih - crop.maxY, width: crop.width, height: crop.height)
        let input = CIImage(cgImage: cg).cropped(to: ciCrop)
        // Strong frosted blur (~14pt) with a slight lift, like the reference.
        let radius = 26.0 / Double(s)
        let clamped = input.clampedToExtent()
        let blurred = clamped
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
            .cropped(to: ciCrop)
            .applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 1.30,
                kCIInputBrightnessKey: 0.06,
                kCIInputContrastKey: 1.04
            ])
        let scaleOut = outputSize.width / ciCrop.width
        let scaled = blurred.transformed(by: CGAffineTransform(scaleX: scaleOut, y: scaleOut)
            .translatedBy(x: -ciCrop.minX, y: -ciCrop.minY))
        let outRect = CGRect(origin: .zero, size: outputSize)
        guard let out = context.createCGImage(scaled, from: outRect) else { return nil }
        let result = NSImage(cgImage: out, size: NSSize(width: outputSize.width / 2, height: outputSize.height / 2))
        cache.setObject(result, forKey: key)
        return result
    }

    /// Preset 4 rose user-card backdrop: a live frosted blur of the wallpaper
    /// sitting behind the card (with a slight downward refraction and padding
    /// so the planet's orange bleeds in from the right), tinted with the
    /// reference glass's smoky warm top, cool right side and lavender glow
    /// pooled in the bottom-left corner.
    func roseBackdrop(path: String, windowFrame: CGRect, revision: Int, designSize: CGSize) -> NSImage? {
        let key = "rose2|\(path)|\(windowFrame.minX),\(windowFrame.minY),\(windowFrame.width),\(windowFrame.height)|\(revision)|\(designSize.width)x\(designSize.height)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let ns = NSImage(contentsOfFile: path) else { return nil }
        var rect = CGRect(origin: .zero, size: ns.size)
        guard let cg = ns.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return nil }
        let iw = CGFloat(cg.width), ih = CGFloat(cg.height)
        let screen = NSScreen.main ?? NSScreen.screens.first
        let screenW = screen?.frame.width ?? 1920
        let screenH = screen?.frame.height ?? 1080
        let s = max(screenW / iw, screenH / ih)
        let drawW = iw * s, drawH = ih * s
        let offX = (screenW - drawW) / 2
        let offY = (screenH - drawH) / 2
        let topY = screenH - windowFrame.maxY
        let refract: CGFloat = 45          // sample slightly below the window, like glass refraction
        let x0 = (windowFrame.minX - offX) / s
        let y0 = (topY + refract - offY) / s
        let w = windowFrame.width / s
        let h = windowFrame.height / s
        // Pad the sampled region so the blur picks up the bright planet glow
        // just outside the card's right edge.
        let pad: CGFloat = 80 / s
        let full = CGRect(x: 0, y: 0, width: iw, height: ih)
        let expanded = CGRect(x: x0 - pad, y: y0 - pad, width: w + 2 * pad, height: h + 2 * pad).intersection(full)
        let inner = CGRect(x: x0, y: y0, width: w, height: h).intersection(full)
        guard !expanded.isNull, expanded.width > 4, expanded.height > 4,
              !inner.isNull, inner.width > 4, inner.height > 4 else { return nil }

        let eW = Int(expanded.width.rounded(.up)), eH = Int(expanded.height.rounded(.up))
        let ciExpanded = CGRect(x: expanded.minX, y: ih - expanded.maxY, width: expanded.width, height: expanded.height)
        let clamped = CIImage(cgImage: cg).cropped(to: ciExpanded).clampedToExtent()
        let blurred = clamped
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 34.0 / Double(s)])
            .cropped(to: ciExpanded)
            .transformed(by: CGAffineTransform(translationX: -ciExpanded.minX, y: -ciExpanded.minY))
        guard let blurredCG = context.createCGImage(blurred, from: CGRect(x: 0, y: 0, width: eW, height: eH)) else { return nil }

        // Inner crop in CGImage (top-left origin) pixel coordinates.
        let ix = inner.minX - expanded.minX
        let iy = inner.minY - expanded.minY
        let cropRect = CGRect(x: ix, y: iy, width: inner.width, height: inner.height).integral
        let bounds = CGRect(x: 0, y: 0, width: eW, height: eH)
        let clippedCrop = cropRect.intersection(bounds)
        guard !clippedCrop.isNull, let innerCG = blurredCG.cropping(to: clippedCrop) else { return nil }

        let outW = max(2, Int(designSize.width * 2))
        let outH = max(2, Int(designSize.height * 2))
        var pixels = [UInt8](repeating: 0, count: outW * outH * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let rendered: CGImage? = pixels.withUnsafeMutableBytes { raw -> CGImage? in
            guard let ctx = CGContext(data: raw.baseAddress, width: outW, height: outH, bitsPerComponent: 8,
                                      bytesPerRow: outW * 4, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.interpolationQuality = .high
            ctx.draw(innerCG, in: CGRect(x: 0, y: 0, width: outW, height: outH))
            return ctx.makeImage()
        }
        guard rendered != nil else { return nil }

        // Tint layers over the live blur (normalized card coordinates; row 0 = top).
        func apply(_ r: Double, _ g: Double, _ b: Double, _ alpha: Double, cx: Double, cy: Double, rx: Double, ry: Double, power: Double) {
            pixels.withUnsafeMutableBufferPointer { buf in
                for y in 0..<outH {
                    let v = (Double(y) + 0.5) / Double(outH)
                    let dy = (v - cy) / ry
                    for x in 0..<outW {
                        let u = (Double(x) + 0.5) / Double(outW)
                        let d = ((u - cx) / rx) * ((u - cx) / rx) + dy * dy
                        guard d < 1 else { continue }
                        let t = 1 - d.squareRoot()
                        let a = max(0, min(1, alpha * pow(t, power)))
                        if a <= 0.001 { continue }
                        let i = (y * outW + x) * 4
                        let inv = 1 - a
                        buf[i] = UInt8(max(0, min(255, (Double(buf[i]) * inv + r * a).rounded())))
                        buf[i + 1] = UInt8(max(0, min(255, (Double(buf[i + 1]) * inv + g * a).rounded())))
                        buf[i + 2] = UInt8(max(0, min(255, (Double(buf[i + 2]) * inv + b * a).rounded())))
                    }
                }
            }
        }
        // Cool blue right side (top-right corner strongest).
        apply(40, 54, 82, 0.85, cx: 1.0, cy: 0.0, rx: 0.60, ry: 0.70, power: 0.85)
        apply(44, 56, 88, 0.58, cx: 1.0, cy: 1.0, rx: 0.56, ry: 0.78, power: 1.05)
        // Warm smoky top-left.
        apply(126, 96, 86, 0.48, cx: 0.02, cy: 0.0, rx: 0.60, ry: 0.60, power: 1.15)
        apply(112, 96, 88, 0.30, cx: 0.50, cy: 0.0, rx: 0.42, ry: 0.36, power: 1.15)
        // Orange planet highlight bleeding through the top-center.
        apply(200, 108, 68, 0.42, cx: 0.395, cy: 0.02, rx: 0.135, ry: 0.135, power: 1.4)
        // Light blue-grey veil along the bottom.
        apply(112, 112, 132, 0.56, cx: 0.72, cy: 1.0, rx: 0.62, ry: 0.55, power: 1.0)
        // Violet outer glow bottom-left.
        apply(116, 124, 210, 0.95, cx: -0.04, cy: 0.64, rx: 0.60, ry: 0.52, power: 0.9)
        // Vertical lavender sheen climbing the left edge.
        pixels.withUnsafeMutableBufferPointer { buf in
            for y in 0..<outH {
                let v = (Double(y) + 0.5) / Double(outH)
                let rampV = max(0, min(1, (v - 0.28) / 0.55))
                let av = pow(rampV, 0.85)
                if av <= 0.001 { continue }
                for x in 0..<outW {
                    let u = (Double(x) + 0.5) / Double(outW)
                    let rampU = max(0, min(1, 1 - u / 0.70))
                    let a = max(0, min(1, 0.95 * av * pow(rampU, 1.3)))
                    if a <= 0.001 { continue }
                    let i = (y * outW + x) * 4
                    let inv = 1 - a
                    buf[i] = UInt8(max(0, min(255, (Double(buf[i]) * inv + 206 * a).rounded())))
                    buf[i + 1] = UInt8(max(0, min(255, (Double(buf[i + 1]) * inv + 190 * a).rounded())))
                    buf[i + 2] = UInt8(max(0, min(255, (Double(buf[i + 2]) * inv + 214 * a).rounded())))
                }
            }
        }
        // Light lavender dome pooled in the bottom-left corner.
        apply(204, 188, 208, 0.97, cx: 0.0, cy: 1.02, rx: 0.62, ry: 0.62, power: 1.1)
        apply(205, 180, 190, 0.50, cx: 0.05, cy: 1.02, rx: 0.35, ry: 0.22, power: 1.2)

        // Right-edge refraction band: cool dark at the top corner, warm where
        // the planet sits, then a deep blue sheen toward the bottom. Only the
        // thin right rim of the card is visible around the inner panel.
        let bandVs: [Double] = [0.0, 0.12, 0.22, 0.30, 0.40, 0.50, 0.60, 0.75, 1.0]
        let bandCols: [(Double, Double, Double)] = [
            (34, 50, 72), (40, 50, 64), (48, 46, 52), (66, 46, 42), (86, 56, 46),
            (74, 58, 58), (66, 64, 82), (58, 64, 84), (55, 68, 94)
        ]
        let bandAlphas: [Double] = [0.88, 0.78, 0.72, 0.66, 0.55, 0.42, 0.50, 0.55, 0.55]
        func bandValue(_ x: Double, _ ys: [Double]) -> Double {
            if x <= bandVs.first! { return ys.first! }
            if x >= bandVs.last! { return ys.last! }
            for i in 0..<(bandVs.count - 1) where x <= bandVs[i + 1] {
                let t = (x - bandVs[i]) / (bandVs[i + 1] - bandVs[i])
                return ys[i] + (ys[i + 1] - ys[i]) * t
            }
            return ys.last!
        }
        let bandR = bandCols.map { $0.0 }, bandG = bandCols.map { $0.1 }, bandB = bandCols.map { $0.2 }
        pixels.withUnsafeMutableBufferPointer { buf in
            for y in 0..<outH {
                let v = (Double(y) + 0.5) / Double(outH)
                var a = bandValue(v, bandAlphas)
                if a <= 0.001 { continue }
                let br = bandValue(v, bandR), bg = bandValue(v, bandG), bb = bandValue(v, bandB)
                for x in 0..<outW {
                    let u = (Double(x) + 0.5) / Double(outW)
                    let wU = max(0, min(1, (u - 0.62) / 0.38))
                    let alpha = a * pow(wU, 0.8)
                    if alpha <= 0.001 { continue }
                    let i = (y * outW + x) * 4
                    let inv = 1 - alpha
                    buf[i] = UInt8(max(0, min(255, (Double(buf[i]) * inv + br * alpha).rounded())))
                    buf[i + 1] = UInt8(max(0, min(255, (Double(buf[i + 1]) * inv + bg * alpha).rounded())))
                    buf[i + 2] = UInt8(max(0, min(255, (Double(buf[i + 2]) * inv + bb * alpha).rounded())))
                }
            }
        }

        let provider = CGDataProvider(data: Data(pixels) as CFData)
        guard let outCG = CGImage(width: outW, height: outH, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: outW * 4, space: colorSpace,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider!, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        let result = NSImage(cgImage: outCG, size: NSSize(width: designSize.width, height: designSize.height))
        cache.setObject(result, forKey: key)
        return result
    }
}

@MainActor
func glassWallpaperCrop(path: String, windowFrame: CGRect, revision: Int, designSize: CGSize = CGSize(width: 271, height: 215)) -> NSImage? {
    GlassWallpaperCache.shared.image(
        path: path,
        windowFrame: windowFrame,
        revision: revision,
        outputSize: CGSize(width: designSize.width * 2, height: designSize.height * 2)
    )
}

private struct GlassAnalogClock: View {
    let date: Date
    let timeZone: TimeZone

    var body: some View {
        Canvas { context, size in
            let comps = Calendar(identifier: .gregorian).dateComponents(in: timeZone, from: date)
            let hour = Double((comps.hour ?? 0) % 12) + Double(comps.minute ?? 0) / 60.0
            let minute = Double(comps.minute ?? 0) + Double(comps.second ?? 0) / 60.0
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let style = StrokeStyle(lineWidth: 1.9, lineCap: .round)

            func hand(_ angleDegrees: Double, length: CGFloat) -> Path {
                let angle = (angleDegrees - 90) * .pi / 180
                var p = Path()
                p.move(to: center)
                p.addLine(to: CGPoint(x: center.x + cos(angle) * length, y: center.y + sin(angle) * length))
                return p
            }
            context.stroke(hand(hour * 30, length: 19), with: .color(.white.opacity(0.90)), style: style)
            context.stroke(hand(minute * 6, length: 29), with: .color(.white.opacity(0.90)), style: style)
            let dot = CGRect(x: center.x - 3.4, y: center.y - 3.4, width: 6.8, height: 6.8)
            context.fill(Path(ellipseIn: dot), with: .color(.white.opacity(0.93)))
        }
    }
}

private struct GlassWorldClockWidget: View {
    let now: Date

    /// The four cities printed on the reference capsule (frame_010.jpg).
    private static let cities: [(name: String, zone: String)] = [
        ("Kolkata", "Asia/Kolkata"),
        ("Tokyo", "Asia/Tokyo"),
        ("Melbourne", "Australia/Melbourne"),
        ("Seoul", "Asia/Seoul")
    ]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(Self.cities.enumerated()), id: \.offset) { _, city in
                let tz = TimeZone(identifier: city.zone) ?? .current
                ZStack(alignment: .top) {
                    GlassAnalogClock(date: now, timeZone: tz)
                        .frame(width: 64, height: 64)
                        .offset(x: 2, y: 27)
                    GlassLabel(city.name, size: 12.0, weight: .regular, scale: 1.0, color: GlassPalette.secondary.opacity(0.90))
                        .offset(y: 75)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .padding(.horizontal, 1)
        .frame(width: 416, height: 117)
        .midnightGlassCard()
    }
}

private struct GlassBigClockWidget: View {
    let now: Date

    var body: some View {
        // No card: crisp Rubik numerals floating straight on the wallpaper,
        // with the date cleanly below them (no overlap).
        VStack(spacing: -2) {
            Text(Self.timeFormatter.string(from: now))
                .font(GlassFont.rubik(95, .heavy))
                .foregroundStyle(Color.white.opacity(0.84))
                .shadow(color: Color.black.opacity(0.30), radius: 9, x: 0, y: 2)
                .fixedSize()
                .scaleEffect(x: 1.075, y: 1, anchor: .center)
                .frame(height: 86)
            Text(Self.dateFormatter.string(from: now))
                .font(GlassFont.rubik(17, .regular))
                .foregroundStyle(Color.white.opacity(0.82))
                .shadow(color: Color.black.opacity(0.50), radius: 6, x: 0, y: 1)
        }
        .frame(width: 380, alignment: .center)
        .offset(y: 9)
    }

    private static let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return df
    }()
    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "EEE. dd.MM"
        return df
    }()
}

private struct GlassMediaWidget: View {
    let theme: MaterialTheme
    var monitor: SystemMonitor

    private var title: String {
        monitor.hasMedia ? monitor.mediaTitle : "Play"
    }
    private var subtitle: String {
        monitor.hasMedia ? monitor.mediaArtist : "Something"
    }

    var body: some View {
        let ink = GlassPalette.ink
        let light = GlassPalette.light
        ZStack(alignment: .topLeading) {
            Image(systemName: "music.note")
                .font(.system(size: 30.5, weight: .regular))
                .foregroundStyle(ink.opacity(0.84))
                .frame(width: 44, height: 44)
                .offset(x: 38, y: 36)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(GlassFont.rubik(14.5, .medium))
                    .foregroundStyle(ink.opacity(0.86))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(subtitle)
                    .font(GlassFont.rubik(15, .regular))
                    .foregroundStyle(ink.opacity(0.55))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(width: 136, alignment: .leading)
            .offset(x: 137, y: 12.5)

            HStack(spacing: 6) {
                Button {
                    monitor.mediaShuffle()
                } label: {
                    Image(systemName: "repeat")
                        .font(.system(size: 14, weight: .regular))
                        .foregroundStyle(ink.opacity(0.70))
                        .frame(width: 32, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Shuffle")

                Button {
                    monitor.mediaPlayPause()
                } label: {
                    ZStack {
                        RosetteShape(lobes: 8, amplitude: 0.07)
                            .fill(light)
                            .frame(width: 46, height: 46)
                        Image(systemName: monitor.isMediaPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(GlassPalette.darkInk)
                            .offset(x: monitor.isMediaPlaying ? 0 : 1.2)
                    }
                    .frame(width: 46, height: 44)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(monitor.isMediaPlaying ? "Pause" : "Play")

                Button {
                    monitor.mediaNext()
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(ink.opacity(0.74))
                        .frame(width: 32, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Next")
            }
            .frame(width: 120, height: 44)
            .background(
                Capsule()
                    .fill(Color.white.opacity(0.032))
                    .frame(width: 104, height: 40)
            )
            .offset(x: 281, y: 61)
        }
        .frame(width: 416, height: 118, alignment: .topLeading)
        .midnightGlassCard()
    }
}

private struct GlassWeatherWidget: View {
    let theme: MaterialTheme
    var monitor: SystemMonitor

    var body: some View {
        let ink = GlassPalette.ink
        ZStack(alignment: .topLeading) {
            Text(monitor.temperatureText)
                .font(GlassFont.rubik(21.2, .medium))
                .foregroundStyle(ink.opacity(0.92))
                .fixedSize()
                .offset(x: 15, y: 15)

            GlassLabel(monitor.cityDisplay, size: 17.2, weight: .regular, scale: 1.0, color: ink.opacity(0.64))
                .offset(x: 15, y: 35)

            GlassLabel(monitor.hasWeather ? monitor.weatherCondition : "Fetching weather…", size: 15.2, weight: .regular, scale: 1.0, color: ink.opacity(0.50))
                .offset(x: 15, y: 56)

            ZStack {
                RosetteShape(lobes: 8, amplitude: 0.07)
                    .fill(GlassPalette.light)
                    .frame(width: 46, height: 46)
                Image(systemName: monitor.weatherSymbolName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(GlassPalette.darkInk)
            }
            .frame(width: 46, height: 46)
            .offset(x: 216, y: 9)

            HStack(spacing: 9) {
                stat("humidity.fill", monitor.hasWeather ? "\(monitor.humidity)%" : "--")
                stat("cloud.fill", monitor.hasWeather ? "\(monitor.cloudCover)%" : "--")
                stat("wind", monitor.hasWeather ? String(format: "%.2f m/s", monitor.windSpeed) : "--")
            }
            .offset(x: 13, y: 89)
        }
        .frame(width: 274, height: 118, alignment: .topLeading)
        .midnightGlassCard()
    }

    private func stat(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 8.5, weight: .semibold))
            Text(text)
                .font(GlassFont.rubik(10.2, .regular))
        }
        .foregroundStyle(GlassPalette.ink.opacity(0.42))
        .lineLimit(1)
        .fixedSize()
    }
}

private struct GlassResourceTileWidget: View {
    let title: String
    let value: String
    let icon: String

    var body: some View {
        let ink = GlassPalette.ink
        ZStack(alignment: .topLeading) {
            ZStack {
                RosetteShape(lobes: 8, amplitude: 0.07)
                    .fill(GlassPalette.light)
                    .frame(width: 34, height: 34)
                if title == "Battery" {
                    // Upright battery pill like the reference tile (SF's battery
                    // glyphs are horizontal only).
                    ZStack {
                        RoundedRectangle(cornerRadius: 2.8, style: .continuous)
                            .fill(GlassPalette.darkInk)
                            .frame(width: 9.5, height: 14)
                        RoundedRectangle(cornerRadius: 1.0, style: .continuous)
                            .fill(GlassPalette.light.opacity(0.92))
                            .frame(width: 4.4, height: 1.9)
                            .offset(y: -3.2)
                        RoundedRectangle(cornerRadius: 1, style: .continuous)
                            .fill(GlassPalette.darkInk)
                            .frame(width: 4.8, height: 2.1)
                            .offset(y: -8.6)
                    }
                } else {
                    Image(systemName: icon)
                        .font(.system(size: icon == "memorychip" ? 14.5 : 13, weight: .bold))
                        .foregroundStyle(GlassPalette.darkInk)
                }
            }
            .frame(width: 34, height: 34)
            .offset(x: 84, y: 14)

            GlassLabel(value, size: 22.2, weight: .medium, scale: 0.98, color: ink.opacity(0.90))
                .offset(x: 15, y: 61.5)

            GlassLabel(title, size: 14.0, weight: .regular, scale: 1.0, color: GlassPalette.secondary.opacity(0.62))
                .offset(x: 14, y: 87.5)
        }
        .frame(width: 132, height: 120, alignment: .topLeading)
        .midnightGlassCard()
    }
}

/// Preset 3 compact calendar tile from frame_010: light month/weekday
/// strip over a slate body with the big rounded day number (SF Rounded,
/// the same face Preset 1's calendar uses, recoloured for the glass palette).
private struct GlassCalendarTileWidget: View {
    let now: Date

    var body: some View {
        let dayText = Self.dayFormatter.string(from: now)
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                Text(Self.headerFormatter.string(from: now).uppercased())
                    .font(.system(size: 16.2, weight: .semibold, design: .rounded))
                    .tracking(0.25)
                    .foregroundStyle(Color(red: 0.168, green: 0.180, blue: 0.240).opacity(0.92))
                    .offset(x: 2.5, y: -2.6)
                Spacer(minLength: 0)
            }
            .frame(height: 42)
            .background(Color(red: 185.0 / 255, green: 186.0 / 255, blue: 203.0 / 255))
            ZStack {
                GlassPalette.card
                Text(dayText)
                    .font(.system(size: 60, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color(red: 230.0 / 255, green: 235.0 / 255, blue: 249.0 / 255))
                    .fixedSize()
                    .offset(x: 1, y: -5)
            }
            .frame(height: 78)
        }
        .frame(width: 148, height: 120)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .help(Self.longFormatter.string(from: now))
    }

    private static let headerFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "MMM EEE"
        df.locale = Locale(identifier: "en_US_POSIX")
        return df
    }()
    private static let dayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "dd"
        return df
    }()
    private static let longFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "EEEE, MMMM d, yyyy"
        return df
    }()
}

private struct GlassAvatarWidget: View {
    var state: ShellState

    private var image: NSImage? {
        if let path = state.weatherThumbnailPath, let img = ShellState.cachedImage(at: path) { return img }
        return state.userCardAvatarImage
    }

    var body: some View {
        let side: CGFloat = state.glassStyleEnabled ? 132 : 118
        let radius = side * 0.235
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(GlassPalette.card)
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: side, height: side)
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            } else {
                Image(systemName: "person.crop.square.fill")
                    .font(.system(size: 42))
                    .foregroundStyle(GlassPalette.ink.opacity(0.8))
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .onTapGesture {
            state.showSettingsWindow = true
        }
        .help("Avatar — click to open Profile settings")
    }
}

// MARK: - Legacy calendar / toast (kept for settings compatibility)

private struct CalendarWidget: View {
    let theme: MaterialTheme
    let now: Date
    @State private var monthOffset: Int = 0

    private struct DayCell: Identifiable {
        let id: Int
        let day: Int
        let inMonth: Bool
        let isToday: Bool
    }

    var body: some View {
        let cal = Calendar.mondayFirst
        let displayedMonth = cal.date(byAdding: .month, value: monthOffset, to: now) ?? now
        let cells = monthCells(for: displayedMonth, today: now, calendar: cal)
        let title = monthTitle(displayedMonth)

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(ShellState.shared.widgetInkPrimary)
                Spacer()
                HStack(spacing: 6) {
                    Button { monthOffset -= 1 } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 9.5, weight: .bold))
                            .frame(width: 21, height: 21)
                            .background(Circle().strokeBorder(ShellState.shared.widgetInkSecondary.opacity(0.6), lineWidth: 1))
                            .foregroundStyle(ShellState.shared.widgetInkPrimary)
                    }
                    .buttonStyle(.plain)
                    Button { monthOffset += 1 } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9.5, weight: .bold))
                            .frame(width: 21, height: 21)
                            .background(Circle().strokeBorder(ShellState.shared.widgetInkSecondary.opacity(0.6), lineWidth: 1))
                            .foregroundStyle(ShellState.shared.widgetInkPrimary)
                    }
                    .buttonStyle(.plain)
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 7), spacing: 3) {
                ForEach(["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"], id: \.self) { d in
                    Text(d)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(ShellState.shared.widgetInkSecondary)
                }
                ForEach(cells) { cell in
                    Text("\(cell.day)")
                        .font(.system(size: 10.5, weight: cell.isToday ? .bold : .medium, design: .rounded))
                        .frame(width: 21, height: 21)
                        .background(
                            Circle()
                                .fill(cell.isToday ? ShellState.shared.widgetAccentColor : Color.clear)
                        )
                        .foregroundStyle(
                            cell.isToday
                                ? ShellState.shared.widgetAccentInk
                                : (cell.inMonth ? ShellState.shared.widgetInkPrimary : ShellState.shared.widgetInkFaint.opacity(0.55))
                        )
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 276, height: 244)
        .widgetCard()
    }

    private func monthTitle(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "MMMM yyyy"
        return df.string(from: date)
    }

    private func monthCells(for date: Date, today: Date, calendar: Calendar) -> [DayCell] {
        guard let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: date)),
              let daysRange = calendar.range(of: .day, in: .month, for: monthStart),
              let prevMonth = calendar.date(byAdding: .month, value: -1, to: monthStart),
              let prevRange = calendar.range(of: .day, in: .month, for: prevMonth) else {
            return []
        }
        let weekday = calendar.component(.weekday, from: monthStart) // 1=Sun..7=Sat
        let leading = (weekday + 5) % 7 // Mon=0..Sun=6
        let prevTotal = prevRange.count

        var cells: [DayCell] = []
        var idx = 0
        if leading > 0 {
            for offset in (prevTotal - leading + 1)...prevTotal {
                cells.append(DayCell(id: idx, day: offset, inMonth: false, isToday: false))
                idx += 1
            }
        }
        let todayComps = calendar.dateComponents([.year, .month, .day], from: today)
        let monthComps = calendar.dateComponents([.year, .month], from: monthStart)
        let isCurrentMonth = todayComps.year == monthComps.year && todayComps.month == monthComps.month
        for d in daysRange {
            cells.append(DayCell(id: idx, day: d, inMonth: true, isToday: isCurrentMonth && todayComps.day == d))
            idx += 1
        }
        var nextDay = 1
        while cells.count < 42 {
            cells.append(DayCell(id: idx, day: nextDay, inMonth: false, isToday: false))
            nextDay += 1
            idx += 1
        }
        return cells
    }
}

private extension Calendar {
    static var mondayFirst: Calendar {
        var cal = Calendar.current
        cal.firstWeekday = 2
        return cal
    }
}

private struct ToastPillView: View {
    let toast: ToastNotification
    let theme: MaterialTheme
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.10))
                    .frame(width: 38, height: 38)
                Image(systemName: toast.icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.92))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(toast.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.96))
                    .lineLimit(1)
                Text(toast.subtitle)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.62))
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 6) {
                Text(toast.timestamp)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.55))
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .frame(width: 22, height: 16)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
            }
        }
        .padding(.horizontal, 12)
        .frame(width: 330, height: 64)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(red: 0.12, green: 0.14, blue: 0.14).opacity(0.95))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8)
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onTapGesture { onDismiss() }
        .help("Click to dismiss")
    }
}
