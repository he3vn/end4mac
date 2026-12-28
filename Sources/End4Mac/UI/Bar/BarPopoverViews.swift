import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - StableBar "end4mac" theme popup tokens
// Mirrors the live StableBar popup styling on this Mac:
// surface #1d1d1ff0, 18pt corners, 0.5pt #ffffff1f border, 18/16 padding,
// inner cards at 7% white with 16pt corners, white text, white (dark) accent,
// 28pt filled sliders with an icon on the fill, 28pt round buttons.

enum PopupStyle {
    static let foreground = Color.white
    static let muted: Double = 0.6
    static let accent = Color.white
    static let accentText = Color(red: 29 / 255, green: 29 / 255, blue: 31 / 255)
    static let surface = Color(red: 29 / 255, green: 29 / 255, blue: 31 / 255)
    static let surfaceRaised = Color(red: 58 / 255, green: 58 / 255, blue: 61 / 255)
    static let cardFill = Color.white.opacity(0.07)
    static let hoverFill = Color.white.opacity(0.08)
    static let hairline = Color.white.opacity(0x1f / 255.0)
    static let border = Color.white.opacity(0x1f / 255.0)
    static let track = Color.white.opacity(0x26 / 255.0)
    static let cornerRadius: CGFloat = 18
    static let cardRadius: CGFloat = 16
    static let hPad: CGFloat = 18
    static let vPad: CGFloat = 16
}

/// StableBar's popup surface with glass disabled: the theme's `surface`
/// token `#1d1d1ff0` laid straight over the desktop, no backdrop blur.
struct PopupBackdrop: View {
    var body: some View {
        PopupStyle.surface.opacity(240.0 / 255.0)
    }
}

/// Chooses the dropdown for the currently open bar popup.
struct BarPopupContent: View {
    let kind: BarPopupKind

    var body: some View {
        Group {
            switch kind {
            case .battery:
                BatteryPopup()
            case .sound:
                SoundPopup()
            case .quickToggles:
                QuickTogglesPopup()
            case .weather:
                WeatherPopup()
            case .notifications:
                NotificationsPopup()
            case .media:
                MediaPopup()
            case .clock:
                ClockPopup()
            }
        }
        .frame(width: kind.width, alignment: .leading)
        .background(PopupBackdrop())
        .clipShape(RoundedRectangle(cornerRadius: PopupStyle.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: PopupStyle.cornerRadius)
                .strokeBorder(PopupStyle.border, lineWidth: 0.5)
        )
        .foregroundStyle(PopupStyle.foreground)
        .environment(\.colorScheme, .dark)
        .tint(.white)
    }
}

// MARK: - Shared StableBar-style components

/// Inner card: 7% white rounded rectangle with 12pt padding and 10pt spacing,
/// as used by Sound details and Quick toggles.
struct PopupCard<Content: View>: View {
    var spacing: CGFloat = 10
    var padding: CGFloat = 12
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            content()
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: PopupStyle.cardRadius)
                .fill(PopupStyle.cardFill)
        )
    }
}

/// Card heading with an optional small 11pt description under it (Sound, Microphone, Wi-Fi…).
struct PopupCardTitle: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(PopupStyle.foreground)
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(PopupStyle.foreground.opacity(PopupStyle.muted))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PopupDivider: View {
    var body: some View {
        Rectangle()
            .fill(PopupStyle.hairline)
            .frame(height: 1)
    }
}

/// 5pt capsule meter: 10% white track, white fill.
struct PopupMeter: View {
    let value: Double
    var height: CGFloat = 5

    var body: some View {
        GeometryReader { proxy in
            let clamped = max(0, min(1, value))
            ZStack(alignment: .leading) {
                Capsule().fill(PopupStyle.foreground.opacity(0.10))
                Capsule()
                    .fill(PopupStyle.accent)
                    .frame(width: proxy.size.width * clamped)
            }
        }
        .frame(height: height)
    }
}

/// 11pt key/value row: muted label, monospaced value.
struct PopupDetailRow: View {
    let label: String
    let value: String
    var valueColor: Color = PopupStyle.foreground

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .foregroundStyle(PopupStyle.foreground.opacity(PopupStyle.muted))
            Spacer(minLength: 4)
            Text(value)
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(valueColor)
        }
        .font(.system(size: 11))
    }
}

/// Essentials-style link: 12pt medium accent text with a leading symbol.
struct PopupEssentialsLink: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: PopupSymbol.resolve(symbol))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PopupStyle.accent)
                .padding(.vertical, 3)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(hovering ? 0.7 : 1)
        .onHover { hovering = $0 }
    }
}

/// Text-only accent link with a hover underline, as in Sound details and Quick toggles.
struct PopupSoundLink: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PopupStyle.accent)
                .underline(hovering)
                .padding(.vertical, 2)
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// Round-square icon button (Control Center style). White fill with dark glyph when active,
/// 10% white with a white glyph otherwise; 28pt in cards, 34pt for tools.
struct StableRoundButton: View {
    let symbol: String
    var active: Bool = false
    var size: CGFloat = 28
    var help: String = ""
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            let shape = RoundedRectangle(cornerRadius: min(PopupStyle.cornerRadius, size / 2))
            ZStack {
                shape.fill(active ? PopupStyle.accent : PopupStyle.foreground.opacity(hovering ? 0.18 : 0.10))
                if active && hovering {
                    shape.fill(PopupStyle.accentText.opacity(0.15))
                }
                Image(systemName: PopupSymbol.resolve(symbol))
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(active ? PopupStyle.accentText : PopupStyle.foreground)
            }
            .frame(width: size, height: size)
            .scaleEffect(hovering ? 1.05 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

/// Filled slider matching StableBar's: 28pt tall, 12% white track, white fill that starts
/// as a cap as wide as the slider is tall, with an SF Symbol (variable value where supported)
/// on the leading cap in the accent's text color.
struct PopupFilledSlider: View {
    @Binding var value: Double
    var icon: String? = nil
    var iconSize: CGFloat = 12
    var height: CGFloat = 28

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let cap = min(height, width / 2)
            let fraction = CGFloat(max(0, min(1, value)))
            let fillWidth = cap + (width - cap) * fraction
            let level = max(0, min(1, (fillWidth - cap) / max(width - cap, 1)))
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: height / 2)
                    .fill(PopupStyle.foreground.opacity(0.12))
                RoundedRectangle(cornerRadius: height / 2)
                    .fill(PopupStyle.accent)
                    .frame(width: fillWidth)
                    .overlay(alignment: .leading) {
                        if let icon {
                            Image(systemName: PopupSymbol.resolve(icon), variableValue: level)
                                .font(.system(size: iconSize))
                                .foregroundStyle(PopupStyle.accentText)
                                .frame(width: cap, height: height)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: height / 2))
            }
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let x = max(0, min(width, drag.location.x))
                        let fraction = (x - cap / 2) / max(width - cap, 1)
                        value = Double(max(0, min(1, fraction)))
                    }
            )
        }
        .frame(height: height)
    }
}

/// Quick-toggle chip: 12pt medium label with a leading symbol, 30pt tall, 8pt corners.
struct PopupChip: View {
    let icon: String
    let title: String
    let isOn: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: PopupSymbol.resolve(icon))
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 14)
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(PopupStyle.foreground)
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(PopupStyle.foreground.opacity(isOn ? (hovering ? 0.30 : 0.22) : (hovering ? 0.14 : 0.09)))
            )
            .overlay {
                if isOn {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(PopupStyle.accent.opacity(0.6), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(title)
    }
}

/// SDymbol resolver so newer SF Symbols fall back gracefully on older macOS versions.
enum PopupSymbol {
    nonisolated(unsafe) private static var cache: [String: String] = [:]

    static func resolve(_ name: String) -> String {
        if let cached = cache[name] { return cached }
        let resolved: String
        if NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil {
            resolved = name
        } else {
            switch name {
            case "battery.100percent": resolved = "battery.100"
            case "cup.and.heat.waves.fill": resolved = "cup.and.saucer.fill"
            case "dot.radiowaves.left.and.right": resolved = "antenna.radiowaves.left.and.right"
            default: resolved = "questionmark.circle"
            }
        }
        cache[name] = resolved
        return resolved
    }
}

// MARK: - Battery (StableBar Battery essentials card, width 320)

struct BatteryPopup: View {
    var monitor = SystemMonitor.shared
    var quick = QuickSystem.shared

    private var power: StableBatteryGlyph.Power {
        if monitor.isCharging { return .charging }
        if monitor.batteryOnAC { return .plugged }
        return .battery
    }

    private var stateText: String {
        if monitor.isCharging { return "Charging" }
        if monitor.batteryOnAC { return "Connected to power" }
        return "On battery power"
    }

    private var minutes: Int {
        monitor.isCharging ? monitor.batteryMinutesToFull : monitor.batteryMinutesToEmpty
    }

    private var healthText: String {
        monitor.batteryCondition == "Normal" ? "Normal" : "Service recommended"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                StableBatteryGlyph(
                    level: Double(monitor.batteryPercent) / 100,
                    power: monitor.hasBattery ? power : .plugged,
                    needsService: monitor.hasBattery && monitor.batteryCondition != "Normal",
                    iconSize: 28
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(monitor.hasBattery ? "\(monitor.batteryPercent)%" : "Power adapter")
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(PopupStyle.foreground)
                    Text(monitor.hasBattery ? stateText : "Connected to power")
                        .font(.system(size: 12))
                        .foregroundStyle(PopupStyle.foreground.opacity(PopupStyle.muted))
                }
                Spacer(minLength: 0)
            }

            if monitor.hasBattery {
                PopupMeter(value: Double(monitor.batteryPercent) / 100)
                if minutes > 0 {
                    PopupDetailRow(
                        label: monitor.isCharging ? "Until full" : "Time remaining",
                        value: "\(minutes / 60)h \(minutes % 60)m"
                    )
                }
                PopupDetailRow(label: "Battery health", value: healthText)
            }

            PopupDivider()

            PopupEssentialsLink(title: "Battery settings", symbol: "battery.100percent") {
                quick.openBatterySettings()
                BarPopupController.shared.dismiss()
            }
        }
        .padding(.horizontal, PopupStyle.hPad)
        .padding(.vertical, PopupStyle.vPad)
    }
}

