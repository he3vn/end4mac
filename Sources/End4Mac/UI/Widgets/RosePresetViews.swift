import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Preset 4 "Rose" widgets (frame_017.jpg, measured 1:1 at 1920x1080)

/// Palette sampled from frame_017.jpg: warm maroon cards, a soft coral chip /
/// seal colour and pinkish off-white ink.
enum RosePalette {
    static let card = Color(red: 120.0 / 255, green: 66.0 / 255, blue: 56.0 / 255)      // #784238
    static let ramCard = Color(red: 99.0 / 255, green: 72.0 / 255, blue: 68.0 / 255)     // #634844
    static let batteryCard = Color(red: 93.0 / 255, green: 74.0 / 255, blue: 33.0 / 255) // #5D4A21
    static let light = Color(red: 242.0 / 255, green: 180.0 / 255, blue: 166.0 / 255)    // #F2B4A6
    static let ink = Color(red: 250.0 / 255, green: 217.0 / 255, blue: 206.0 / 255)      // #FAD9CE
    static let secondary = Color(red: 0.84, green: 0.67, blue: 0.62)
    static let darkInk = Color(red: 0.239, green: 0.125, blue: 0.106)                    // #3D201B
}

private extension View {
    /// Rose glass card: a near-solid warm maroon panel with a large
    /// continuous corner radius (no visible stroke on frame_017).
    func roseCard(_ fill: Color = RosePalette.card, cornerRadius: CGFloat = 22) -> some View {
        self
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

// MARK: - User card (frosted outer glass + maroon inner panel)

struct RoseUserCardWidget: View {
    let theme: MaterialTheme
    var state: ShellState
    var monitor: SystemMonitor
    @State private var hostFrame: CGRect = .zero

    private let design = CGSize(width: 275, height: 252)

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
        let ink = RosePalette.ink
        ZStack(alignment: .topLeading) {
            // Outer frosted glass area reflecting the desktop wallpaper.
            ZStack {
                if state.transparencyEnabled {
                    VisualEffectBlur(material: .hudWindow, blendingMode: .behindWindow)
                    if let path = state.effectiveWallpaperPath, !hostFrame.isEmpty,
                       let img = GlassWallpaperCache.shared.roseBackdrop(path: path, windowFrame: hostFrame, revision: state.wallpaperRevision, designSize: design) {
                        Image(nsImage: img)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: design.width, height: design.height)
                        LinearGradient(
                            stops: [
                                .init(color: Color(red: 0.59, green: 0.31, blue: 0.25).opacity(0.24), location: 0.0),
                                .init(color: .clear, location: 0.62)
                            ],
                            startPoint: .top, endPoint: .bottom
                        )
                        RadialGradient(
                            colors: [Color(red: 0.59, green: 0.31, blue: 0.25).opacity(0.30), .clear],
                            center: UnitPoint(x: 0.68, y: 0.18), startRadius: 0, endRadius: 130
                        )
                    }
                } else {
                    RosePalette.card
                }
            }
            .frame(width: design.width, height: design.height)

            // Inset maroon panel.
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(RosePalette.card)
                .frame(width: 238, height: 147)
                .offset(x: 17, y: 80)

            // Avatar near the name (avatar/33.jpg)
            ZStack {
                Circle().fill(Color.white.opacity(0.10))
                if let image = state.userCardAvatarImage {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: 70, height: 70)
                        .clipShape(Circle())
                } else {
                    Image(systemName: "person.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(ink.opacity(0.8))
                }
            }
            .frame(width: 70, height: 70)
            .offset(x: 35, y: 49)

            GlassLabel(displayName, size: 16.2, weight: .medium, scale: 0.90, color: ink.opacity(0.86))
                .offset(x: 122, y: 91)

            GlassLabel(statusLine, size: 12.4, weight: .regular, scale: 0.92, color: RosePalette.secondary.opacity(0.66))
                .offset(x: 122, y: 110.5)

            HStack(spacing: 6) {
                Image(systemName: "cloud")
                    .font(.system(size: 15.5, weight: .medium))
                    .frame(width: 21)
                GlassLabel("• \(quip)", size: 15.6, weight: .regular, scale: 0.885, color: ink.opacity(0.84))
                Spacer(minLength: 0)
            }
            .foregroundStyle(ink.opacity(0.82))
            .frame(width: 218, alignment: .leading)
            .offset(x: 30, y: 140.0)

            HStack(spacing: 0) {
                Button(action: lockScreen) {
                    HStack(spacing: 6) {
                        Image(systemName: "lock")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("Lock")
                            .font(GlassFont.rubik(16.8, .medium))
                            .scaleEffect(x: 0.95, y: 1, anchor: .center)
                    }
                    .foregroundStyle(RosePalette.darkInk)
                    .frame(width: 111, height: 41)
                    .background(Color(red: 0.910, green: 0.780, blue: 0.749))
                    .clipShape(Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Lock Screen")

                Spacer().frame(width: 6)

                Button {
                    state.showSettingsWindow = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 15.5, weight: .medium))
                        .foregroundStyle(ink.opacity(0.88))
                        .frame(width: 39, height: 39)
                        .overlay(Circle().strokeBorder(ink.opacity(0.62), lineWidth: 1.3))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("End4Mac Settings")

                Spacer().frame(width: 12)

                Button {
                    PowerMenuPresenter.present()
                } label: {
                    Image(systemName: "power")
                        .font(.system(size: 15.5, weight: .medium))
                        .foregroundStyle(ink.opacity(0.88))
                        .frame(width: 39, height: 39)
                        .overlay(Circle().strokeBorder(ink.opacity(0.62), lineWidth: 1.3))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Power options")
            }
            .offset(x: 34, y: 172.5)
        }
        .frame(width: design.width, height: design.height, alignment: .topLeading)
        .background(
            HostWindowFrameReader { frame in
                if hostFrame != frame { hostFrame = frame }
            }
            .allowsHitTesting(false)
        )
        .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 25, style: .continuous)
                .strokeBorder(Color.white.opacity(0.045), lineWidth: 1.0)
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

// MARK: - Media

struct RoseMediaWidget: View {
    let theme: MaterialTheme
    var monitor: SystemMonitor

    private var title: String {
        monitor.hasMedia ? monitor.mediaTitle : "Play"
    }
    private var subtitle: String {
        monitor.hasMedia ? monitor.mediaArtist : "Something"
    }

    var body: some View {
        let ink = RosePalette.ink
        let light = RosePalette.light
        ZStack(alignment: .topLeading) {
            Image(systemName: "music.note")
                .font(.system(size: 31, weight: .regular))
                .foregroundStyle(ink.opacity(0.88))
                .frame(width: 46, height: 46)
                .offset(x: 36.5, y: 36.5)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(GlassFont.rubik(15.2, .medium))
                    .foregroundStyle(ink.opacity(0.82))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(subtitle)
                    .font(GlassFont.rubik(15.2, .regular))
                    .foregroundStyle(ink.opacity(0.48))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(width: 120, alignment: .leading)
            .offset(x: 135.5, y: 12.5)

            HStack(spacing: 2) {
                Button {
                    monitor.mediaShuffle()
                } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 13.5, weight: .regular))
                        .foregroundStyle(ink.opacity(0.72))
                        .frame(width: 34, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Shuffle")

                Button {
                    monitor.mediaPlayPause()
                } label: {
                    ZStack {
                        RosetteShape(lobes: 8, amplitude: 0.085)
                            .fill(light)
                            .frame(width: 45, height: 45)
                        Image(systemName: monitor.isMediaPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(RosePalette.darkInk)
                            .offset(x: monitor.isMediaPlaying ? 0 : 1.2)
                    }
                    .frame(width: 45, height: 44)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(monitor.isMediaPlaying ? "Pause" : "Play")

                Button {
                    monitor.mediaNext()
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(ink.opacity(0.76))
                        .frame(width: 34, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Next")
            }
            .frame(width: 122, height: 44)
            .background(
                Capsule()
                    .fill(Color.white.opacity(0.035))
                    .frame(width: 126, height: 43)
            )
            .offset(x: 279.5, y: 62.5)
        }
        .frame(width: 420, height: 120, alignment: .topLeading)
        .roseCard(cornerRadius: 23)
    }
}

// MARK: - Resource tiles

struct RoseResourceTileWidget: View {
    let title: String
    let value: String
    let icon: String

    private var fill: Color {
        switch title {
        case "RAM": return RosePalette.ramCard
        case "Battery": return RosePalette.batteryCard
        default: return RosePalette.card
        }
    }

    private var sealFill: Color {
        switch title {
        case "RAM": return Color(red: 221.0 / 255, green: 185.0 / 255, blue: 180.0 / 255)
        case "Battery": return Color(red: 216.0 / 255, green: 186.0 / 255, blue: 145.0 / 255)
        default: return RosePalette.light
        }
    }

    var body: some View {
        let ink = RosePalette.ink
        ZStack(alignment: .topLeading) {
            ZStack {
                RosetteShape(lobes: 8, amplitude: 0.085)
                    .fill(sealFill)
                    .frame(width: 35, height: 35)
                if title == "Battery" {
                    ZStack {
                        RoundedRectangle(cornerRadius: 2.6, style: .continuous)
                            .fill(RosePalette.darkInk)
                            .frame(width: 9, height: 14)
                        RoundedRectangle(cornerRadius: 1.0, style: .continuous)
                            .fill(sealFill.opacity(0.92))
                            .frame(width: 4.2, height: 1.9)
                            .offset(y: -3.2)
                        RoundedRectangle(cornerRadius: 1.0, style: .continuous)
                            .fill(RosePalette.darkInk)
                            .frame(width: 4.6, height: 2.0)
                            .offset(y: -8.6)
                    }
                } else {
                    Image(systemName: icon)
                        .font(.system(size: icon == "memorychip" ? 13.2 : 12.4, weight: .bold))
                        .foregroundStyle(RosePalette.darkInk)
                }
            }
            .frame(width: 35, height: 35)
            .offset(x: 75.5, y: 13)

            GlassLabel(value, size: 21.4, weight: .medium, scale: 0.98, color: ink.opacity(0.92))
                .offset(x: 14, y: 62)

            GlassLabel(title, size: 13.3, weight: .regular, scale: 0.98, color: RosePalette.secondary.opacity(0.58))
                .offset(x: 14, y: 87.5)
        }
        .frame(width: 131, height: 120, alignment: .topLeading)
        .roseCard(fill, cornerRadius: 23)
    }
}

// MARK: - Calendar

struct RoseCalendarWidget: View {
    let now: Date

    private static var mondayFirst: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        return cal
    }

    private var weekDays: [Date] {
        let cal = Self.mondayFirst
        let today = cal.startOfDay(for: now)
        let weekday = cal.component(.weekday, from: today) // 1 = Sun ... 7 = Sat
        let offset = (weekday + 5) % 7 // Monday = 0
        guard let monday = cal.date(byAdding: .day, value: -offset, to: today) else { return [] }
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: monday) }
    }

    var body: some View {
        let cal = Self.mondayFirst
        let days = weekDays
        let today = cal.startOfDay(for: now)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(RosePalette.card)
                .frame(width: 275, height: 118)

            Text(Self.monthFormatter.string(from: now))
                .font(GlassFont.rubik(16.0, .medium))
                .foregroundStyle(RosePalette.darkInk)
                .fixedSize()
                .padding(.horizontal, 5)
                .frame(height: 28)
                .background(Capsule().fill(RosePalette.light))
                .offset(x: 18, y: 14)

            HStack(spacing: 0) {
                ForEach(Array(Self.weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(GlassFont.rubik(11.8, .medium))
                        .foregroundStyle(RosePalette.light.opacity(0.56))
                        .frame(width: 35.5, height: 20)
                }
            }
            .offset(x: 13.75, y: 54)

            HStack(spacing: 0) {
                ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                    let isToday = cal.isDate(day, inSameDayAs: today)
                    ZStack {
                        if isToday {
                            Circle().fill(RosePalette.light).frame(width: 28, height: 28)
                        }
                        Text(Self.dayFormatter.string(from: day))
                            .font(GlassFont.rubik(13.8, isToday ? .semibold : .medium))
                            .foregroundStyle(isToday ? RosePalette.darkInk : RosePalette.light.opacity(0.80))
                    }
                    .frame(width: 35.5, height: 28)
                }
            }
            .offset(x: 13.75, y: 77.5)
        }
        .frame(width: 275, height: 118, alignment: .topLeading)
        .help(Self.longFormatter.string(from: now))
    }

    private static let weekdaySymbols = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]

    private static let monthFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "MMMM yyyy"
        return df
    }()
    private static let dayFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "d"
        return df
    }()
    private static let longFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "EEEE, MMMM d, yyyy"
        return df
    }()
}

