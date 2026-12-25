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
    case settings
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
    @State private var now = Date()
    @State private var inputLanguage = "us"
    @State private var measuredWidths: [String: CGFloat] = [:]
    @State private var hoveredItem: BarItemID?
    @State private var draggingItem: BarItemID?

    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    private let barInk = Color.white.opacity(0.96)
    private let barMuted = Color.white.opacity(0.62)
    /// Distance between the media pill and the right edge of the screen: 2pt,
    /// so the pill sits flush against the very edge like the reference bar.
    private let trailingInset: CGFloat = 2
    private let itemSpacing: CGFloat = 10

    var body: some View {
        GeometryReader { geo in
            let barWidth = geo.size.width
            let barHeight = geo.size.height
            let centers = itemCenters(barWidth: barWidth)

            ZStack(alignment: .topLeading) {
                ForEach(BarItemID.allCases, id: \.self) { id in
                    if isAvailable(id, widths: measuredWidths), let x = centers[id] {
                        arrangedItem(id, barWidth: barWidth)
                            .fixedSize()
                            .position(x: x, y: barHeight / 2)
                    }
                }
            }
            .frame(width: barWidth, height: barHeight, alignment: .topLeading)
            .coordinateSpace(name: "end4mac.bar")
            .onPreferenceChange(BarItemWidthKey.self) { widths in
                if widths != measuredWidths { measuredWidths = widths }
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
            now = date
            inputLanguage = currentInputLanguage()
            spaces.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWorkspace.activeSpaceDidChangeNotification)) { _ in
            spaces.refresh()
        }
    }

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
        case .settings: return 24
        case .leaderRight: return 120
        case .media: return 110
        }
    }

    private func itemWidth(_ id: BarItemID, _ widths: [String: CGFloat]) -> CGFloat {
        widths[id.rawValue] ?? fallbackWidth(id)
    }

    /// Centres for every bar item. Defaults rebuild the reference layout: the
    /// status cluster on the left, weather / focus / date / input centred as a
    /// group, and settings / leader / media pinned to the right edge. Any item
    /// the person dragged keeps its saved fraction of the bar width.
    private func itemCenters(barWidth: CGFloat) -> [BarItemID: CGFloat] {
        let widths = measuredWidths
        guard barWidth > 0 else { return [:] }
        var centers: [BarItemID: CGFloat] = [:]

        // Left: battery, sound, mic, Wi‑Fi, Bluetooth, notifications, leader, workspace.
        let leftIDs: [BarItemID] = [.battery, .volume, .mic, .wifi, .bluetooth, .notifications, .leaderLeft, .workspace]
        var x: CGFloat = 14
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

        // Right: settings, leader, media — the media pill sits at the very edge.
        let rightIDs: [BarItemID] = [.settings, .leaderRight, .media]
        let rightWidths = rightIDs.map { itemWidth($0, widths) }
        let rightTotal = rightWidths.reduce(0, +) + itemSpacing * CGFloat(rightIDs.count - 1)
        var rx = barWidth - trailingInset - rightTotal
        for (index, id) in rightIDs.enumerated() {
            centers[id] = rx + rightWidths[index] / 2
            rx += rightWidths[index] + itemSpacing
        }

        // Saved positions from Arrange mode.
        for id in BarItemID.allCases {
            guard isAvailable(id, widths: widths), let fraction = state.barItemPositions[id.rawValue] else { continue }
            let half = itemWidth(id, widths) / 2
            let minX = half + 3
            let maxX = max(minX, barWidth - half - 3)
            centers[id] = min(max(CGFloat(fraction) * barWidth, minX), maxX)
        }
        return centers
    }

    /// Wraps one bar element: measures it, reports its popup anchor, and while
    /// Arrange mode is on gives it a draggable highlight inside the bar.
    @ViewBuilder
    private func arrangedItem(_ id: BarItemID, barWidth: CGFloat) -> some View {
        if state.isArrangingBar {
            let isDragging = draggingItem == id
            let isHovered = hoveredItem == id
            barItem(id)
                .padding(.horizontal, 5)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 9)
                        .fill(Color.white.opacity(isDragging ? 0.28 : (isHovered ? 0.17 : 0.09)))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(Color.white.opacity(isDragging ? 0.55 : 0.22), lineWidth: 0.6)
                )
                .scaleEffect(isDragging ? 1.06 : 1)
                .shadow(color: .black.opacity(isDragging ? 0.35 : 0), radius: isDragging ? 8 : 0, y: isDragging ? 4 : 0)
                .animation(.easeOut(duration: 0.12), value: isDragging)
                .onHover { inside in
                    if inside { hoveredItem = id } else if hoveredItem == id { hoveredItem = nil }
                }
                .highPriorityGesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .named("end4mac.bar"))
                        .onChanged { value in
                            draggingItem = id
                            state.setBarItemCenter(
                                id.rawValue,
                                x: value.location.x,
                                barWidth: barWidth,
                                itemWidth: itemWidth(id, measuredWidths) + 10
                            )
                        }
                        .onEnded { _ in
                            draggingItem = nil
                            state.persistBarItemPositions()
                        }
                )
                .help("Drag sideways to move this item inside the bar")
                .background(widthReader(id))
                .zIndex(isDragging ? 10 : 1)
        } else {
            barItem(id)
                .background(widthReader(id))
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
            focusDots
        case .date:
            dateItem
        case .input:
            Text(inputLanguage)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.85))
                .help("Input source")
        case .settings:
            settingsItem
        case .leaderRight:
            DottedLeader()
                .frame(width: 120, height: 10)
                .opacity(0.8)
        case .media:
            mediaItem
        }
    }

    private var batteryItem: some View {
        Button {
            openPopup(.battery)
        } label: {
            HStack(spacing: 5) {
                Text("\(monitor.batteryPercent)")
                    .font(.system(size: 13, weight: .bold))
                    .monospacedDigit()
                Image(systemName: batterySymbol)
                    .font(.system(size: 13, weight: .semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.20))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
            )
            .contentShape(Capsule())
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
                .foregroundStyle(quick.bluetoothPower ? barInk : Color.white.opacity(0.42))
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

    private var settingsItem: some View {
        Button {
            if state.isArrangingBar {
                state.isArrangingBar = false
            } else {
                BarPopupController.shared.dismiss(animated: false)
                state.showSettingsWindow = true
            }
        } label: {
            Image(systemName: state.isArrangingBar ? "checkmark.circle.fill" : "gearshape.fill")
                .font(.system(size: state.isArrangingBar ? 15 : 12, weight: .medium))
                .foregroundStyle(state.isArrangingBar ? Color.white : Color.white.opacity(0.55))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(state.isArrangingBar ? "Done arranging the bar" : "End4Mac Settings (right-click to arrange the bar)")
        .contextMenu {
            Button(state.isArrangingBar ? "Finish Arranging Bar" : "Arrange Bar Items…") {
                withAnimation(.easeInOut(duration: 0.15)) {
                    state.isArrangingBar.toggle()
                }
            }
            Button(state.lockWidgetPositions ? "Unlock Desktop Widgets" : "Lock Desktop Widgets") {
                state.lockWidgetPositions.toggle()
            }
            Divider()
            Button("Reset Bar Layout") {
                state.resetBarItemPositions()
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
    }

    private var mediaItem: some View {
        Button {
            if !state.isArrangingBar { openPopup(.media) }
        } label: {
            HStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(monitor.hasMedia ? 0.24 : 0.16))
                        .frame(width: 22, height: 22)
                    Image(systemName: monitor.hasMedia && monitor.isMediaPlaying ? "pause.fill" : "music.note")
                        .font(.system(size: monitor.hasMedia && monitor.isMediaPlaying ? 8 : 10, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(monitor.hasMedia ? 0.95 : 0.78))
                }
                Text(monitor.hasMedia ? monitor.mediaTitle : "No media")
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

    private func dotOpacity(_ index: Int) -> Double {
        if focus.isFinished { return 0.95 }
        if index < completedBlocks { return 0.95 }
        if focusHasStarted && index == completedBlocks { return 0.74 }
        return 0.30
    }

    private var focusStatusText: String {
        if focus.isFinished { return "Focus session complete — click to start another" }
        if focus.isRunning { return "Focus • \(focus.timeText) left — click to pause, right-click to reset" }
        if focus.isPausedWithProgress { return "Focus paused • \(focus.timeText) left — click to resume, right-click to reset" }
        return "Focus timer • click to start a 25-minute session"
    }

    private var focusDots: some View {
        Button {
            if !state.isArrangingBar { focus.toggle() }
        } label: {
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    ForEach(0..<5, id: \.self) { index in
                        Circle()
                            .fill(Color.white.opacity(dotOpacity(index)))
                            .frame(width: 22, height: 22)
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
        }
        .help(focusStatusText)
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

    private var batterySymbol: String {
        if monitor.isCharging { return "battery.100.bolt" }
        switch monitor.batteryPercent {
        case 88...: return "battery.100"
        case 63..<88: return "battery.75"
        case 38..<63: return "battery.50"
        case 13..<38: return "battery.25"
        default: return "battery.0"
        }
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
    var body: some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height / 2))
            path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            context.stroke(
                path,
                with: .color(Color.white.opacity(0.38)),
                style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [0.4, 4.6])
            )
        }
        .allowsHitTesting(false)
    }
}

/// Simple Bluetooth rune (SF Symbols has no `bluetooth` glyph).
private struct BluetoothGlyph: Shape {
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