/// Battery glyph matching StableBar's BatteryGlyph (dimmed outline + nub, bold fill,
/// bolt/plug when charging, orange service badge).
struct StableBatteryGlyph: View {
    enum Power: Equatable {
        case battery, charging, plugged
    }

    let level: Double
    let power: Power
    let needsService: Bool
    let iconSize: Double

    private var height: Double { (iconSize * 0.8).rounded() }
    private var bodyWidth: Double { (height * 2.1).rounded() }
    private var nubWidth: Double { max(1.5, height * 0.15) }
    private var size: CGSize { CGSize(width: bodyWidth + 0.5 + nubWidth, height: height) }

    var body: some View {
        Canvas { context, _ in draw(in: &context) }
            .frame(width: size.width, height: size.height)
    }

    private func draw(in context: inout GraphicsContext) {
        let line = max(1, height / 10)
        let outer = CGRect(x: 0, y: 0, width: bodyWidth, height: height)
        let radius = height * 0.3
        // Dimmed outline and nub, as in the menu bar, so the fill reads as the charge.
        var frame = context
        frame.opacity = 0.45
        frame.stroke(
            Path(roundedRect: outer.insetBy(dx: line / 2, dy: line / 2), cornerRadius: radius - line / 2),
            with: .color(.white),
            style: StrokeStyle(lineWidth: line)
        )
        let nub = CGRect(x: bodyWidth + 0.5, y: height * 0.32, width: nubWidth, height: height * 0.36)
        frame.fill(Path(roundedRect: nub, cornerRadius: nubWidth * 0.7), with: .color(.white))

        let inset = line + max(1, height / 10)
        let inner = outer.insetBy(dx: inset, dy: inset)
        let clampedLevel = level.isFinite ? min(max(level, 0), 1) : 0
        if clampedLevel > 0 {
            let fill = CGRect(x: inner.minX, y: inner.minY, width: max(inner.height * 0.3, inner.width * clampedLevel), height: inner.height)
            let color: Color = power == .battery && clampedLevel <= 0.1 ? .red : .white
            context.fill(Path(roundedRect: fill, cornerRadius: max(0, radius - inset)), with: .color(color))
        }

        let symbol: (name: String, height: Double)?
        switch power {
        case .battery: symbol = nil
        case .charging: symbol = ("bolt.fill", height * 1.05)
        case .plugged: symbol = ("powerplug.fill", inner.height * 1.05)
        }
        if let symbol {
            var image = context.resolve(Image(systemName: symbol.name))
            let width = image.size.width / max(image.size.height, 1) * symbol.height
            let rect = CGRect(x: outer.midX - width / 2, y: outer.midY - symbol.height / 2, width: width, height: symbol.height)
            knockOut(image, in: rect, gap: line * 1.1, from: &context)
            image.shading = .color(.white)
            context.draw(image, in: rect)
        }

        if needsService {
            let diameter = (height * 0.66).rounded()
            let badge = CGRect(x: size.width - diameter, y: 0, width: diameter, height: diameter)
            var cut = context
            cut.blendMode = .destinationOut
            cut.fill(Path(ellipseIn: badge.insetBy(dx: -line, dy: -line)), with: .color(.black))
            context.fill(Path(ellipseIn: badge), with: .color(.orange))
        }
    }

    private func knockOut(_ image: GraphicsContext.ResolvedImage, in rect: CGRect, gap: Double, from context: inout GraphicsContext) {
        var cut = context
        cut.blendMode = .destinationOut
        var mask = image
        mask.shading = .color(.black)
        for step in 0..<12 {
            let angle = Double(step) / 12 * 2 * .pi
            cut.draw(mask, in: rect.offsetBy(dx: cos(angle) * gap, dy: sin(angle) * gap))
        }
        cut.draw(mask, in: rect)
    }
}

// MARK: - Sound (StableBar SoundDetails, width 340)

struct SoundPopup: View {
    var monitor = SystemMonitor.shared
    var quick = QuickSystem.shared
    var mixer = AudioMixer.shared
    var state = ShellState.shared
    @State private var hoveringTrack = false

    private var volumeBinding: Binding<Double> {
        Binding(
            get: { Double(monitor.volumePercent) / 100.0 },
            set: { monitor.setVolume(Int((max(0, min(1, $0)) * 100).rounded())) }
        )
    }

    private var micBinding: Binding<Double> {
        Binding(
            get: { Double(quick.micVolume) / 100.0 },
            set: { quick.setMicVolume(Int((max(0, min(1, $0)) * 100).rounded())) }
        )
    }

    private var outputIcon: String {
        if monitor.isMuted || monitor.volumePercent <= 0 { return "speaker.slash.fill" }
        return "speaker.wave.3.fill"
    }

    private func openCurrentPlayer() {
        let appName = monitor.mediaApp
        if !appName.isEmpty,
           let app = NSWorkspace.shared.runningApplications.first(where: {
               $0.activationPolicy == .regular && $0.localizedName == appName
           }) {
            app.activate(options: [.activateAllWindows])
            return
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Music") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Output card
            PopupCard {
                PopupCardTitle(title: "Sound", detail: AudioControl.defaultOutputName())
                HStack(spacing: 8) {
                    PopupFilledSlider(value: volumeBinding, icon: outputIcon, iconSize: 12, height: 28)
                    StableRoundButton(
                        symbol: "speaker.slash.fill",
                        active: monitor.isMuted,
                        size: 28,
                        help: monitor.isMuted ? "Unmute sound" : "Mute sound"
                    ) {
                        monitor.toggleMute()
                    }
                }
            }

            // Input card
            PopupCard {
                PopupCardTitle(title: "Microphone", detail: AudioControl.defaultInputName())
                HStack(spacing: 8) {
                    PopupFilledSlider(value: micBinding, icon: "mic.fill", iconSize: 12, height: 28)
                    StableRoundButton(
                        symbol: "mic.slash.fill",
                        active: quick.micMuted,
                        size: 28,
                        help: quick.micMuted ? "Unmute microphone" : "Mute microphone"
                    ) {
                        quick.toggleMicMute()
                        monitor.refreshVolume()
                    }
                }
            }

            // Now playing card (shown only while something is playing, like SoundDetails)
            if !monitor.mediaTitle.isEmpty {
                PopupCard {
                    HStack(spacing: 8) {
                        Button {
                            openCurrentPlayer()
                            BarPopupController.shared.dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                AlbumArtworkView(artwork: monitor.mediaArtwork, size: 44, radius: 8, iconSize: 18, soundStyle: true)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(monitor.mediaTitle)
                                            .font(.system(size: 13, weight: .semibold))
                                            .lineLimit(1)
                                        PopupEqualizer(playing: monitor.isMediaPlaying, height: 10)
                                            .fixedSize()
                                    }
                                    if !monitor.mediaArtist.isEmpty {
                                        Text(monitor.mediaArtist)
                                            .font(.system(size: 11))
                                            .opacity(PopupStyle.muted)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(4)
                            .background(
                                RoundedRectangle(cornerRadius: 16)
                                    .fill(PopupStyle.foreground.opacity(hoveringTrack ? 0.08 : 0))
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(-4)
                        .onHover { hoveringTrack = $0 }
                        .help("Open the playing app")

                        HStack(spacing: 2) {
                            SoundMediaButton(symbol: "backward.fill", size: 13, help: "Previous") {
                                monitor.mediaPrevious()
                            }
                            SoundMediaButton(
                                symbol: monitor.isMediaPlaying ? "pause.fill" : "play.fill",
                                size: 18,
                                help: monitor.isMediaPlaying ? "Pause" : "Play"
                            ) {
                                monitor.mediaPlayPause()
                            }
                            SoundMediaButton(symbol: "forward.fill", size: 13, help: "Next") {
                                monitor.mediaNext()
                            }
                        }
                    }
                }
            }

            // Per-app mixer, like StableBar's Sound details: every app that
            // plays sound (plus the apps pinned here) gets its own volume.
            if mixer.isAvailable {
                SoundAppsCard(mixer: mixer, state: state)
            }

            PopupSoundLink(title: "Sound Settings…") {
                quick.openSoundSettings()
                BarPopupController.shared.dismiss()
            }
        }
        .padding(.horizontal, PopupStyle.hPad)
        .padding(.vertical, PopupStyle.vPad)
        .onAppear {
            quick.refresh(full: true)
            mixer.setPopupActive(true)
        }
        .onDisappear {
            mixer.setPopupActive(false)
        }
        .onChange(of: mixer.state.permission) { _, _ in
            BarPopupController.shared.refreshLayout()
        }
        .onChange(of: mixer.state.apps) { _, _ in
            BarPopupController.shared.refreshLayout()
        }
        .onChange(of: state.mixerPinnedApps) { _, _ in
            BarPopupController.shared.refreshLayout()
        }
    }
}

// MARK: - Sound › Apps mixer card

/// The Sound popup's Apps card: one row per audio app with its icon, name,
/// optional boost badge, white volume slider (past a 100% detent into boost),
/// percent label, mute button and a button that opens the app. The plus menu
/// adds running apps or any app from Applications; pinned apps stay listed.
private struct SoundAppsCard: View {
    @Bindable var mixer: AudioMixer
    @Bindable var state: ShellState
    @State private var hoveringAdd = false

    private var apps: [MixerState.App] { mixer.shownApps }

    var body: some View {
        let permission = mixer.state.permission
        PopupCard(spacing: 12) {
            HStack(spacing: 6) {
                PopupCardTitle(title: "Apps", detail: nil)
                Spacer(minLength: 4)
                addMenu
            }

            VStack(alignment: .leading, spacing: 10) {
                if apps.isEmpty {
                    Text("No app is playing sound")
                        .font(.system(size: 12))
                        .foregroundStyle(PopupStyle.foreground.opacity(PopupStyle.muted))
                } else if apps.count > 5 {
                    ScrollView(.vertical, showsIndicators: false) {
                        appRows
                    }
                    .frame(height: CGFloat(apps.count) * 48 - 10)
                } else {
                    appRows
                }

                switch permission {
                case .denied:
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Allow End4Mac under System Audio Recording to change each app’s sound.")
                            .font(.system(size: 11))
                            .foregroundStyle(PopupStyle.foreground.opacity(PopupStyle.muted))
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 6) {
                            PopupSoundLink(title: "Ask Again") {
                                mixer.retryPermission()
                            }
                            Text("·").foregroundStyle(PopupStyle.foreground.opacity(0.35))
                            PopupSoundLink(title: "Privacy Settings…") {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                        }
                        .padding(.leading, -4)
                    }
                case .unknown where !apps.isEmpty:
                    Text("Changing an app asks for System Audio Recording.")
                        .font(.system(size: 11))
                        .foregroundStyle(PopupStyle.foreground.opacity(PopupStyle.muted))
                        .fixedSize(horizontal: false, vertical: true)
                default:
                    EmptyView()
                }
            }
        }
    }

    private var appRows: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(apps) { app in
                SoundAppRow(app: app, mixer: mixer, state: state)
            }
        }
    }

    private var addMenu: some View {
        Menu {
            let shownIDs = Set(apps.map(\.id))
            let running = NSWorkspace.shared.runningApplications
                .filter { $0.activationPolicy == .regular }
                .filter { app in
                    guard let id = app.bundleIdentifier else { return false }
                    return !shownIDs.contains(id)
                }
                .sorted { ($0.localizedName ?? "") .localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }
            if running.isEmpty {
                Text("Every running app is already listed")
            } else {
                Section("Running Apps") {
                    ForEach(running, id: \.bundleIdentifier) { app in
                        Button {
                            guard let id = app.bundleIdentifier else { return }
                            state.pinMixerApp(bundleID: id, name: app.localizedName ?? id, path: app.bundleURL?.path)
                        } label: {
                            Label(app.localizedName ?? "App", image: "app")
                        }
                    }
                }
            }
            Divider()
            Button {
                chooseApp()
            } label: {
                Label("Choose App…", systemImage: "folder")
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .bold))
                Text("Add App")
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(PopupStyle.accent)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                Capsule().fill(PopupStyle.foreground.opacity(hoveringAdd ? 0.16 : 0.08))
            )
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { hoveringAdd = $0 }
        .help("Pin an app to the mixer so it always appears here")
    }

    /// Lets the person pick any .app bundle (not only running ones) and pins it.
    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.title = "Add an App to the Sound Mixer"
        panel.prompt = "Add App"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let bundle = Bundle(url: url)
        let id = bundle?.bundleIdentifier ?? url.deletingPathExtension().lastPathComponent
        let name = bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? url.deletingPathExtension().lastPathComponent
        state.pinMixerApp(bundleID: id, name: name, path: url.path)
    }
}