// MARK: - World clock

struct RoseWorldClockWidget: View {
    let now: Date
    let city: String

    private static let cities: [(name: String, zone: String)] = [
        ("Kolkata", "Asia/Kolkata"),
        ("Tokyo", "Asia/Tokyo"),
        ("Melbourne", "Australia/Melbourne"),
        ("Seoul", "Asia/Seoul")
    ]

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(RosePalette.card)
                .frame(width: 275, height: 251)

            // Location header
            HStack(spacing: 6) {
                RosePinGlyph(color: RosePalette.ink.opacity(0.82))
                    .frame(width: 14, height: 18)
                GlassLabel(city, size: 15.8, weight: .medium, scale: 0.96, color: RosePalette.ink.opacity(0.88))
                Spacer(minLength: 0)
            }
            .frame(width: 228, alignment: .leading)
            .offset(x: 17, y: 19)

            Button {
                ShellState.shared.showSettingsWindow = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 14.0, weight: .regular))
                    .foregroundStyle(RosePalette.light.opacity(0.56))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .offset(x: 233, y: 16)
            .help("World clock settings")

            // Big local time, right aligned
            Text(Self.timeFormatter.string(from: now))
                .font(GlassFont.rubik(45, .bold))
                .foregroundStyle(RosePalette.light.opacity(0.94))
                .fixedSize()
                .scaleEffect(x: 0.935, y: 1, anchor: .trailing)
                .frame(width: 238, alignment: .trailing)
                .offset(x: 24, y: 50)

            Text(Self.dateFormatter.string(from: now))
                .font(GlassFont.rubik(13.6, .regular))
                .foregroundStyle(RosePalette.light.opacity(0.62))
                .lineLimit(1)
                .fixedSize()
                .frame(width: 238, alignment: .trailing)
                .offset(x: 24, y: 100)

            // 2 x 2 city grid
            ForEach(Array(Self.cities.enumerated()), id: \.offset) { index, item in
                let col = index % 2
                let row = index / 2
                cityCell(name: item.name, zone: item.zone)
                    .frame(width: 112, height: 46, alignment: .topLeading)
                    .offset(x: col == 0 ? 22 : 148, y: row == 0 ? 139 : 198)
            }
        }
        .frame(width: 275, height: 251, alignment: .topLeading)
    }

    private func cityCell(name: String, zone: String) -> some View {
        let tz = TimeZone(identifier: zone) ?? .current
        let time = Self.cityTimeFormatter(timeZone: tz).string(from: now)
        return VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                GlassLabel(name, size: 11.2, weight: .medium, scale: 0.94, color: RosePalette.ink.opacity(0.86))
                Spacer(minLength: 2)
                Text(Self.utcLabel(tz, date: now))
                    .font(GlassFont.rubik(8.8, .regular))
                    .foregroundStyle(RosePalette.light.opacity(0.48))
                    .lineLimit(1)
                    .fixedSize()
            }
            HStack(spacing: 0) {
                GlassLabel(time, size: 18.0, weight: .medium, scale: 0.95, color: RosePalette.light.opacity(0.92))
                Spacer(minLength: 0)
                Image(systemName: "moon")
                    .font(.system(size: 12.0, weight: .semibold))
                    .foregroundStyle(RosePalette.light.opacity(0.68))
                    .rotationEffect(.degrees(-28))
            }
        }
    }

    private static func utcLabel(_ tz: TimeZone, date: Date) -> String {
        let seconds = tz.secondsFromGMT(for: date)
        let sign = seconds < 0 ? "-" : "+"
        let total = abs(seconds) / 60
        let h = total / 60
        let m = total % 60
        return m == 0 ? "UTC\(sign)\(h)" : "UTC\(sign)\(h):\(String(format: "%02d", m))"
    }

    private static let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        return df
    }()
    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "EEEE, MMMM d yyyy"
        return df
    }()
    private static func cityTimeFormatter(timeZone: TimeZone) -> DateFormatter {
        let df = DateFormatter()
        df.timeZone = timeZone
        df.dateFormat = "HH:mm"
        return df
    }
}

