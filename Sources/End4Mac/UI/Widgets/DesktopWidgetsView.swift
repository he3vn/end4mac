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
    case userCard, worldClock, imageConverter, clock, media, weather, cpu, ram, battery, calendar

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
    private let clockTimer = Timer.publish(every: 10, on: .main, in: .common).autoconnect()

    var body: some View {
        let theme = state.theme
        let activeDesignSize: CGSize = {
            if id == .userCard && state.userCardCompactStyle {
                return CGSize(width: 276, height: 244)
            }
            if id == .clock && state.clockCompactStyle {
                return CGSize(width: 420, height: 240)
            }
            if id == .weather && state.weatherThumbnailPath != nil {
                return CGSize(width: 396, height: 116)
            }
            return id.designSize
        }()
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
            .onReceive(clockTimer) { now = $0 }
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
        }
    }
}

/// Fits a widget's 1080p design onto smaller displays.
struct ScaledWidgetPanel: View {
    @Bindable var state = ShellState.shared
    let id: DesktopWidgetID
    let scale: CGFloat

    var body: some View {
        let designSize: CGSize = {
            if id == .userCard && state.userCardCompactStyle {
                return CGSize(width: 276, height: 244)
            }
            if id == .clock && state.clockCompactStyle {
                return CGSize(width: 420, height: 240)
            }
            if id == .weather && state.weatherThumbnailPath != nil {
                return CGSize(width: 396, height: 116)
            }
            return id.designSize
        }()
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

        if compact {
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

        if let thumbImg {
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