/// One app row in the Sound popup's Apps card.
private struct SoundAppRow: View {
    let app: MixerState.App
    @Bindable var mixer: AudioMixer
    @Bindable var state: ShellState
    @State private var hoveringOpen = false

    private var setting: MixerState.Setting { mixer.state.setting(app.id) }
    private var isPinned: Bool { state.mixerPinnedApps.contains { $0.bundleID == app.id || $0.name == app.name } }
    private var muted: Bool { setting.muted }

    /// Whether the app is actually playing right now. CoreAudio keeps a paused
    /// browser tab's stream marked as outputting (Twitch, YouTube…), so when
    /// MediaRemote says the media app is paused, trust that instead.
    private var isPlayingNow: Bool {
        guard app.playing else { return false }
        let monitor = SystemMonitor.shared
        if monitor.hasMedia, !monitor.isMediaPlaying,
           app.id == monitor.mediaBundleID || app.name == monitor.mediaApp {
            return false
        }
        return true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                MixerAppIcon(bundleID: app.id, name: app.name, size: 18)
                Text(app.name)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                if isPlayingNow {
                    PopupEqualizer(playing: true, height: 9)
                        .fixedSize()
                }
                if setting.boost > 1.01 {
                    boostBadge
                }
                Spacer(minLength: 4)
                if isPinned && !isPlayingNow {
                    Text("Pinned")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(PopupStyle.foreground.opacity(0.45))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: setting.boost > 1.01)
            HStack(spacing: 8) {
                MixerMiniSlider(volume: setting.volume, boost: setting.boost, muted: muted) { volume, boost in
                    if volume != setting.volume { mixer.setVolume(volume, of: app.id) }
                    if abs(boost - setting.boost) > 0.0001 { mixer.setBoost(boost, of: app.id) }
                }
                StableRoundButton(
                    symbol: "speaker.slash.fill",
                    active: muted,
                    size: 24,
                    help: muted ? "Unmute \(app.name)" : "Mute \(app.name)"
                ) {
                    mixer.setMuted(!muted, of: app.id)
                }
                openButton
            }
            .disabled(mixer.state.permission == .denied)
        }
        .contextMenu {
            if isPinned {
                Button("Remove from Apps") {
                    state.unpinMixerApp(bundleID: app.id)
                }
            }
            Button("Reset to macOS Volume") {
                mixer.reset(app.id)
            }
            Menu("Output") {
                Button("Default Output") { mixer.setOutput(nil, of: app.id) }
                ForEach(mixer.state.outputs, id: \.uid) { device in
                    Button(device.name) { mixer.setOutput(device.uid, of: app.id) }
                }
            }
            Divider()
            Button("Open \(app.name)") { openApp() }
        }
    }

    private var boostBadge: some View {
        HStack(spacing: 3) {
            Image(systemName: "bolt.fill")
                .font(.system(size: 8.5, weight: .semibold))
            Text("\(Int((setting.boost * 100).rounded()))%")
                .font(.system(size: 9.5, weight: .semibold))
                .monospacedDigit()
        }
        .foregroundStyle(PopupStyle.accent)
        .padding(.horizontal, 5.5)
        .padding(.vertical, 1.5)
        .background(Capsule().fill(PopupStyle.accent.opacity(0.15)))
        .fixedSize()
        .help("Boosted past 100% with a soft limiter so it doesn’t clip")
    }

    private var openButton: some View {
        Button {
            openApp()
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(PopupStyle.foreground.opacity(hoveringOpen ? 0.18 : 0.10))
                Image(systemName: MixerAppLauncher.isRunning(app.id) ? "arrow.up.forward.app.fill" : "arrow.up.forward.app")
                    .font(.system(size: 24 * 0.4, weight: .semibold))
                    .foregroundStyle(PopupStyle.foreground)
            }
            .frame(width: 24, height: 24)
            .scaleEffect(hoveringOpen ? 1.05 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hoveringOpen = $0 }
        .help(MixerAppLauncher.isRunning(app.id) ? "Bring \(app.name) to the front" : "Open \(app.name)")
    }

    private func openApp() {
        let pinnedPath = state.mixerPinnedApps.first { $0.bundleID == app.id || $0.name == app.name }?.path
        MixerAppLauncher.open(bundleID: app.id, name: app.name, path: pinnedPath)
    }
}

/// App icon for a mixer row: the app's real icon when it can be found,
/// otherwise a generic app glyph.
private struct MixerAppIcon: View {
    let bundleID: String
    let name: String
    let size: CGFloat

    var body: some View {
        Image(nsImage: Self.icon(bundleID: bundleID, name: name))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }

    private static func icon(bundleID: String, name: String) -> NSImage {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        if let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID }) {
            return running.icon ?? NSWorkspace.shared.icon(for: .application)
        }
        return NSWorkspace.shared.icon(for: .application)
    }
}

/// Opens (or brings to the front) an app listed in the Sound mixer.
enum MixerAppLauncher {
    static func isRunning(_ bundleID: String) -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundleID }
    }

    static func open(bundleID: String, name: String, path: String? = nil) {
        if let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID }) {
            app.activate(options: [.activateAllWindows])
            return
        }
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            ?? (path.map { URL(fileURLWithPath: $0) })
        if let url, FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}