// MARK: - Big stacked clock

struct RoseBigClockWidget: View {
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(Self.hourFormatter.string(from: now))
                .font(GlassFont.rubik(100, .heavy))
                .foregroundStyle(RosePalette.light)
                .fixedSize()
                .scaleEffect(x: 0.89, y: 1, anchor: .leading)
                .frame(width: 150, height: 74, alignment: .leading)
            Text(Self.minuteFormatter.string(from: now))
                .font(GlassFont.rubik(100, .heavy))
                .foregroundStyle(RosePalette.light)
                .fixedSize()
                .scaleEffect(x: 0.89, y: 1, anchor: .leading)
                .frame(width: 150, height: 74, alignment: .leading)
                .padding(.top, 12)
            Text(Self.dateFormatter.string(from: now))
                .font(GlassFont.rubik(19.4, .regular))
                .foregroundStyle(Color(red: 0.90, green: 0.84, blue: 0.82).opacity(0.84))
                .lineLimit(1)
                .fixedSize()
                .frame(width: 125, alignment: .center)
                .padding(.top, 9)
        }
        .frame(width: 150, height: 205, alignment: .topLeading)
        .offset(x: 3, y: 0)
    }

    private static let hourFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "HH"
        return df
    }()
    private static let minuteFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "mm"
        return df
    }()
    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "EEE, dd/MM"
        return df
    }()
}

// MARK: - Image converter

struct RoseImageConverterWidget: View {
    let theme: MaterialTheme
    var state: ShellState
    @State private var isTargeted = false
    @State private var isConverting = false

    private var format: ImageOutputFormat {
        ImageOutputFormat(rawValue: state.converterFormat) ?? .png
    }

    var body: some View {
        let ink = RosePalette.ink
        let light = RosePalette.light
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(RosePalette.card)
                .frame(width: 275, height: 251)

            GlassLabel("PNG · JPG · WEBP · AVIF · BMP · PDF · TIFF", size: 11.6, weight: .regular, scale: 0.90, color: light.opacity(0.50))
                .frame(width: 245, alignment: .center)
                .offset(x: 15, y: 19)

            ZStack {
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .strokeBorder(isTargeted ? light : light.opacity(0.56), lineWidth: 1.35)
                VStack(spacing: 0) {
                    RosePhotoGlyph(color: light.opacity(0.76))
                        .frame(width: 23, height: 23)
                        .offset(y: -4.5)
                    Text(isConverting ? "Converting…" : "Drop image(s) here")
                        .font(GlassFont.rubik(14.2, .regular))
                        .foregroundStyle(light.opacity(0.58))
                        .offset(y: 7)
                    Text(isConverting ? "" : "to convert to .\(format.rawValue)")
                        .font(GlassFont.rubik(14.2, .regular))
                        .foregroundStyle(light.opacity(0.58))
                        .offset(y: 9)
                }
            }
            .frame(width: 246, height: 145)
            .offset(x: 15, y: 42)
            .contentShape(Rectangle())
            .onTapGesture { pickFiles() }
            .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
                handleDrop(providers)
                return true
            }