/// Mini volume slider for an app row: 20pt tall, white fill, with the unity
/// (100%) detent at 70% and a percent label on its trailing side. Dragging
/// past the detent boosts the app up to 300%.
private struct MixerMiniSlider: View {
    let volume: Double
    let boost: Double
    let muted: Bool
    let onChange: (_ volume: Double, _ boost: Double) -> Void
    @State private var hovering = false

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height: CGFloat = 20
            let cap = min(height, width / 2)
            let position = muted ? 0 : MixerSliderScale.position(volume: volume, boost: boost)
            let fillWidth = cap + (width - cap) * CGFloat(position)
            let boostX = cap + MixerSliderScale.unity * (width - cap)
            let boosted = !muted && position > MixerSliderScale.unity + 0.001
            let atUnity = !muted && abs(position - MixerSliderScale.unity) < 0.001
            let percent = Int(((muted ? 0 : volume * boost) * 100).rounded())

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: height / 2)
                    .fill(PopupStyle.foreground.opacity(hovering ? 0.16 : 0.12))
                RoundedRectangle(cornerRadius: height / 2)
                    .fill(PopupStyle.accent.opacity(muted ? 0.32 : 1))
                    .frame(width: max(height, fillWidth))

                // 100% detent mark.
                RoundedRectangle(cornerRadius: 0.75)
                    .fill(boosted ? PopupStyle.accentText.opacity(0.5) : PopupStyle.foreground.opacity(atUnity ? 0.65 : 0.35))
                    .frame(width: atUnity ? 2 : 1.2, height: height * (atUnity ? 0.6 : 0.42))
                    .offset(x: boostX - (atUnity ? 1 : 0.6))

                Text("\(percent)%")
                    .font(.system(size: 9.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(
                        muted ? Color.white.opacity(0.5)
                            : (boosted || atUnity ? PopupStyle.accentText.opacity(boosted ? 0.85 : 0.75) : Color.white.opacity(0.55))
                    )
                    .frame(width: width - 8, alignment: .trailing)
                    .offset(x: -4)
            }
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let x = max(0, min(width, drag.location.x))
                        let raw = (x - cap / 2) / max(width - cap, 1)
                        let choice = MixerSliderScale.setting(at: Double(raw))
                        onChange(choice.volume, choice.boost)
                    }
            )
        }
        .frame(height: 20)
        .help("\(Int(((muted ? 0 : volume * boost) * 100).rounded()))% — drag past the notch to boost")
        .accessibilityLabel("App volume")
        .accessibilityValue("\(Int(((muted ? 0 : volume * boost) * 100).rounded()))%")
    }
}

/// StableBar's Equalizer: four rounded bars in the accent, the still heights
/// [0.55, 1, 0.4, 0.75] while playing, 0.22 when paused.
struct PopupEqualizer: View {
    let playing: Bool
    var height: CGFloat = 10
    var color: Color = PopupStyle.accent

    private static let bars: [(period: Double, phase: Double)] = [(1.56, 0.4), (2.1, 2.3), (1.32, 4.1), (1.84, 1.2)]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: height / 6) {
                ForEach(Self.bars.indices, id: \.self) { index in
                    let level: Double = playing
                        ? 0.5 + 0.5 * abs(sin(t * 2 * .pi / Self.bars[index].period + Self.bars[index].phase))
                        : 0.22
                    RoundedRectangle(cornerRadius: height / 12)
                        .fill(color)
                        .frame(width: height / 6, height: height * max(0.18, level))
                }
            }
            .frame(width: height * 7 / 6, height: height, alignment: .bottom)
        }
        .accessibilityLabel(playing ? "Playing" : "Paused")
    }
}

/// Previous / play-pause / next icon button inside the Sound details' now-playing
/// card: 30pt square, faint hover fill, no resting background.
struct SoundMediaButton: View {
    let symbol: String
    let size: CGFloat
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: PopupSymbol.resolve(symbol))
                .font(.system(size: size))
                .foregroundStyle(PopupStyle.foreground)
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 15)
                        .fill(PopupStyle.foreground.opacity(hovering ? 0.1 : 0))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

// MARK: - Quick toggles (StableBar QuickTogglesDetails, width 360)

private enum QuickExpandedTile {
    case wifi, bluetooth, keepAwake
}

struct QuickPill: View {
    let icon: String
    let title: String
    let status: String
    let isOn: Bool
    let expandable: Bool
    let expanded: Bool
    let onToggle: () -> Void
    let onExpand: () -> Void
    @State private var hoveringChevron = false

    var body: some View {
        HStack(spacing: 8) {
            // Reference-style circular toggle: solid white disc with a dark
            // glyph when on, faint disc with a white glyph when off.
            Button(action: onToggle) {
                ZStack {
                    Circle()
                        .fill(isOn ? PopupStyle.accent : PopupStyle.foreground.opacity(0.14))
                    if icon == "bluetooth" {
                        BluetoothGlyph()
                            .stroke(style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                            .frame(width: 11, height: 14)
                            .foregroundStyle(isOn ? PopupStyle.accentText : PopupStyle.foreground)
                    } else {
                        Image(systemName: PopupSymbol.resolve(icon))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(isOn ? PopupStyle.accentText : PopupStyle.foreground)
                    }
                }
                .frame(width: 28, height: 28)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Turn \(title) \(isOn ? "Off" : "On")")
            Button(action: onExpand) {
                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                        Text(status)
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .opacity(PopupStyle.muted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 2)
                    if expandable {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .opacity(hoveringChevron ? 0.9 : 0.5)
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                    }
                }
                .padding(4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(-4)
            .disabled(!expandable)
            .onHover { hoveringChevron = $0 }
            .accessibilityLabel(title)
            .accessibilityValue(status)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(PopupStyle.foreground)
    }
}

/// Segmented pill control (Keep Awake durations) drawn like StableBar's:
/// 8% white track, 2pt inset, selected segment in 22% accent with a 60% accent border.
struct PopupSegmented<Value: Hashable>: View {
    let options: [(title: String, value: Value)]
    let selected: Value?
    let onSelect: (Value) -> Void
    @State private var hovering: Value?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let isSelected = selected == option.value
                Button {
                    onSelect(option.value)
                } label: {
                    Text(option.title)
                        .font(.system(size: 12, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(PopupStyle.foreground)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background {
                            if !isSelected && hovering == option.value {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(PopupStyle.foreground.opacity(0.08))
                            }
                        }
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(PopupStyle.accent.opacity(0.22))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 6)
                                            .strokeBorder(PopupStyle.accent.opacity(0.6), lineWidth: 1)
                                    }
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { inside in
                    if inside {
                        hovering = option.value
                    } else if hovering == option.value {
                        hovering = nil
                    }
                }
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(PopupStyle.foreground.opacity(0.08))
        )
    }
}

struct QuickTogglesPopup: View {
    var quick = QuickSystem.shared
    var awake = KeepAwakeController.shared
    var btScanner = BluetoothScanner.shared
    @State private var expanded: QuickExpandedTile?
    @State private var localTick = Date()
    @State private var pendingNetwork: String?
    @State private var wifiPassword = ""
    @FocusState private var wifiPasswordFocused: Bool

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    /// The network this Mac is joined to, as StableBar lists it first.
    private var joinedWiFiSSID: String {
        quick.wifiSSID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// Networks this Mac saved that are in range, minus the one joined to.
    private var knownWiFiNetworks: [NearbyWiFiNetwork] {
        let current = joinedWiFiSSID
        return quick.nearbyWiFiNetworks
            .filter { $0.isSaved && (current.isEmpty || $0.ssid != current) }
            .sorted { $0.rssi > $1.rssi }
    }

    /// "Other Networks" leaves out the joined network and saved ones.
    private var otherWiFiNetworks: [NearbyWiFiNetwork] {
        let current = joinedWiFiSSID
        return quick.nearbyWiFiNetworks
            .filter { !$0.isSaved && (current.isEmpty || $0.ssid != current) }
            .sorted { $0.rssi > $1.rssi }
    }

    private func selectWiFiNetwork(_ network: NearbyWiFiNetwork) {
        guard quick.connectingWiFiSSID == nil else { return }
        // Open networks and secured networks saved in End4Mac's Keychain join
        // in one click with zero prompts. Only a secured network with no saved
        // password yet asks once (and remembers it after joining).
        if network.isSecure, !quick.hasSavedWiFiPassword(for: network.ssid) {
            pendingNetwork = network.ssid
            wifiPassword = ""
        } else {
            pendingNetwork = nil
            wifiPassword = ""
            quick.connectWiFi(ssid: network.ssid, password: nil)
        }
        refreshSoon()
    }

    private func joinPendingNetwork() {
        guard let ssid = pendingNetwork else { return }
        let password = wifiPassword
        pendingNetwork = nil
        wifiPassword = ""
        quick.connectWiFi(ssid: ssid, password: password.isEmpty ? nil : password)
        refreshSoon()
    }

    private var connectedBluetoothName: String? {
        quick.pairedBluetoothDevices.first(where: { $0.isConnected })?.name
    }

    /// Wi‑Fi pill subtitle: the saved network's name when macOS exposes it,
    /// otherwise "Connected"/"On" — never a misleading "Off".
    private var wifiPillStatus: String {
        guard quick.wifiPower else { return "Off" }
        if let ssid = quick.wifiSSID?.trimmingCharacters(in: .whitespacesAndNewlines), !ssid.isEmpty {
            return ssid
        }
        return quick.localIP.isEmpty ? "On" : "Connected"
    }

    /// Signal-strength level (0…1) used by the variable-value Wi‑Fi glyph.
    private func signalLevel(_ rssi: Int) -> Double {
        let clamped = max(-95, min(-45, rssi))
        return Double(clamped + 95) / 50.0
    }

    private func toggleWiFiExpanded() {
        if expanded == .wifi {
            expanded = nil
            pendingNetwork = nil
            wifiPassword = ""
        } else {
            expanded = .wifi
            quick.scanWiFi()
        }
        refreshSoon()
    }

    private func toggleBluetoothExpanded() {
        if expanded == .bluetooth {
            expanded = nil
            btScanner.stop()
        } else {
            expanded = .bluetooth
            quick.refresh(full: true)
            btScanner.start()
        }
        refreshSoon()
    }

    private var awakeStatus: String {
        guard awake.isActive else { return "Off" }
        guard let end = awake.endDate else { return "Until turned off" }
        let minutes = max(1, Int(ceil(end.timeIntervalSince(localTick) / 60)))
        return minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min left" : "\(minutes) min left"
    }

    private var selectedAwakePreset: Int?? {
        guard awake.isActive, let minutes = awake.activeMinutes else { return nil }
        return .some(minutes)
    }

    private func refreshSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            BarPopupController.shared.refreshLayout()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
            BarPopupController.shared.refreshLayout()
        }
    }

    private var keepAwakePresetOptions: [(title: String, value: Int?)] {
        [("15 min", 15), ("1 h", 60), ("4 h", 240), ("∞", nil)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Connections: Wi-Fi + Bluetooth (both expand in place)
            PopupCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 8) {
                        QuickPill(
                            icon: quick.wifiPower ? "wifi" : "wifi.slash",
                            title: "Wi‑Fi",
                            status: wifiPillStatus,
                            isOn: quick.wifiPower,
                            expandable: quick.wifiPower,
                            expanded: expanded == .wifi,
                            onToggle: {
                                quick.toggleWiFi()
                                if !quick.wifiPower {
                                    expanded = nil
                                    pendingNetwork = nil
                                    wifiPassword = ""
                                }
                                refreshSoon()
                            },
                            onExpand: toggleWiFiExpanded
                        )
                        QuickPill(
                            icon: "bluetooth",
                            title: "Bluetooth",
                            status: quick.bluetoothPower ? (connectedBluetoothName ?? "On") : "Off",
                            isOn: quick.bluetoothPower,
                            expandable: quick.bluetoothPower,
                            expanded: expanded == .bluetooth,
                            onToggle: {
                                quick.toggleBluetooth()
                                if !quick.bluetoothPower {
                                    expanded = nil
                                    btScanner.stop()
                                }
                                refreshSoon()
                            },
                            onExpand: toggleBluetoothExpanded
                        )
                    }

                    if expanded == .wifi { wifiDetails }
                    if expanded == .bluetooth { bluetoothDetails }
                }
            }

            // Keep Awake
            PopupCard {
                VStack(alignment: .leading, spacing: 10) {
                    QuickPill(
                        icon: "cup.and.heat.waves.fill",
                        title: "Keep Awake",
                        status: awakeStatus,
                        isOn: awake.isActive,
                        expandable: true,
                        expanded: expanded == .keepAwake,
                        onToggle: {
                            if awake.isActive {
                                awake.stop(silent: false)
                            } else {
                                awake.start(minutes: nil)
                            }
                            refreshSoon()
                        },
                        onExpand: {
                            expanded = expanded == .keepAwake ? nil : .keepAwake
                            refreshSoon()
                        }
                    )

                    if expanded == .keepAwake {
                        PopupSegmented(
                            options: keepAwakePresetOptions,
                            selected: selectedAwakePreset,
                            onSelect: { minutes in
                                awake.start(minutes: minutes)
                                refreshSoon()
                            }
                        )
                    }
                }
            }

            // Displays: one card per physical screen (HP 2311x, Built-in Display, …)
            // with its own name, resolution and — where macOS exposes it — its
            // own brightness slider, plus the Dark Mode chip.
            PopupCard {
                VStack(alignment: .leading, spacing: 12) {
                    if quick.displays.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "display")
                                .frame(width: 16)
                            Text("No displays found")
                                .font(.system(size: 12, weight: .medium))
                            Spacer(minLength: 4)
                        }
                        .opacity(0.7)
                    } else {
                        ForEach(Array(quick.displays.enumerated()), id: \.element.id) { index, display in
                            if index > 0 {
                                PopupDivider()
                            }
                            displaySection(display)
                        }
                    }
                    PopupChip(
                        icon: "circle.lefthalf.filled",
                        title: "Dark Mode",
                        isOn: quick.darkMode
                    ) {
                        quick.toggleDarkMode()
                    }
                }
            }

            // Tools: Lock Screen, Screenshot
            PopupCard {
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    StableRoundButton(symbol: "lock.fill", size: 34, help: "Lock Screen") {
                        BarPopupController.shared.dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
                            quick.lockScreen()
                        }
                    }
                    Spacer(minLength: 0)
                    StableRoundButton(symbol: "camera.viewfinder", size: 34, help: "Screenshot — select an area") {
                        BarPopupController.shared.dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            quick.takeScreenshot()
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, PopupStyle.hPad)
        .padding(.vertical, PopupStyle.vPad)
        .onAppear {
            quick.refresh(full: true)
            // Warm the network list as soon as Quick toggles opens so the
            // expanded Wi‑Fi section already has results when tapped.
            if quick.wifiPower, !quick.isScanningWiFi {
                quick.scanWiFi()
            }
            // Developer hooks to verify the expanded sections visually.
            if CommandLine.arguments.contains("--test-expand-wifi") {
                expanded = .wifi
                quick.scanWiFi()
                refreshSoon()
            } else if CommandLine.arguments.contains("--test-expand-bluetooth") {
                expanded = .bluetooth
                quick.refresh(full: true)
                btScanner.start()
                refreshSoon()
            }
        }
        .onChange(of: btScanner.isScanning) { _, _ in
            refreshSoon()
        }
        .onChange(of: quick.isScanningWiFi) { _, _ in
            refreshSoon()
        }
        .onChange(of: pendingNetwork) { _, newValue in
            if newValue == nil {
                wifiPasswordFocused = false
            }
            refreshSoon()
        }
        .onChange(of: quick.wifiFailedSSID) { _, newValue in
            // Wrong password: reopen the field under that network's row, as
            // StableBar does, so it can be typed again.
            if let ssid = newValue {
                pendingNetwork = ssid
                wifiPassword = ""
                quick.wifiConnectError = nil
                refreshSoon()
            }
        }
        .onReceive(ticker) { date in
            localTick = date
        }
    }

    // MARK: - Wi‑Fi details

    @ViewBuilder
    private func wifiRow(_ network: NearbyWiFiNetwork, current: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi", variableValue: signalLevel(network.rssi))
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(current ? PopupStyle.accentText : PopupStyle.foreground)
                .frame(width: 24, height: 24)
                .background(
                    Circle().fill(current ? PopupStyle.accent : PopupStyle.foreground.opacity(0.10))
                )
            Text(network.ssid)
                .font(.system(size: 12.5, weight: current ? .semibold : .regular))
                .foregroundStyle(PopupStyle.foreground)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if quick.connectingWiFiSSID == network.ssid {
                ProgressView()
                    .controlSize(.mini)
                    .tint(PopupStyle.foreground)
                    .scaleEffect(0.68)
                    .frame(width: 14, height: 14)
            } else if network.isSecure && !current {
                HStack(spacing: 5) {
                    if quick.hasSavedWiFiPassword(for: network.ssid) {
                        Image(systemName: "key.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(PopupStyle.accent.opacity(0.9))
                            .help("Saved in End4Mac — click to switch immediately")
                    }
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10))
                        .opacity(0.5)
                }
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 32)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Rows for a scanned network plus, under the selected one, StableBar's
    /// inline password field (and its error, if the join failed).
    @ViewBuilder
    private func networkSectionRows(_ networks: [NearbyWiFiNetwork]) -> some View {
        VStack(spacing: 2) {
            ForEach(networks) { network in
                Button {
                    selectWiFiNetwork(network)
                } label: {
                    wifiRow(network, current: false)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(PopupStyle.foreground.opacity(0.045))
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(network.isSecure
                      ? (quick.hasSavedWiFiPassword(for: network.ssid)
                         ? "Join \(network.ssid) (saved — one-click switch)"
                         : "Join \(network.ssid) (paste password once to save)")
                      : "Join \(network.ssid) (open network)")
                .contextMenu {
                    Button("Join \(network.ssid)") {
                        selectWiFiNetwork(network)
                    }
                    if quick.hasSavedWiFiPassword(for: network.ssid) {
                        Button("Copy Saved Password") {
                            _ = quick.copySavedWiFiPassword(for: network.ssid)
                        }
                        Button("Forget Saved Password") {
                            quick.forgetSavedWiFiPassword(for: network.ssid)
                        }
                    }
                    Divider()
                    Button("Open Wi‑Fi Settings…") {
                        quick.openNetworkSettings()
                        BarPopupController.shared.dismiss()
                    }
                }

                if pendingNetwork == network.ssid {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(passwordPrompt(for: network))
                            .font(.system(size: 11))
                            .opacity(0.6)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            SecureField("Password", text: $wifiPassword)
                                .textFieldStyle(.plain)
                                .font(.system(size: 12))
                                .foregroundStyle(PopupStyle.foreground)
                                .padding(.horizontal, 9)
                                .frame(height: 28)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(PopupStyle.foreground.opacity(0.10))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(PopupStyle.hairline, lineWidth: 0.5)
                                )
                                .focused($wifiPasswordFocused)
                                .onSubmit { joinPendingNetwork() }
                                .onAppear {
                                    // Focus the field and let the popup take
                                    // keys so the password can be typed.
                                    DispatchQueue.main.async {
                                        BarPopupController.shared.focusForTyping()
                                        wifiPasswordFocused = true
                                    }
                                }
                            Button {
                                if let pasted = NSPasteboard.general.string(forType: .string)?
                                    .trimmingCharacters(in: .whitespacesAndNewlines),
                                   !pasted.isEmpty {
                                    wifiPassword = pasted
                                }
                            } label: {
                                Image(systemName: "doc.on.clipboard")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(PopupStyle.foreground.opacity(0.85))
                                    .frame(width: 28, height: 28)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(PopupStyle.foreground.opacity(0.10))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .strokeBorder(PopupStyle.hairline, lineWidth: 0.5)
                                    )
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("Paste password from clipboard")

                            Button {
                                joinPendingNetwork()
                            } label: {
                                Text("Join")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(PopupStyle.accentText)
                                    .padding(.horizontal, 12)
                                    .frame(height: 28)
                                    .background(Capsule().fill(PopupStyle.accent))
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .disabled(wifiPassword.isEmpty || quick.connectingWiFiSSID != nil)
                            .opacity(wifiPassword.isEmpty ? 0.45 : 1)

                            Button {
                                pendingNetwork = nil
                                wifiPassword = ""
                                refreshSoon()
                            } label: {
                                Text("Cancel")
                                    .font(.system(size: 12, weight: .medium))
                                    .opacity(0.7)
                                    .frame(height: 28)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.leading, 34)
                    .padding(.trailing, 4)
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func passwordPrompt(for network: NearbyWiFiNetwork) -> String {
        if quick.wifiFailedSSID == network.ssid, let error = quick.wifiConnectError, !error.isEmpty {
            return error
        }
        if network.isSaved {
            return "Copy it once from macOS Wi‑Fi Settings and paste it here — End4Mac saves it for one-click switching."
        }
        return "Enter or paste the password — saved for one-click switching."
    }

    @ViewBuilder
    private var wifiDetails: some View {
        PopupDivider()
        VStack(alignment: .leading, spacing: 2) {
            // The network joined right now, at the top — as StableBar lists it.
            if quick.wifiPower {
                if !joinedWiFiSSID.isEmpty {
                    let current = NearbyWiFiNetwork(
                        id: joinedWiFiSSID,
                        ssid: joinedWiFiSSID,
                        rssi: -55,
                        isSecure: false,
                        isConnected: true,
                        isSaved: true
                    )
                    wifiRow(current, current: true)
                        .accessibilityElement(children: .combine)
                        .accessibilityValue("Connected")
                } else if !quick.localIP.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "wifi")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(PopupStyle.accentText)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(PopupStyle.accent))
                        Text("Connected")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(PopupStyle.foreground)
                        Spacer(minLength: 4)
                    }
                    .padding(.horizontal, 6)
                    .frame(height: 32)
                } else {
                    wifiRow(
                        NearbyWiFiNetwork(id: "not-connected", ssid: "Not connected", rssi: -100, isSecure: false, isConnected: false, isSaved: false),
                        current: false
                    )
                    .opacity(0.6)
                }

                if !quick.locationAuthorized && joinedWiFiSSID.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Allow End4Mac under Location Services to see the networks' names.")
                            .font(.system(size: 11))
                            .opacity(0.6)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
                                NSWorkspace.shared.open(url)
                            }
                        } label: {
                            Text("Privacy Settings…")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(PopupStyle.foreground)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                }
            }

            let known = Array(knownWiFiNetworks.prefix(10))
            if !known.isEmpty {
                Text("Known Networks")
                    .font(.system(size: 11, weight: .semibold))
                    .opacity(0.6)
                    .padding(.horizontal, 6)
                    .padding(.top, 6)
                networkSectionRows(known)
            }

            HStack(spacing: 6) {
                Text("Other Networks")
                    .font(.system(size: 11, weight: .semibold))
                    .opacity(0.6)
                if quick.isScanningWiFi {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(PopupStyle.foreground)
                        .scaleEffect(0.72)
                        .frame(width: 14, height: 14)
                }
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 6)
            .padding(.top, 6)

            let others = Array(otherWiFiNetworks.prefix(10))
            if others.isEmpty {
                Text(otherNetworksEmptyMessage)
                    .font(.system(size: 12))
                    .opacity(0.6)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                networkSectionRows(others)
            }

            PopupSoundLink(title: "Wi‑Fi Settings…") {
                quick.openNetworkSettings()
            }
            .padding(.horizontal, 2)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var otherNetworksEmptyMessage: String {
        if quick.isScanningWiFi {
            return "Scanning for networks…"
        }
        if quick.wifiScanFailed {
            return "Couldn't scan for networks. Tap refresh to try again."
        }
        return "No other networks found nearby"
    }

    // MARK: - Bluetooth details

    @ViewBuilder
    private var bluetoothDetails: some View {
        PopupDivider()
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(quick.bluetoothPower ? PopupStyle.accent : PopupStyle.foreground.opacity(0.14))
                    BluetoothGlyph()
                        .stroke(style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                        .frame(width: 11, height: 14)
                        .foregroundStyle(quick.bluetoothPower ? PopupStyle.accentText : PopupStyle.foreground)
                }
                .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(connectedBluetoothName ?? "Bluetooth")
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(connectedBluetoothName == nil ? (quick.bluetoothPower ? "On" : "Off") : "Connected")
                        .font(.system(size: 10.5))
                        .opacity(PopupStyle.muted)
                }
                Spacer(minLength: 4)
                if btScanner.isScanning {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(PopupStyle.foreground)
                        .scaleEffect(0.72)
                        .frame(width: 14, height: 14)
                }
            }

            Text("My Devices")
                .font(.system(size: 11, weight: .semibold))
                .opacity(PopupStyle.muted)

            if quick.pairedBluetoothDevices.isEmpty {
                Text("No devices paired")
                    .font(.system(size: 12))
                    .opacity(PopupStyle.muted)
                    .padding(.vertical, 2)
            } else {
                VStack(spacing: 2) {
                    ForEach(quick.pairedBluetoothDevices) { device in
                        HStack(spacing: 8) {
                            ZStack {
                                Circle().fill(PopupStyle.foreground.opacity(0.08))
                                Image(systemName: device.isConnected ? "headphones" : "dot.radiowaves.left.and.right")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .frame(width: 26, height: 26)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(device.name)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .lineLimit(1)
                                Text(device.isConnected ? "Connected" : "Not Connected")
                                    .font(.system(size: 10))
                                    .opacity(PopupStyle.muted)
                            }
                            Spacer(minLength: 4)
                            if device.isConnected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10, weight: .semibold))
                                    .opacity(0.8)
                            }
                        }
                        .padding(.horizontal, 6)
                        .frame(height: 34)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(PopupStyle.foreground.opacity(0.045))
                        )
                    }
                }
            }

            HStack(spacing: 6) {
                Text("Nearby")
                    .font(.system(size: 11, weight: .semibold))
                    .opacity(PopupStyle.muted)
                Spacer(minLength: 4)
                if !btScanner.isScanning {
                    Button {
                        btScanner.start()
                        refreshSoon()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10.5, weight: .semibold))
                            .opacity(0.6)
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Scan for nearby Bluetooth devices")
                }
            }

            if let status = btScanner.statusMessage {
                Text(status)
                    .font(.system(size: 11.5))
                    .opacity(PopupStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if btScanner.devices.isEmpty {
                Text(btScanner.isScanning ? "Looking for nearby devices…" : "No nearby devices found")
                    .font(.system(size: 11.5))
                    .opacity(PopupStyle.muted)
            } else {
                VStack(spacing: 2) {
                    ForEach(btScanner.devices.prefix(8)) { device in
                        HStack(spacing: 8) {
                            ZStack {
                                Circle().fill(PopupStyle.foreground.opacity(0.08))
                                Image(systemName: "dot.radiowaves.left.and.right")
                                    .font(.system(size: 10.5, weight: .semibold))
                            }
                            .frame(width: 26, height: 26)
                            Text(device.name)
                                .font(.system(size: 12.5, weight: .medium))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Image(systemName: "wifi", variableValue: signalLevel(device.rssi))
                                .font(.system(size: 10, weight: .semibold))
                                .opacity(0.6)
                        }
                        .padding(.horizontal, 6)
                        .frame(height: 30)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(PopupStyle.foreground.opacity(0.045))
                        )
                    }
                }
            }

            PopupSoundLink(title: "Bluetooth Settings…") {
                quick.openBluetoothSettings()
            }
            .padding(.horizontal, -4)
            .padding(.top, 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Per-display brightness card

    @ViewBuilder
    private func displaySection(_ display: QuickDisplay) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 16)
                Text(display.name)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(display.resolution)
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
                    .opacity(0.65)
                    .lineLimit(1)
                    .fixedSize()
            }
            .opacity(0.88)

            if display.canChangeBrightness {
                PopupFilledSlider(
                    value: Binding(
                        get: { quick.brightnessBindingValue(for: display.id) },
                        set: { quick.setBrightness($0, for: display.id) }
                    ),
                    icon: "sun.max.fill",
                    iconSize: 12,
                    height: 28
                )
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9, weight: .semibold))
                    Text("Brightness is controlled with this display's own buttons")
                        .font(.system(size: 10.5))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .foregroundStyle(PopupStyle.foreground.opacity(0.55))
                .padding(.horizontal, 9)
                .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 15).fill(PopupStyle.foreground.opacity(0.06)))
            }
        }
    }
}