            // Footer: label, refresh glyph + format, chevron
            GlassLabel("Convert to:", size: 14.0, weight: .regular, scale: 0.95, color: light.opacity(0.60))
                .offset(x: 18, y: 211.5)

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
                HStack(spacing: 0) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 16.5, weight: .regular))
                        .frame(width: 18, height: 18)
                    Text(format.rawValue)
                        .font(GlassFont.rubik(14.4, .semibold))
                        .padding(.leading, 7)
                }
                .foregroundStyle(ink.opacity(0.90))
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .offset(x: 122, y: 210)
            .help("Choose output format")

            Image(systemName: "chevron.down")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(light.opacity(0.70))
                .frame(width: 12, height: 18)
                .offset(x: 230, y: 211)
        }
        .frame(width: 275, height: 251, alignment: .topLeading)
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
                    Task { @MainActor in convertAll([url]) }
                }
            } else {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in convertAll([url]) }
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

private struct RosePhotoGlyph: View {
    var color: Color

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let frame = CGRect(x: 1, y: 1, width: w - 2, height: h - 2)
            ctx.stroke(
                Path(roundedRect: frame, cornerRadius: 3.5),
                with: .color(color),
                style: StrokeStyle(lineWidth: 1.7, lineJoin: .round)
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

// MARK: - Weather card

struct RoseWeatherWidget: View {
    let theme: MaterialTheme
    var monitor: SystemMonitor

    var body: some View {
        let ink = RosePalette.ink
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 23, style: .continuous)
                .fill(RosePalette.card)
                .frame(width: 275, height: 119)

            Text(monitor.temperatureText)
                .font(GlassFont.rubik(21.4, .semibold))
                .foregroundStyle(ink.opacity(0.92))
                .fixedSize()
                .offset(x: 15, y: 11)

            GlassLabel(monitor.cityDisplay, size: 13.6, weight: .regular, scale: 0.96, color: light.opacity(0.52))
                .offset(x: 15, y: 37.5)

            GlassLabel(monitor.hasWeather ? monitor.weatherCondition : "Fetching weather…", size: 13.6, weight: .regular, scale: 0.96, color: light.opacity(0.43))
                .offset(x: 15, y: 54.5)

            ZStack {
                RosetteShape(lobes: 8, amplitude: 0.085)
                    .fill(RosePalette.light)
                    .frame(width: 41, height: 41)
                Image(systemName: monitor.weatherSymbolName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(RosePalette.darkInk)
            }
            .frame(width: 41, height: 41)
            .offset(x: 217.5, y: 12.5)

            HStack(spacing: 8) {
                stat("humidity.fill", monitor.hasWeather ? "\(monitor.humidity)%" : "--")
                stat("cloud.fill", monitor.hasWeather ? "\(monitor.cloudCover)%" : "--")
                stat("wind", monitor.hasWeather ? String(format: "%.2f m/s", monitor.windSpeed) : "--")
            }
            .offset(x: 15, y: 79)
        }
        .frame(width: 275, height: 119, alignment: .topLeading)
    }

    private var light: Color { RosePalette.light }

    private func stat(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 7.2, weight: .semibold))
            Text(text)
                .font(GlassFont.rubik(9.3, .regular))
        }
        .foregroundStyle(RosePalette.light.opacity(0.40))
        .lineLimit(1)
        .fixedSize()
    }
}

// MARK: - Avatar tile

struct RoseAvatarWidget: View {
    var state: ShellState

    private var image: NSImage? {
        if let path = state.weatherThumbnailPath, let img = ShellState.cachedImage(at: path) { return img }
        return state.userCardAvatarImage
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 25, style: .continuous)
                .fill(RosePalette.card)
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: 111, height: 120)
                    .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
            } else {
                Image(systemName: "person.crop.square.fill")
                    .font(.system(size: 42))
                    .foregroundStyle(RosePalette.ink.opacity(0.8))
            }
        }
        .frame(width: 111, height: 120)
        .clipShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 25, style: .continuous))
        .onTapGesture {
            state.showSettingsWindow = true
        }
        .help("Avatar — click to open Profile settings")
    }
}


/// Outlined map pin used by the rose world-clock header (matches the hollow
/// teardrop pin on frame_017 rather than SF's lollipop `mappin`).
struct RosePinGlyph: View {
    var color: Color

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let radius = w * 0.40
            let cx = w / 2
            let cy = radius + 1.2
            var path = Path()
            let startAngle = 150.0 * .pi / 180
            path.addArc(center: CGPoint(x: cx, y: cy), radius: radius,
                        startAngle: .radians(startAngle), endAngle: .radians(390 * .pi / 180), clockwise: false)
            path.addQuadCurve(to: CGPoint(x: cx, y: h - 1.2),
                              control: CGPoint(x: cx + radius * 0.62, y: cy + radius * 1.14))
            path.addQuadCurve(to: CGPoint(x: cx + radius * cos(startAngle), y: cy + radius * sin(startAngle)),
                              control: CGPoint(x: cx - radius * 0.62, y: cy + radius * 1.14))
            path.closeSubpath()
            ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            let dot = CGRect(x: cx - 2.1, y: cy - 2.1, width: 4.2, height: 4.2)
            ctx.fill(Path(ellipseIn: dot), with: .color(color))
        }
    }
}


/// Outlined picture glyph for the rose top bar's fourth tool.
struct RosePhotoToolGlyph: View {
    var color: Color

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let frame = CGRect(x: 1.2, y: 1.8, width: w - 2.4, height: h - 3.2)
            ctx.stroke(Path(roundedRect: frame, cornerRadius: 2.6), with: .color(color),
                       style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            var mountain = Path()
            mountain.move(to: CGPoint(x: w * 0.20, y: h * 0.74))
            mountain.addLine(to: CGPoint(x: w * 0.42, y: h * 0.44))
            mountain.addLine(to: CGPoint(x: w * 0.56, y: h * 0.60))
            mountain.addLine(to: CGPoint(x: w * 0.66, y: h * 0.50))
            mountain.addLine(to: CGPoint(x: w * 0.80, y: h * 0.74))
            mountain.closeSubpath()
            ctx.fill(mountain, with: .color(color))
            let sun = CGRect(x: w * 0.66 - 1.6, y: h * 0.33 - 1.6, width: 3.2, height: 3.2)
            ctx.fill(Path(ellipseIn: sun), with: .color(color))
        }
    }
}