// MARK: - Weather (essentials-card layout in StableBar tokens, width 320)

struct WeatherPopup: View {
    var monitor = SystemMonitor.shared
    var quick = QuickSystem.shared

    private var windText: String {
        let kmh = monitor.windSpeed * 3.6
        if kmh < 1 { return String(format: "%.1f m/s", monitor.windSpeed) }
        return "\(Int(kmh.rounded())) km/h"
    }

    private var visibilityText: String {
        if monitor.visibilityKm >= 10 { return "10+ km" }
        return String(format: "%.1f km", monitor.visibilityKm)
    }

    private var textLink: some View {
        EmptyView()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if monitor.hasWeather {
                HStack(spacing: 14) {
                    Image(systemName: monitor.weatherSymbolName)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(Color.white, Color.white.opacity(0.55))
                        .font(.system(size: 34, weight: .regular))
                        .frame(width: 46, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(monitor.temperatureC)°C")
                            .font(.system(size: 28, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text("\(monitor.weatherCondition) • \(monitor.cityDisplay)")
                            .font(.system(size: 12))
                            .foregroundStyle(PopupStyle.foreground.opacity(PopupStyle.muted))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }

                PopupDivider()

                HStack(alignment: .top, spacing: 24) {
                    VStack(spacing: 8) {
                        PopupDetailRow(label: "Humidity", value: "\(monitor.humidity)%")
                        PopupDetailRow(label: "Wind", value: windText)
                        PopupDetailRow(label: "Cloud cover", value: "\(monitor.cloudCover)%")
                    }
                    .frame(maxWidth: .infinity)

                    VStack(spacing: 8) {
                        PopupDetailRow(label: "Visibility", value: visibilityText)
                        PopupDetailRow(label: "Sunrise", value: monitor.sunrise)
                        PopupDetailRow(label: "Sunset", value: monitor.sunset)
                    }
                    .frame(maxWidth: .infinity)
                }

                PopupDivider()

                HStack(spacing: 12) {
                    Button {
                        WeatherService.shared.refresh()
                    } label: {
                        Text("Refresh")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.vertical, 2)
                            .padding(.horizontal, 4)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Refresh weather")

                    Spacer(minLength: 8)

                    Button {
                        quick.openWeatherApp()
                        BarPopupController.shared.dismiss()
                    } label: {
                        Label("Open Weather", systemImage: "arrow.up.right")
                            .font(.system(size: 12, weight: .medium))
                            .imageScale(.small)
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Open the Weather app")
                }
            } else {
                HStack(spacing: 14) {
                    Image(systemName: "location.circle")
                        .font(.system(size: 34, weight: .regular))
                        .foregroundStyle(PopupStyle.foreground.opacity(0.7))
                        .frame(width: 46, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Locating…")
                            .font(.system(size: 24, weight: .semibold, design: .rounded))
                        Text("Fetching weather from Open-Meteo")
                            .font(.system(size: 12))
                            .foregroundStyle(PopupStyle.foreground.opacity(PopupStyle.muted))
                    }
                    Spacer(minLength: 0)
                }

                PopupDivider()

                HStack(spacing: 12) {
                    PopupSoundLink(title: "Use my location") {
                        WeatherService.shared.requestLocationAccess()
                    }
                    .padding(.horizontal, -4)
                    Spacer(minLength: 8)
                    PopupSoundLink(title: "Refresh") {
                        WeatherService.shared.refresh()
                    }
                    .padding(.horizontal, -4)
                }
            }
        }
        .padding(.horizontal, PopupStyle.hPad)
        .padding(.vertical, PopupStyle.vPad)
    }
}

// MARK: - Notifications (StableBar-styled panel, width 360)

struct NotificationsPopup: View {
    @Bindable var state = ShellState.shared

    private var visibleNotifications: [ToastNotification] {
        Array(state.notifications.prefix(12))
    }

    private var listHeight: CGFloat {
        let rows = CGFloat(visibleNotifications.count)
        let content = rows * 50 + max(0, rows - 1)
        return min(max(content, 50), 260)
    }

    private func refreshSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            BarPopupController.shared.refreshLayout()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
            BarPopupController.shared.refreshLayout()
        }
    }

    private func clearAll() {
        withAnimation(.easeOut(duration: 0.18)) {
            state.notifications.removeAll()
            state.unreadNotificationCount = 0
        }
        refreshSoon()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Notifications")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(PopupStyle.foreground)
                Spacer(minLength: 8)
                if !state.notifications.isEmpty {
                    PopupSoundLink(title: "Clear all", action: clearAll)
                        .padding(.horizontal, -4)
                }
            }

            if state.notifications.isEmpty {
                VStack(spacing: 6) {
                    ZStack {
                        Circle().fill(PopupStyle.foreground.opacity(0.10))
                        Image(systemName: "bell.slash")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(PopupStyle.foreground.opacity(0.7))
                    }
                    .frame(width: 44, height: 44)
                    Text("No notifications")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PopupStyle.foreground)
                        .padding(.top, 4)
                    Text("New alerts appear here and as cards under the bar.")
                        .font(.system(size: 11))
                        .foregroundStyle(PopupStyle.foreground.opacity(PopupStyle.muted))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(Array(visibleNotifications.enumerated()), id: \.element.id) { index, notification in
                            NotificationPopupRow(notification: notification) {
                                withAnimation(.easeOut(duration: 0.18)) {
                                    state.notifications.removeAll { $0.id == notification.id }
                                }
                                refreshSoon()
                            }
                            if index < visibleNotifications.count - 1 {
                                PopupDivider()
                            }
                        }
                    }
                }
                .frame(height: listHeight)
                .background(
                    RoundedRectangle(cornerRadius: PopupStyle.cardRadius)
                        .fill(PopupStyle.cardFill)
                )
                .clipShape(RoundedRectangle(cornerRadius: PopupStyle.cardRadius))
            }

            PopupDivider()

            HStack(spacing: 8) {
                PopupSoundLink(title: "Notification Settings…") {
                    state.selectedSettingsTab = .bar
                    state.showSettingsWindow = true
                    BarPopupController.shared.dismiss()
                }
                .padding(.horizontal, -4)
                Spacer(minLength: 8)
                Text(state.notifications.isEmpty ? "No alerts" : "\(state.notifications.count) alert\(state.notifications.count == 1 ? "" : "s")")
                    .font(.system(size: 11))
                    .foregroundStyle(PopupStyle.foreground.opacity(PopupStyle.muted))
            }
        }
        .padding(.horizontal, PopupStyle.hPad)
        .padding(.vertical, PopupStyle.vPad)
        .onAppear {
            state.unreadNotificationCount = 0
        }
    }
}

struct NotificationPopupRow: View {
    let notification: ToastNotification
    let onRemove: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: onRemove) {
            HStack(alignment: .center, spacing: 10) {
                ZStack {
                    Circle().fill(PopupStyle.foreground.opacity(0.10))
                    Image(systemName: notification.icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PopupStyle.foreground)
                }
                .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(notification.title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(PopupStyle.foreground)
                        .lineLimit(1)
                    Text(notification.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(PopupStyle.foreground.opacity(PopupStyle.muted))
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                if hovering {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(PopupStyle.foreground.opacity(0.7))
                } else {
                    Text(notification.timestamp)
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(PopupStyle.foreground.opacity(0.42))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(hovering ? PopupStyle.hoverFill : Color.clear)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Dismiss notification")
    }
}

// MARK: - Media (StableBar now-playing package popup, width 330)

struct MediaPopup: View {
    var monitor = SystemMonitor.shared
    @State private var hoveringPlay = false

    private func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return "\(total / 60):" + String(format: "%02d", total % 60)
    }

    private func elapsedNow(at date: Date) -> Double {
        guard monitor.mediaDuration > 0 else { return 0 }
        var elapsed = monitor.mediaElapsed
        if monitor.isMediaPlaying {
            elapsed += max(0, date.timeIntervalSince(monitor.mediaUpdatedAt))
        }
        return max(0, min(monitor.mediaDuration, elapsed))
    }

    private var runningApp: NSRunningApplication? {
        let name = monitor.mediaApp
        guard !name.isEmpty else { return nil }
        return NSWorkspace.shared.runningApplications.first {
            $0.activationPolicy == .regular && $0.localizedName == name
        }
    }

    private var sourceName: String {
        if monitor.hasMedia, !monitor.mediaApp.isEmpty { return monitor.mediaApp }
        return "Music"
    }

    private var headerIcon: NSImage? {
        if let icon = runningApp?.icon { return icon }
        let bundleID: String?
        switch monitor.mediaApp.lowercased() {
        case "spotify": bundleID = "com.spotify.client"
        case "music": bundleID = "com.apple.Music"
        case "safari": bundleID = "com.apple.Safari"
        case "tv": bundleID = "com.apple.TV"
        case "podcasts": bundleID = "com.apple.podcasts"
        default: bundleID = monitor.hasMedia ? nil : "com.apple.Music"
        }
        guard let bundleID, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }

    private func openCurrentPlayer() {
        if let app = runningApp {
            app.activate(options: [.activateAllWindows])
            return
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Music") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    private func controlButton(symbol: String, width: CGFloat, height: CGFloat, iconSize: CGFloat, radius: CGFloat, action: @escaping () -> Void) -> some View {
        MediaControlButton(symbol: symbol, width: width, height: height, iconSize: iconSize, radius: radius, help: symbol, action: action)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header: app icon + app name + open arrow (opens the player)
            Button {
                openCurrentPlayer()
                BarPopupController.shared.dismiss()
            } label: {
                HStack(spacing: 6) {
                    if let icon = headerIcon {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 16, height: 16)
                    } else {
                        Image(systemName: "music.note")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(width: 16, height: 16)
                    }
                    Text(sourceName)
                        .font(.system(size: 11, weight: .medium))
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.forward")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 16, height: 16)
                }
                .foregroundStyle(PopupStyle.foreground.opacity(0.70))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open \(sourceName)")

            // Artwork + title / artist / album
            HStack(alignment: .top, spacing: 14) {
                AlbumArtworkView(
                    artwork: monitor.mediaArtwork,
                    size: 72,
                    radius: 6,
                    iconSize: 20
                )
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(monitor.hasMedia ? monitor.mediaTitle : "No media")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(PopupStyle.foreground)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        if monitor.hasMedia {
                            // StableBar's bouncing volume bars beside the track title.
                            PopupEqualizer(playing: monitor.isMediaPlaying, height: 12)
                                .fixedSize()
                                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
                        }
                    }
                    if monitor.hasMedia {
                        if !monitor.mediaArtist.isEmpty {
                            Text(monitor.mediaArtist)
                                .font(.system(size: 12))
                                .foregroundStyle(PopupStyle.foreground)
                                .lineLimit(1)
                        }
                        if !monitor.mediaAlbum.isEmpty && monitor.mediaAlbum != monitor.mediaArtist {
                            Text(monitor.mediaAlbum)
                                .font(.system(size: 12))
                                .foregroundStyle(PopupStyle.foreground.opacity(0.70))
                                .lineLimit(1)
                        }
                    } else {
                        Text("Nothing playing")
                            .font(.system(size: 12))
                            .foregroundStyle(PopupStyle.foreground.opacity(PopupStyle.muted))
                    }
                    Spacer(minLength: 0)
                }
                .frame(width: 166, alignment: .leading)
            }

            // Progress + times (only when the player reports a duration)
            if monitor.hasMedia && monitor.mediaDuration > 0 {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let elapsed = elapsedNow(at: context.date)
                    VStack(spacing: 5) {
                        GeometryReader { proxy in
                            let fraction = max(0, min(1, elapsed / max(1, monitor.mediaDuration)))
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(PopupStyle.track)
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(PopupStyle.foreground)
                                    .frame(width: proxy.size.width * fraction)
                            }
                        }
                        .frame(height: 4)
                        HStack {
                            Text(formatTime(elapsed))
                            Spacer()
                            Text(formatTime(monitor.mediaDuration))
                        }
                        .font(.system(size: 10))
                        .monospacedDigit()
                        .foregroundStyle(PopupStyle.foreground.opacity(0.70))
                    }
                }
            }

            // Controls: 15s back | previous | play/pause | next | 15s forward
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                if monitor.hasMedia {
                    MediaControlButton(symbol: "gobackward.15", width: 28, height: 28, iconSize: 12, radius: 8, help: "Back 15 seconds") {
                        monitor.mediaSkipBackward()
                    }
                    MediaControlButton(symbol: "backward.fill", width: 36, height: 32, iconSize: 15, radius: 8, help: "Previous") {
                        monitor.mediaPrevious()
                    }
                }
                Button {
                    monitor.mediaPlayPause()
                } label: {
                    ZStack {
                        Circle().fill(PopupStyle.foreground)
                        Image(systemName: monitor.hasMedia && monitor.isMediaPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(PopupStyle.surface)
                            .offset(x: monitor.hasMedia && monitor.isMediaPlaying ? 0 : 1.5)
                    }
                    .frame(width: 42, height: 42)
                    .opacity(hoveringPlay ? 0.8 : 1)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { hoveringPlay = $0 }
                .help(monitor.hasMedia && monitor.isMediaPlaying ? "Pause" : "Play")
                if monitor.hasMedia {
                    MediaControlButton(symbol: "forward.fill", width: 36, height: 32, iconSize: 15, radius: 8, help: "Next") {
                        monitor.mediaNext()
                    }
                    MediaControlButton(symbol: "goforward.15", width: 28, height: 28, iconSize: 12, radius: 8, help: "Forward 15 seconds") {
                        monitor.mediaSkipForward()
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(PopupStyle.foreground)
        }
        .padding(.horizontal, PopupStyle.hPad)
        .padding(.vertical, PopupStyle.vPad)
    }
}

/// Square symbol button used by the now-playing popup's control row:
/// hover fill in surfaceRaised, 8pt corners.
struct MediaControlButton: View {
    let symbol: String
    let width: CGFloat
    let height: CGFloat
    let iconSize: CGFloat
    let radius: CGFloat
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: PopupSymbol.resolve(symbol))
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(PopupStyle.foreground)
                .frame(width: width, height: height)
                .background(
                    RoundedRectangle(cornerRadius: radius)
                        .fill(hovering ? PopupStyle.surfaceRaised : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

/// Album artwork: the track's cover when MediaRemote provides it, otherwise
/// StableBar's placeholder — a 10% white tile with a music note in Sound
/// details, and the surfaceRaised tile in the Now playing popup.
struct AlbumArtworkView: View {
    let artwork: NSImage?
    let size: CGFloat
    var radius: CGFloat = 6
    var iconSize: CGFloat = 18
    var soundStyle: Bool = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        ZStack {
            if let artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .scaledToFill()
            } else {
                shape.fill(soundStyle ? PopupStyle.foreground.opacity(0.1) : PopupStyle.surfaceRaised)
                Image(systemName: "music.note")
                    .font(.system(size: iconSize))
                    .foregroundStyle(PopupStyle.foreground.opacity(0.5))
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
    }
}

// MARK: - Clock & calendar (StableBar ClockCalendar, width 320)

struct ClockPopup: View {
    @State private var offset = 0

    private let calendar: Calendar = .autoupdatingCurrent

    private static let monthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter
    }()

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "EEEE, d MMMM yyyy"
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter
    }()

    private var today: Date { Date() }

    private func monthStart(_ date: Date) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? date
    }

    private func days(offset: Int) -> [Date?] {
        let base = calendar.date(byAdding: .month, value: offset, to: monthStart(today)) ?? today
        let leading = (calendar.component(.weekday, from: base) - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: base)?.count ?? 30
        return (0..<42).map { index in
            guard (leading..<(leading + count)).contains(index) else { return nil }
            return calendar.date(byAdding: .day, value: index - leading, to: base)
        }
    }

    private func weekdaySymbols() -> [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return (0..<7).map { symbols[(first + $0) % 7] }
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = context.date
            let monthDate = calendar.date(byAdding: .month, value: offset, to: monthStart(now)) ?? now
            let cells = days(offset: offset)
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(Self.timeFormatter.string(from: now))
                        .font(.system(size: 34, weight: .medium, design: .rounded))
                        .monospacedDigit()
                    Text(Self.dateFormatter.string(from: now))
                        .font(.system(size: 12))
                        .foregroundStyle(PopupStyle.foreground.opacity(PopupStyle.muted))
                }

                PopupDivider()

                HStack(spacing: 0) {
                    Text(Self.monthFormatter.string(from: monthDate))
                        .font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 8)
                    Button {
                        offset -= 1
                    } label: {
                        Image(systemName: "chevron.left")
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Previous month")
                    Button {
                        offset += 1
                    } label: {
                        Image(systemName: "chevron.right")
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Next month")
                }

                VStack(spacing: 5) {
                    HStack(spacing: 0) {
                        ForEach(Array(weekdaySymbols().enumerated()), id: \.offset) { _, symbol in
                            Text(symbol)
                                .font(.system(size: 10, weight: .medium))
                                .opacity(0.45)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    VStack(spacing: 3) {
                        ForEach(0..<6, id: \.self) { row in
                            HStack(spacing: 0) {
                                ForEach(0..<7, id: \.self) { column in
                                    dayCell(cells[row * 7 + column], now: now)
                                }
                            }
                        }
                    }
                    .id(offset)
                }

                PopupDivider()

                HStack(spacing: 12) {
                    Button("Today") {
                        offset = 0
                    }
                    .disabled(offset == 0)
                    .opacity(offset == 0 ? 0.5 : 1)
                    Spacer(minLength: 4)
                    Button {
                        BarPopupController.shared.show(.notifications)
                    } label: {
                        Label("Notifications", systemImage: "bell")
                    }
                    .help("Open notifications")
                    Button {
                        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
                            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                        }
                        BarPopupController.shared.dismiss()
                    } label: {
                        Label("Open Calendar", systemImage: "arrow.up.right")
                    }
                    .help("Open Calendar")
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .imageScale(.small)
            }
        }
        .padding(.horizontal, PopupStyle.hPad)
        .padding(.vertical, PopupStyle.vPad)
    }

    @ViewBuilder
    private func dayCell(_ date: Date?, now: Date) -> some View {
        if let date {
            let isToday = calendar.isDate(date, inSameDayAs: now)
            Text(String(calendar.component(.day, from: date)))
                .font(.system(size: 12, weight: isToday ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(isToday ? PopupStyle.accentText : PopupStyle.foreground)
                .frame(width: 28, height: 28)
                .background(isToday ? PopupStyle.accent : Color.clear, in: Circle())
                .frame(maxWidth: .infinity)
        } else {
            Color.clear
                .frame(height: 28)
                .frame(maxWidth: .infinity)
        }
    }
}
