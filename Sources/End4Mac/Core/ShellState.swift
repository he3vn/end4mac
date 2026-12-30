import Foundation
import SwiftUI

enum MaterialScheme: String, CaseIterable, Codable, Identifiable {
    case auto = "Auto"
    case content = "Content"
    case expressive = "Expressive"
    case fidelity = "Fidelity"
    case fruitSalad = "Fruit Salad"
    case monochrome = "Monochrome"
    case neutral = "Neutral"
    case rainbow = "Rainbow"
    case tonalSpot = "Tonal Spot"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .auto: return "sparkles"
        case .content: return "photo"
        case .expressive: return "paintpalette"
        case .fidelity: return "equal"
        case .fruitSalad: return "circle.grid.2x2"
        case .monochrome: return "circle.lefthalf.filled"
        case .neutral: return "circle.dotted"
        case .rainbow: return "rainbow"
        case .tonalSpot: return "smallcircle.filled.circle"
        }
    }

    /// One-line description shown in the scheme's tooltip.
    var summary: String {
        switch self {
        case .auto: return "Adapts to your wallpaper: seed hue on calm neutral surfaces"
        case .content: return "Keeps the wallpaper's color and tints surfaces strongly"
        case .expressive: return "Shifts accents to bold, playful colors"
        case .fidelity: return "Sticks closely to the wallpaper's own color"
        case .fruitSalad: return "Mixes several vivid accents from the seed"
        case .monochrome: return "Pure black, white and gray"
        case .neutral: return "Muted, almost gray accents"
        case .rainbow: return "Bright complementary accents across the spectrum"
        case .tonalSpot: return "Balanced Material default: seed hue on calm surfaces"
        }
    }
}

enum BarPosition: String, CaseIterable, Codable, Identifiable {
    case top = "Top"
    case left = "Left"
    case bottom = "Bottom"
    case right = "Right"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .top: return "arrow.up"
        case .left: return "arrow.left"
        case .bottom: return "arrow.down"
        case .right: return "arrow.right"
        }
    }
}

enum BarStyle: String, CaseIterable, Codable, Identifiable {
    case hug = "Hug"
    case float = "Float"
    case islands = "Islands"
    case m3 = "M3"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .hug: return "arrow.down.right.and.arrow.up.left"
        case .float: return "drop"
        case .islands: return "rectangle.split.3x1"
        case .m3: return "circle.grid.3x3"
        }
    }
}

enum GroupStyle: String, CaseIterable, Codable, Identifiable {
    case no = "No"
    case pills = "Pills"
    case separated = "Separated"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .no: return "xmark"
        case .pills: return "link"
        case .separated: return "pause"
        }
    }
}

enum RoundCornerMode: String, CaseIterable, Codable, Identifiable {
    case no = "No"
    case yes = "Yes"
    case whenNotFullscreen = "When not fullscreen"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .no: return "xmark"
        case .yes: return "checkmark"
        case .whenNotFullscreen: return "viewfinder"
        }
    }
}

enum WidgetKind: String, CaseIterable, Codable, Identifiable {
    case visualizer = "Visualizer"
    case customImage = "Custom Image"
    case weather = "Weather"
    case clock = "Clock"
    case media = "Media"
    case imageConverter = "Image Converter"
    case cpu = "CPU"
    case ram = "RAM"
    case battery = "Battery"
    case calendar = "Calendar"
    case worldClock = "World Clock"
    case userCard = "User Card"
    case avatar = "Avatar"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .visualizer: return "waveform"
        case .customImage: return "photo"
        case .weather: return "sun.max"
        case .clock: return "clock"
        case .media: return "music.note"
        case .imageConverter: return "photo.badge.arrow.down"
        case .cpu: return "cpu"
        case .ram: return "memorychip"
        case .battery: return "battery.75"
        case .calendar: return "calendar"
        case .worldClock: return "globe"
        case .userCard: return "person.crop.circle"
        case .avatar: return "person.crop.square"
        }
    }
}

struct ShellPreset: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var subtitle: String
    var seedHex: String
    var isDark: Bool
    var scheme: MaterialScheme
    var barStyle: BarStyle
    var wallpaperPath: String?
    // Extended full-layout snapshot fields (optional for backwards compatibility).
    var groupStyle: GroupStyle?
    var barPosition: BarPosition?
    var enabledWidgets: [WidgetKind]?
    var widgetBackgroundHex: String?
    var widgetTextHex: String?
    var widgetAccentHex: String?
    var userCardCircleImagePath: String?
    var userCardAvatarImagePath: String?
    var weatherThumbnailPath: String?
    var clockCompactStyle: Bool?
    var userCardCompactStyle: Bool?
    var widgetPositions: [String: [Double]]?
    var isLocked: Bool?
    /// Preset 3 / frame_010 "glass" layout: compact glass widgets and the
    /// raised bottom bar. Optional so older saved presets keep decoding.
    var glassStyle: Bool?
    /// Preset 4 / frame_017 "rose" layout: rose glass widgets + top capsule bar.
    var roseStyle: Bool?
}

struct ToastNotification: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let subtitle: String
    let timestamp: String
    let icon: String
}

/// An app the person pinned to the Sound popup's Apps mixer so it always
/// shows there, like a Dock for volume: click its icon to open it.
struct MixerPinnedApp: Codable, Identifiable, Equatable, Hashable {
    var bundleID: String
    var name: String
    var path: String?

    var id: String { bundleID }
}

struct WorldClockCity: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var name: String
    var timeZoneID: String
}

extension Notification.Name {
    static let resetWidgetPositions = Notification.Name("end4mac.resetWidgetPositions")
    static let animateWidgetPositions = Notification.Name("end4mac.animateWidgetPositions")
}

enum SettingsTab: String, CaseIterable, Identifiable {
    case quick = "Quick"
    case general = "General"
    case bar = "Bar"
    case desktop = "Desktop"
    case interface = "Interface"
    case services = "Services"
    case hyprland = "Hyprland"
    case about = "About"
    case profile = "Profile"

    static var sidebarTabs: [SettingsTab] {
        allCases.filter { $0 != .profile }
    }

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .quick: return "slider.horizontal.3"
        case .general: return "square.grid.2x2"
        case .bar: return "menubar.rectangle"
        case .desktop: return "macwindow"
        case .interface: return "photo.on.rectangle"
        case .services: return "gearshape.2"
        case .hyprland: return "display"
        case .about: return "info.circle"
        case .profile: return "person.crop.circle"
        }
    }
}

@MainActor
@Observable
final class ShellState {
    static let shared = ShellState()

    // Appearance (persisted, so a picked scheme survives relaunch).
    var isDark: Bool = UserDefaults.standard.object(forKey: "end4mac.isDark") as? Bool ?? true {
        didSet { UserDefaults.standard.set(isDark, forKey: "end4mac.isDark") }
    }
    var scheme: MaterialScheme = MaterialScheme(rawValue: UserDefaults.standard.string(forKey: "end4mac.scheme") ?? "") ?? .auto {
        didSet { UserDefaults.standard.set(scheme.rawValue, forKey: "end4mac.scheme") }
    }
    var transparencyEnabled: Bool = UserDefaults.standard.object(forKey: "end4mac.transparencyEnabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(transparencyEnabled, forKey: "end4mac.transparencyEnabled") }
    }
    /// When on, Light/Dark follows macOS and the seed accent is taken from the
    /// real desktop wallpaper (re-read whenever the wallpaper changes).
    var automaticTheme: Bool = UserDefaults.standard.bool(forKey: "end4mac.automaticTheme") {
        didSet {
            UserDefaults.standard.set(automaticTheme, forKey: "end4mac.automaticTheme")
            if automaticTheme { applyAutomaticTheme(force: true) }
        }
    }
    /// Last wallpaper path the automatic accent was derived from.
    var autoSeedWallpaperPath: String?

    // Bar & Screen (persisted and applied live).
    var barPosition: BarPosition = BarPosition(rawValue: UserDefaults.standard.string(forKey: "end4mac.barPosition") ?? "") ?? .top {
        didSet { UserDefaults.standard.set(barPosition.rawValue, forKey: "end4mac.barPosition") }
    }
    var barStyle: BarStyle = BarStyle(rawValue: UserDefaults.standard.string(forKey: "end4mac.barStyle") ?? "") ?? .hug {
        didSet { UserDefaults.standard.set(barStyle.rawValue, forKey: "end4mac.barStyle") }
    }
    var groupStyle: GroupStyle = GroupStyle(rawValue: UserDefaults.standard.string(forKey: "end4mac.groupStyle") ?? "") ?? .no {
        didSet { UserDefaults.standard.set(groupStyle.rawValue, forKey: "end4mac.groupStyle") }
    }
    var screenRoundCorner: RoundCornerMode = RoundCornerMode(rawValue: UserDefaults.standard.string(forKey: "end4mac.screenRoundCorner") ?? "") ?? .no {
        didSet { UserDefaults.standard.set(screenRoundCorner.rawValue, forKey: "end4mac.screenRoundCorner") }
    }

    /// Free mode: while false every desktop widget can be dragged on its own
    /// anywhere on the desktop; while true their positions are locked.
    var lockWidgetPositions: Bool = UserDefaults.standard.bool(forKey: "end4mac.lockWidgetPositions") {
        didSet { UserDefaults.standard.set(lockWidgetPositions, forKey: "end4mac.lockWidgetPositions") }
    }
    /// Whether the built-in bar is in Arrange mode, where each bar item can be
    /// dragged sideways inside the bar. Not saved: it is a short-lived editing mode.
    var isArrangingBar: Bool = false
    /// Moves the person made to the bar, as a numbering system: item id → slot
    /// number. Every bar item has a fixed, numbered spot; moving an item swaps
    /// it with the item whose spot it lands on. Items without an entry keep
    /// their default numbered spot.
    var barItemSlots: [String: Int] = ShellState.loadBarItemSlots()
    /// Apps pinned to the Sound popup's Apps mixer (always listed there).
    var mixerPinnedApps: [MixerPinnedApp] = ShellState.loadMixerPinnedApps() {
        didSet { persistMixerPinnedApps() }
    }
    var notificationsEnabled: Bool = UserDefaults.standard.object(forKey: "end4mac.notificationsEnabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(notificationsEnabled, forKey: "end4mac.notificationsEnabled") }
    }
    var converterFormat: String = UserDefaults.standard.string(forKey: "end4mac.converterFormat") ?? "PNG" {
        didSet { UserDefaults.standard.set(converterFormat, forKey: "end4mac.converterFormat") }
    }
    var enabledWidgets: Set<WidgetKind> = ShellState.loadEnabledWidgets() {
        didSet { UserDefaults.standard.set(enabledWidgets.map(\.rawValue).sorted(), forKey: "end4mac.enabledWidgets") }
    }

    static func loadEnabledWidgets() -> Set<WidgetKind> {
        let defaults: Set<WidgetKind> = [
            .userCard, .worldClock, .imageConverter, .clock, .media, .weather, .cpu, .ram, .battery
        ]
        guard let saved = UserDefaults.standard.stringArray(forKey: "end4mac.enabledWidgets") else {
            return defaults
        }
        return Set(saved.compactMap { WidgetKind(rawValue: $0) })
    }

    // MARK: - Bar arrangement

    static func loadBarItemSlots() -> [String: Int] {
        // v2: the settings gear was removed from the bar, so old spot numbers
        // would point at the wrong items. Start fresh from the default layout.
        let saved = (UserDefaults.standard.dictionary(forKey: "end4mac.barItemSlots2") as? [String: Int]) ?? [:]
        let valid = Set(BarItemID.allCases.map(\.rawValue))
        let limit = BarItemID.allCases.count
        return saved.filter { valid.contains($0.key) && $0.value >= 0 && $0.value < limit }
    }

    /// Swaps a bar item into `slot`, exchanging places with the item that
    /// currently sits there. `defaultSlots` maps every bar item id to its
    /// default numbered spot, built by the bar from its default layout.
    func moveBarItem(_ id: String, toSlot slot: Int, defaultSlots: [String: Int]) {
        guard let defaultSlot = defaultSlots[id] else { return }
        var slots = defaultSlots
        for (key, value) in barItemSlots where defaultSlots[key] != nil {
            slots[key] = value
        }
        let from = slots[id] ?? defaultSlot
        guard from != slot else { return }
        if let occupant = slots.first(where: { $0.value == slot && $0.key != id })?.key {
            slots[occupant] = from
        }
        slots[id] = slot
        var overrides: [String: Int] = [:]
        for (key, value) in slots where defaultSlots[key] != value {
            overrides[key] = value
        }
        barItemSlots = overrides
    }

    func persistBarItemSlots() {
        if barItemSlots.isEmpty {
            UserDefaults.standard.removeObject(forKey: "end4mac.barItemSlots")
        } else {
            UserDefaults.standard.set(barItemSlots, forKey: "end4mac.barItemSlots2")
        }
    }

    func resetBarItemSlots() {
        barItemSlots = [:]
        UserDefaults.standard.removeObject(forKey: "end4mac.barItemSlots2")
        UserDefaults.standard.removeObject(forKey: "end4mac.barItemSlots")
        UserDefaults.standard.removeObject(forKey: "end4mac.barItemPositions")
    }

    // MARK: - Bar shortcuts (the customizable strip between weather and date)

    /// Shortcuts shown in the bar's middle strip: built-in tools (Pomodoro
    /// focus timer, Media, Lock Screen, Mission Control, Settings) and apps
    /// whose icons open them. Saved in the order shown.
    var barShortcuts: [BarShortcut] = ShellState.loadBarShortcuts() {
        didSet { persistBarShortcuts() }
    }

    static let maximumBarShortcuts = 10

    static func loadBarShortcuts() -> [BarShortcut] {
        guard let data = UserDefaults.standard.data(forKey: "end4mac.barShortcuts"),
              let decoded = try? JSONDecoder().decode([BarShortcut].self, from: data) else {
            return BarShortcut.defaultShortcuts
        }
        return decoded
    }

    func persistBarShortcuts() {
        if let data = try? JSONEncoder().encode(barShortcuts) {
            UserDefaults.standard.set(data, forKey: "end4mac.barShortcuts")
        }
    }

    /// Adds a shortcut to the strip (no duplicates). Returns false when it is
    /// already there or the strip is full.
    @discardableResult
    func addBarShortcut(_ shortcut: BarShortcut) -> Bool {
        guard !barShortcuts.contains(where: { $0.id == shortcut.id }) else { return false }
        guard barShortcuts.count < Self.maximumBarShortcuts else {
            showToast(
                title: "Shortcut strip is full",
                subtitle: "The bar fits up to \(Self.maximumBarShortcuts) shortcuts — remove one first",
                icon: "exclamationmark.triangle"
            )
            return false
        }
        barShortcuts.append(shortcut)
        return true
    }

    func removeBarShortcut(id: String) {
        barShortcuts.removeAll { $0.id == id }
    }

    /// Moves a shortcut one place left (delta -1) or right (delta +1).
    func moveBarShortcut(id: String, by delta: Int) {
        guard let index = barShortcuts.firstIndex(where: { $0.id == id }) else { return }
        let target = index + delta
        guard barShortcuts.indices.contains(target) else { return }
        barShortcuts.swapAt(index, target)
    }

    func resetBarShortcuts() {
        barShortcuts = BarShortcut.defaultShortcuts
    }

    /// Adds an app bundle to the strip as an app shortcut (its real icon shows in the bar).
    @discardableResult
    func addShortcutApp(at url: URL) -> Bool {
        guard let shortcut = ShortcutAppPicker.shortcut(for: url) else { return false }
        return addBarShortcut(shortcut)
    }

    /// Opens the app chooser and adds every chosen app to the strip.
    func chooseShortcutApps() {
        for url in ShortcutAppPicker.chooseApps() {
            addShortcutApp(at: url)
        }
    }

    // MARK: - Sound mixer pinned apps

    static func loadMixerPinnedApps() -> [MixerPinnedApp] {
        guard let data = UserDefaults.standard.data(forKey: "end4mac.mixerPinnedApps"),
              let decoded = try? JSONDecoder().decode([MixerPinnedApp].self, from: data) else { return [] }
        return decoded
    }

    func persistMixerPinnedApps() {
        if let data = try? JSONEncoder().encode(mixerPinnedApps) {
            UserDefaults.standard.set(data, forKey: "end4mac.mixerPinnedApps")
        }
    }

    /// Pins an app to the Sound popup's Apps mixer (no duplicates).
    @discardableResult
    func pinMixerApp(bundleID: String, name: String, path: String?) -> Bool {
        let id = bundleID.isEmpty ? name : bundleID
        guard !mixerPinnedApps.contains(where: { $0.bundleID == id }) else { return false }
        mixerPinnedApps.append(MixerPinnedApp(bundleID: id, name: name, path: path))
        return true
    }

    func unpinMixerApp(bundleID: String) {
        mixerPinnedApps.removeAll { $0.bundleID == bundleID }
    }

    // User-card personalisation (editable in Settings → User Card).
    // Empty values fall back to live values from this Mac (real username,
    // real uptime, and a quip derived from the real weather).
    var descriptionText: String = UserDefaults.standard.string(forKey: "end4mac.descriptionText") ?? ""
    var userCardName: String = UserDefaults.standard.string(forKey: "end4mac.userCardName") ?? ""
    var userCardStatus: String = UserDefaults.standard.string(forKey: "end4mac.userCardStatus") ?? ""
    var userCardCircleImagePath: String? = UserDefaults.standard.string(forKey: "end4mac.userCardCircleImagePath")
    var userCardAvatarImagePath: String? = UserDefaults.standard.string(forKey: "end4mac.userCardAvatarImagePath")
    // Colors are global: they restyle every desktop widget (User Card, clocks, media, weather, resources, converter).
    var userCardBackgroundHex: String = UserDefaults.standard.string(forKey: "end4mac.userCardBackgroundHex") ?? "#404E4E"
    var userCardTextHex: String = {
        // Migrate the old card-only default (#9FAEAE) to the brighter global text default.
        if let saved = UserDefaults.standard.string(forKey: "end4mac.userCardTextHex"),
           saved.uppercased() != "#9FAEAE" {
            return saved
        }
        return "#CEDCDC"
    }()
    var userCardAccentHex: String = UserDefaults.standard.string(forKey: "end4mac.userCardAccentHex") ?? "#C7D5D5"

    /// What the User Card shows under the name: the OS ("Distro" → macOS
    /// version) or the live time since boot ("Uptime").
    var statusMode: String = UserDefaults.standard.string(forKey: "end4mac.statusMode") ?? "Distro" {
        didSet { UserDefaults.standard.set(statusMode, forKey: "end4mac.statusMode") }
    }
    var customWallpaperPath: String?
    /// Bumped whenever the wallpaper changes (via preset, picker, or macOS sync)
    /// so SwiftUI previews re-render immediately.
    var wallpaperRevision: Int = 0
    private var lastWallpaperChangeAt: Date = .distantPast
    var clockCompactStyle: Bool = UserDefaults.standard.bool(forKey: "end4mac.clockCompactStyle") {
        didSet { UserDefaults.standard.set(clockCompactStyle, forKey: "end4mac.clockCompactStyle") }
    }
    var userCardCompactStyle: Bool = UserDefaults.standard.bool(forKey: "end4mac.userCardCompactStyle") {
        didSet { UserDefaults.standard.set(userCardCompactStyle, forKey: "end4mac.userCardCompactStyle") }
    }
    /// Preset 3 (frame_010): midnight glass widget layout + raised bottom bar.
    var glassStyleEnabled: Bool = UserDefaults.standard.bool(forKey: "end4mac.glassStyleEnabled") {
        didSet { UserDefaults.standard.set(glassStyleEnabled, forKey: "end4mac.glassStyleEnabled") }
    }
    /// Preset 4 (frame_017): rose glass widget layout + top capsule bar.
    var roseStyleEnabled: Bool = UserDefaults.standard.bool(forKey: "end4mac.roseStyleEnabled") {
        didSet { UserDefaults.standard.set(roseStyleEnabled, forKey: "end4mac.roseStyleEnabled") }
    }
    var weatherThumbnailPath: String? = UserDefaults.standard.string(forKey: "end4mac.weatherThumbnailPath") {
        didSet {
            if let weatherThumbnailPath {
                UserDefaults.standard.set(weatherThumbnailPath, forKey: "end4mac.weatherThumbnailPath")
            } else {
                UserDefaults.standard.removeObject(forKey: "end4mac.weatherThumbnailPath")
            }
        }
    }
    var avatarFolderPath: String = {
        if let saved = UserDefaults.standard.string(forKey: "end4mac.avatarFolderPath"), !saved.isEmpty {
            return saved
        }
        let repoAvatar = "/Users/papemalicksene/Downloads/hyprland/avatar"
        if FileManager.default.fileExists(atPath: repoAvatar) {
            return repoAvatar
        }
        return (NSHomeDirectory() as NSString).appendingPathComponent("Pictures/avatar")
    }() {
        didSet { UserDefaults.standard.set(avatarFolderPath, forKey: "end4mac.avatarFolderPath") }
    }
    var recentWallpapers: [String] = ShellState.loadRecentWallpapers() {
        didSet { UserDefaults.standard.set(recentWallpapers, forKey: "end4mac.recentWallpapers") }
    }

    static func loadRecentWallpapers() -> [String] {
        var list = UserDefaults.standard.stringArray(forKey: "end4mac.recentWallpapers") ?? []
        let imageFolder = "/Users/papemalicksene/Downloads/hyprland/images"
        if list.isEmpty, let items = try? FileManager.default.contentsOfDirectory(atPath: imageFolder) {
            list = items.sorted().compactMap { file in
                let ext = (file as NSString).pathExtension.lowercased()
                guard ["jpg", "jpeg", "png", "webp"].contains(ext) else { return nil }
                return (imageFolder as NSString).appendingPathComponent(file)
            }
        }
        return list.filter { FileManager.default.fileExists(atPath: $0) }
    }

    func recordRecentWallpaper(_ path: String) {
        guard !path.isEmpty, FileManager.default.fileExists(atPath: path) else { return }
        var updated = recentWallpapers.filter { $0 != path }
        updated.insert(path, at: 0)
        if updated.count > 12 { updated.removeLast(updated.count - 12) }
        recentWallpapers = updated
    }

    // World clock cities (real IANA time zones, editable in Settings).
    var worldClockCities: [WorldClockCity] = ShellState.loadWorldClockCities()

    static func defaultWorldClockCities() -> [WorldClockCity] {
        let local = TimeZone.current
        var cities: [WorldClockCity] = [
            WorldClockCity(name: local.cityName, timeZoneID: local.identifier)
        ]
        let others: [(String, String)] = [
            ("London", "Europe/London"),
            ("Tokyo", "Asia/Tokyo"),
            ("New York", "America/New_York"),
            ("Sydney", "Australia/Sydney"),
            ("Dubai", "Asia/Dubai"),
            ("Los Angeles", "America/Los_Angeles"),
            ("Paris", "Europe/Paris"),
            ("Singapore", "Asia/Singapore")
        ]
        for city in others where city.1 != local.identifier && !cities.contains(where: { $0.timeZoneID == city.1 }) {
            if cities.count >= 4 { break }
            cities.append(WorldClockCity(name: city.0, timeZoneID: city.1))
        }
        return cities
    }

    static func loadWorldClockCities() -> [WorldClockCity] {
        guard let data = UserDefaults.standard.data(forKey: "end4mac.worldClockCities"),
              let decoded = try? JSONDecoder().decode([WorldClockCity].self, from: data),
              !decoded.isEmpty else {
            return defaultWorldClockCities()
        }
        return decoded
    }

    func persistWorldClockCities() {
        if let data = try? JSONEncoder().encode(worldClockCities) {
            UserDefaults.standard.set(data, forKey: "end4mac.worldClockCities")
        }
    }

    func resetWorldClockCities() {
        worldClockCities = Self.defaultWorldClockCities()
        persistWorldClockCities()
    }

    /// Path of the wallpaper currently set on the Mac's main display.
    static var systemWallpaperPath: String? {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return nil }
        return NSWorkspace.shared.desktopImageURL(for: screen)?.path
    }

    /// Wallpaper used for previews and fallback art. During the brief window
    /// after an in-app switch, prefers `customWallpaperPath` so the preview
    /// updates instantly instead of showing the stale pre-commit macOS image;
    /// otherwise reads the real system wallpaper so external changes show up.
    var effectiveWallpaperPath: String? {
        if Date().timeIntervalSince(lastWallpaperChangeAt) < 2.0,
           let custom = customWallpaperPath,
           FileManager.default.fileExists(atPath: custom) {
            return custom
        }
        if let system = Self.systemWallpaperPath, FileManager.default.fileExists(atPath: system) {
            return system
        }
        return customWallpaperPath ?? presets.first?.wallpaperPath
    }

    func syncWallpaperFromSystemIfNeeded() {
        guard Date().timeIntervalSince(lastWallpaperChangeAt) >= 2.0 else { return }
        if let system = Self.systemWallpaperPath,
           FileManager.default.fileExists(atPath: system),
           customWallpaperPath != system {
            customWallpaperPath = system
            wallpaperRevision &+= 1
        }
    }
    var seedColorHex: String = UserDefaults.standard.string(forKey: "end4mac.seedColorHex") ?? "#4B8B82" {
        didSet { UserDefaults.standard.set(seedColorHex, forKey: "end4mac.seedColorHex") }
    }

    var presets: [ShellPreset] = ShellState.loadPresets()
    var activePresetID: String = UserDefaults.standard.string(forKey: "end4mac.activePresetID") ?? "preset_1" {
        didSet { UserDefaults.standard.set(activePresetID, forKey: "end4mac.activePresetID") }
    }

    init() {
        // Older builds froze whatever the status line said ("Up • 6h") into
        // the custom status field. Drop that stale value and switch to live
        // uptime, so the card shows the real time since boot again.
        let saved = UserDefaults.standard.string(forKey: "end4mac.userCardStatus") ?? ""
        if saved.range(of: #"^Up\s*[•·]\s*\d"#, options: .regularExpression) != nil {
            userCardStatus = ""
            UserDefaults.standard.removeObject(forKey: "end4mac.userCardStatus")
            statusMode = "Uptime"
            UserDefaults.standard.set("Uptime", forKey: "end4mac.statusMode")
        }
        upgradeAndLockDefaultPresets()
    }

    private func upgradeAndLockDefaultPresets() {
        var changed = false
        let enaAvatar = "/Users/papemalicksene/Downloads/hyprland/avatar/𝆹𝅥 Ena Shinonome pfp ↝ pjsekai ˎˊ˗.png"
        let hasEna = FileManager.default.fileExists(atPath: enaAvatar)

        if let idx = presets.firstIndex(where: { $0.id == "preset_1" }), presets[idx].widgetPositions == nil {
            var p1 = presets[idx]
            p1.barStyle = .hug
            p1.groupStyle = .no
            p1.barPosition = .top
            p1.enabledWidgets = [WidgetKind.userCard, .worldClock, .imageConverter, .clock, .media, .weather, .cpu, .ram, .battery]
            p1.widgetBackgroundHex = userCardBackgroundHex
            p1.widgetTextHex = userCardTextHex
            p1.widgetAccentHex = userCardAccentHex
            p1.userCardCircleImagePath = userCardCircleImagePath
            p1.userCardAvatarImagePath = userCardAvatarImagePath
            p1.weatherThumbnailPath = nil
            p1.clockCompactStyle = false
            p1.userCardCompactStyle = false
            p1.widgetPositions = Self.preset1Positions()
            p1.isLocked = true
            presets[idx] = p1
            changed = true
        }

        if let idx = presets.firstIndex(where: { $0.id == "preset_2" }) {
            let needsUpgrade = presets[idx].widgetPositions == nil
                || (presets[idx].widgetPositions?["userCard"]?[1] ?? 0) >= 780
                || presets[idx].widgetBackgroundHex != "#604F42"
            if needsUpgrade {
                var p2 = presets[idx]
                let wp2 = "/Users/papemalicksene/Downloads/hyprland/images/2.jpeg"
                if p2.wallpaperPath == nil, FileManager.default.fileExists(atPath: wp2) {
                    p2.wallpaperPath = wp2
                }
                p2.name = "Preset 2"
                p2.subtitle = "Islands • Warm"
                p2.seedHex = "#C9A287"
                p2.isDark = true
                p2.scheme = .tonalSpot
                p2.barStyle = .islands
                p2.groupStyle = .no
                p2.barPosition = .top
                p2.enabledWidgets = [.userCard, .worldClock, .imageConverter, .clock, .media, .weather, .cpu, .ram, .battery, .calendar]
                p2.widgetBackgroundHex = "#604F42"
                p2.widgetTextHex = "#EBD5C5"
                p2.widgetAccentHex = "#E6C7B3"
                if hasEna {
                    p2.userCardAvatarImagePath = enaAvatar
                    p2.userCardCircleImagePath = enaAvatar
                    p2.weatherThumbnailPath = enaAvatar
                }
                p2.clockCompactStyle = true
                p2.userCardCompactStyle = true
                p2.glassStyle = false
                p2.widgetPositions = Self.preset2Positions()
                presets[idx] = p2
                if activePresetID == "preset_2" {
                    userCardBackgroundHex = "#604F42"
                    userCardTextHex = "#EBD5C5"
                    userCardAccentHex = "#E6C7B3"
                    persistUserCard()
                }
                changed = true
            }
        }

        if let idx = presets.firstIndex(where: { $0.id == "preset_3" }) {
            let needsUpgrade = presets[idx].glassStyle != true || presets[idx].widgetPositions == nil
            if needsUpgrade {
                var p3 = presets[idx]
                let wp3 = "/Users/papemalicksene/Downloads/hyprland/images/3.jpg"
                let face3 = "/Users/papemalicksene/Downloads/hyprland/avatar/3.jpg"
                let face2 = "/Users/papemalicksene/Downloads/hyprland/avatar/2.jpg"
                if FileManager.default.fileExists(atPath: wp3) { p3.wallpaperPath = wp3 }
                p3.name = "Preset 3"
                p3.subtitle = "Glass • Midnight"
                p3.seedHex = "#6C7FA8"
                p3.isDark = true
                p3.scheme = .expressive
                p3.barStyle = .hug
                p3.groupStyle = .no
                p3.barPosition = .bottom
                p3.glassStyle = true
                p3.enabledWidgets = [.userCard, .worldClock, .imageConverter, .clock, .media, .weather, .cpu, .ram, .battery, .calendar, .avatar]
                p3.widgetBackgroundHex = "#4A4D5A"
                p3.widgetTextHex = "#E3E6F0"
                p3.widgetAccentHex = "#BEC0CE"
                if FileManager.default.fileExists(atPath: face3) {
                    p3.userCardCircleImagePath = face3
                    p3.userCardAvatarImagePath = face3
                }
                if FileManager.default.fileExists(atPath: face2) {
                    p3.weatherThumbnailPath = face2
                }
                p3.clockCompactStyle = false
                p3.userCardCompactStyle = false
                p3.widgetPositions = Self.preset3Positions()
                presets[idx] = p3
                if activePresetID == "preset_3" {
                    glassStyleEnabled = true
                    if !UserDefaults.standard.bool(forKey: "end4mac.preset3WebpDefault") {
                        UserDefaults.standard.set(true, forKey: "end4mac.preset3WebpDefault")
                        converterFormat = "WEBP"
                    }
                    barPosition = .bottom
                    seedColorHex = p3.seedHex
                    isDark = true
                    scheme = .expressive
                    barStyle = .hug
                    enabledWidgets = Set(p3.enabledWidgets ?? [])
                    userCardBackgroundHex = "#4A4D5A"
                    userCardTextHex = "#E3E6F0"
                    userCardAccentHex = "#BEC0CE"
                    userCardCircleImagePath = p3.userCardCircleImagePath
                    userCardAvatarImagePath = p3.userCardAvatarImagePath
                    weatherThumbnailPath = p3.weatherThumbnailPath
                    clockCompactStyle = false
                    userCardCompactStyle = false
                    persistUserCard()
                    if let positions = p3.widgetPositions,
                       let screen = NSScreen.main ?? NSScreen.screens.first {
                        let scale = max(0.55, min(1.0, screen.frame.height / 1080.0))
                        for (id, coords) in positions where coords.count == 2 {
                            let x = Double(screen.frame.minX) + coords[0] * Double(scale)
                            let top = coords[1] * Double(scale)
                            UserDefaults.standard.set(["x": x, "top": top], forKey: "end4mac.widget.\(id)")
                        }
                    }
                    if let wp = p3.wallpaperPath, FileManager.default.fileExists(atPath: wp) {
                        customWallpaperPath = wp
                        lastWallpaperChangeAt = Date()
                        wallpaperRevision &+= 1
                        recordRecentWallpaper(wp)
                    }
                }
                changed = true
            }
        }

        if let idx = presets.firstIndex(where: { $0.id == "preset_4" }) {
            let needsUpgrade = presets[idx].roseStyle != true || presets[idx].glassStyle != true
                || presets[idx].widgetPositions == nil
            if needsUpgrade {
                var p4 = presets[idx]
                let wp4 = "/Users/papemalicksene/Downloads/hyprland/images/4.jpeg"
                let face33 = "/Users/papemalicksene/Downloads/hyprland/avatar/33.jpg"
                let face34 = "/Users/papemalicksene/Downloads/hyprland/avatar/34.webp"
                if FileManager.default.fileExists(atPath: wp4) { p4.wallpaperPath = wp4 }
                p4.name = "Preset 4"
                p4.subtitle = "Rose • frame 017"
                p4.seedHex = "#B85D5D"
                p4.isDark = true
                p4.scheme = .content
                p4.barStyle = .hug
                p4.groupStyle = .no
                p4.barPosition = .top
                p4.glassStyle = true
                p4.roseStyle = true
                p4.enabledWidgets = [.userCard, .worldClock, .imageConverter, .clock, .media, .weather, .cpu, .ram, .battery, .calendar, .avatar]
                p4.widgetBackgroundHex = "#784238"
                p4.widgetTextHex = "#FAD9D0"
                p4.widgetAccentHex = "#EEB2A6"
                p4.userCardCircleImagePath = hasEna ? enaAvatar : nil
                p4.userCardAvatarImagePath = hasEna ? enaAvatar : nil
                if FileManager.default.fileExists(atPath: face33) {
                    p4.userCardCircleImagePath = face33
                    p4.userCardAvatarImagePath = face33
                }
                p4.weatherThumbnailPath = FileManager.default.fileExists(atPath: face34) ? face34 : nil
                p4.clockCompactStyle = true
                p4.userCardCompactStyle = true
                p4.widgetPositions = Self.preset4Positions()
                presets[idx] = p4
                if activePresetID == "preset_4" {
                    applyPresetState(p4)
                }
                changed = true
            }
        }

        // Preset 3 avatar widget grew from 118 to 132pt beside the weather
        // card; move existing saved positions once so it keeps its gap.
        if activePresetID == "preset_3", !UserDefaults.standard.bool(forKey: "end4mac.preset3AvatarLarge") {
            UserDefaults.standard.set(true, forKey: "end4mac.preset3AvatarLarge")
            let screen = NSScreen.main ?? NSScreen.screens.first
            let scale = max(0.55, min(1.0, (screen?.frame.height ?? 1080.0) / 1080.0))
            let minX = Double(screen?.frame.minX ?? 0)
            if let saved = UserDefaults.standard.dictionary(forKey: "end4mac.widget.avatar"),
               let x = saved["x"] as? Double, abs(x - (minX + 696.0 * Double(scale))) < 6 {
                UserDefaults.standard.set(["x": minX + 682.0 * Double(scale), "top": 6.0 * Double(scale)], forKey: "end4mac.widget.avatar")
            }
        }

        if changed {
            persistPresets()
        }
    }

    static func preset1Positions() -> [String: [Double]] {
        // Capture whatever positions Preset 1 currently has saved, falling back
        // to the 1080p reference coordinates.
        let defaults: [(String, Double, Double)] = [
            ("userCard", 24, 48), ("worldClock", 24, 432), ("imageConverter", 24, 696),
            ("clock", 1476, 372), ("media", 1476, 684), ("weather", 1476, 816),
            ("cpu", 1476, 948), ("ram", 1620, 948), ("battery", 1764, 948),
            ("calendar", 1186, 804)
        ]
        var result: [String: [Double]] = [:]
        let screen = NSScreen.main ?? NSScreen.screens.first
        let scale = max(0.55, min(1.0, (screen?.frame.height ?? 1080.0) / 1080.0))
        let minX = Double(screen?.frame.minX ?? 0)
        for (id, defX, defTop) in defaults {
            if let saved = UserDefaults.standard.dictionary(forKey: "end4mac.widget.\(id)"),
               let x = saved["x"] as? Double, let top = saved["top"] as? Double {
                result[id] = [(x - minX) / Double(scale), top / Double(scale)]
            } else {
                result[id] = [defX, defTop]
            }
        }
        return result
    }

    static func preset2Positions() -> [String: [Double]] {
        // Exact frame_009.jpg 1080p layout lifted comfortably above the macOS Dock:
        // Weather + Clock top-center, and the 5-column bottom row higher up.
        let screen = NSScreen.main ?? NSScreen.screens.first
        let scale = max(0.55, min(1.0, (screen?.frame.height ?? 1080.0) / 1080.0))
        let dockHeightPx = Double((screen?.visibleFrame.minY ?? 0) - (screen?.frame.minY ?? 0))
        let bottomClearance = max(144.0, (dockHeightPx / Double(scale)) + 44.0)
        let rowTop = 1080.0 - bottomClearance - 244.0
        let tileTop = rowTop + 126.0
        return [
            "weather": [762, 52],
            "clock": [750, 178],
            "userCard": [170, rowTop],
            "worldClock": [460, rowTop],
            "media": [750, rowTop],
            "cpu": [750, tileTop],
            "ram": [894, tileTop],
            "battery": [1038, tileTop],
            "calendar": [1184, rowTop],
            "imageConverter": [1474, rowTop]
        ]
    }

    /// frame_010.jpg 1080p layout (Bottom bar + corner widgets), raised so
    /// the user's Dock stays visible underneath. Bottom widgets sit just above
    /// the bar, which itself sits above the Dock.
    static func preset3Positions() -> [String: [Double]] {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let height = Double(screen?.frame.height ?? 1080.0)
        let scale = max(0.55, min(1.0, height / 1080.0))
        let dockHeight = Double((screen?.visibleFrame.minY ?? 0) - (screen?.frame.minY ?? 0))
        let barBottom = 1080.0 - (dockHeight / scale + 8.0)
        let barTop = barBottom - 44.0
        return [
            // Top row (frame_010 at 1920x1080, raised 1:1 above the Dock)
            "cpu": [12, 12],
            "ram": [156, 12],
            "battery": [300, 12],
            "avatar": [682, 6],
            "weather": [828, 12],
            "calendar": [1105, 12],
            "media": [1488, 12],
            // Bottom cluster: same gaps above the bar as the frame, with the
            // whole bar + widgets lifted clear of the macOS Dock.
            "userCard": [12, barTop - 21.0 - 215.0],
            "imageConverter": [1620, barTop - 16.0 - 251.0],
            "worldClock": [758, barTop - 18.0 - 117.0],
            "clock": [764, barTop - 18.0 - 117.0 - 134.0]
        ]
    }

    /// frame_017.jpg 1080p layout (rose glass preset, top capsule bar).
    static func preset4Positions() -> [String: [Double]] {
        return [
            "userCard": [12, 60],
            "media": [744, 60],
            "cpu": [1776, 60],
            "ram": [1776, 192],
            "battery": [1776, 324],
            "calendar": [12, 576],
            "worldClock": [12, 708],
            "clock": [1500, 624],
            "imageConverter": [1634, 576],
            "weather": [1634, 840],
            "avatar": [1522, 840]
        ]
    }

    private static var presetsFileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("End4Mac", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("presets.json")
    }

    static var defaultPresets: [ShellPreset] {
        // Portable defaults: no machine-specific wallpaper paths. Users can
        // attach their own wallpaper to any preset.
        return [
            ShellPreset(id: "preset_1", name: "Preset 1", subtitle: "Transparent • Reference", seedHex: "#4B8B82", isDark: true, scheme: .auto, barStyle: .hug, wallpaperPath: nil),
            ShellPreset(id: "preset_2", name: "Preset 2", subtitle: "Warm", seedHex: "#C99A7E", isDark: true, scheme: .tonalSpot, barStyle: .hug, wallpaperPath: nil),
            ShellPreset(id: "preset_3", name: "Preset 3", subtitle: "Glass • Midnight", seedHex: "#6C7FA8", isDark: true, scheme: .expressive, barStyle: .hug, wallpaperPath: nil, barPosition: .bottom, glassStyle: true),
            ShellPreset(id: "preset_4", name: "Preset 4", subtitle: "Rose", seedHex: "#B85D5D", isDark: true, scheme: .content, barStyle: .hug, wallpaperPath: nil),
            ShellPreset(id: "preset_5", name: "Preset 5", subtitle: "Neutral", seedHex: "#7A7F9A", isDark: true, scheme: .neutral, barStyle: .hug, wallpaperPath: nil),
            ShellPreset(id: "preset_6", name: "Preset 6", subtitle: "Fidelity", seedHex: "#6B8E78", isDark: true, scheme: .fidelity, barStyle: .hug, wallpaperPath: nil)
        ]
    }

    static func loadPresets() -> [ShellPreset] {
        guard let data = try? Data(contentsOf: presetsFileURL),
              let decoded = try? JSONDecoder().decode([ShellPreset].self, from: data),
              !decoded.isEmpty else {
            return defaultPresets
        }
        return decoded
    }

    func persistPresets() {
        if let data = try? JSONEncoder().encode(presets) {
            try? data.write(to: Self.presetsFileURL)
        }
    }

    // MARK: - User card personalisation

    private static let imageCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 12
        return cache
    }()

    static func clearImageCache() {
        imageCache.removeAllObjects()
    }

    static func cachedImage(at path: String) -> NSImage? {
        let key = path as NSString
        if let hit = imageCache.object(forKey: key) { return hit }
        guard let image = NSImage(contentsOfFile: path) else { return nil }
        imageCache.setObject(image, forKey: key, cost: 1)
        return image
    }

    var userCardCircleImage: NSImage? {
        if let path = userCardCircleImagePath, let image = Self.cachedImage(at: path) {
            return image
        }
        return WidgetAssets.circleAvatar
    }

    var userCardAvatarImage: NSImage? {
        if let path = userCardAvatarImagePath, let image = Self.cachedImage(at: path) {
            return image
        }
        return WidgetAssets.userAvatar
    }

    func persistUserCard() {
        let defaults = UserDefaults.standard
        defaults.set(userCardName, forKey: "end4mac.userCardName")
        defaults.set(userCardStatus, forKey: "end4mac.userCardStatus")
        defaults.set(descriptionText, forKey: "end4mac.descriptionText")
        if let path = userCardCircleImagePath {
            defaults.set(path, forKey: "end4mac.userCardCircleImagePath")
        } else {
            defaults.removeObject(forKey: "end4mac.userCardCircleImagePath")
        }
        if let path = userCardAvatarImagePath {
            defaults.set(path, forKey: "end4mac.userCardAvatarImagePath")
        } else {
            defaults.removeObject(forKey: "end4mac.userCardAvatarImagePath")
        }
        defaults.set(userCardBackgroundHex, forKey: "end4mac.userCardBackgroundHex")
        defaults.set(userCardTextHex, forKey: "end4mac.userCardTextHex")
        defaults.set(userCardAccentHex, forKey: "end4mac.userCardAccentHex")
    }

    // MARK: - User card colors

    var userCardBackgroundColor: Color {
        Color(nsColor: NSColor(hex: userCardBackgroundHex) ?? NSColor(srgbRed: 64.0 / 255.0, green: 78.0 / 255.0, blue: 78.0 / 255.0, alpha: 1))
    }

    var userCardTextColor: Color {
        Color(nsColor: NSColor(hex: userCardTextHex) ?? NSColor(srgbRed: 0.62, green: 0.68, blue: 0.68, alpha: 1))
    }

    var userCardAccentColor: Color {
        Color(nsColor: NSColor(hex: userCardAccentHex) ?? NSColor(srgbRed: 0.78, green: 0.835, blue: 0.835, alpha: 1))
    }

    /// Ink used on top of the accent color (Lock button label/icon).
    var userCardAccentInk: Color {
        guard let c = NSColor(hex: userCardAccentHex)?.usingColorSpace(.sRGB) else {
            return Color(red: 0.16, green: 0.22, blue: 0.22)
        }
        let luminance = 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
        return luminance > 0.5
            ? Color(red: 0.16, green: 0.22, blue: 0.22)
            : Color(red: 0.95, green: 0.97, blue: 0.97)
    }

    // MARK: - Global widget palette (derived from the three chosen colors)

    var widgetBackgroundColor: Color { userCardBackgroundColor }
    var widgetTextColor: Color { userCardTextColor }

    /// Main text (times, temperature, values) and primary icons.
    var widgetInkPrimary: Color { userCardTextColor }
    /// Names, titles, conditions, tz names, labels.
    var widgetInkSecondary: Color { userCardTextColor.opacity(0.70) }
    /// Dates, captions, stats, offsets, gear buttons.
    var widgetInkTertiary: Color { userCardTextColor.opacity(0.52) }
    /// Faint helper text (uptime, weather stats).
    var widgetInkFaint: Color { userCardTextColor.opacity(0.42) }
    /// Filled accent shapes: Lock pill, date chip header, play seal, weather/resource badges.
    var widgetAccentColor: Color { userCardAccentColor }
    var widgetAccentInk: Color { userCardAccentInk }

    func resetUserCardColors() {
        userCardBackgroundHex = "#404E4E"
        userCardTextHex = "#CEDCDC"
        userCardAccentHex = "#C7D5D5"
        persistUserCard()
    }

    private static var userCardImagesDirectory: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("End4Mac/UserCard", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func importUserCardImage(from url: URL, named name: String) -> String {
        let ext = url.pathExtension.isEmpty ? "png" : url.pathExtension.lowercased()
        let dest = Self.userCardImagesDirectory.appendingPathComponent("\(name).\(ext)")
        // Clear any older copy with a different extension.
        if let existing = try? FileManager.default.contentsOfDirectory(at: Self.userCardImagesDirectory, includingPropertiesForKeys: nil) {
            for file in existing where file.deletingPathExtension().lastPathComponent == name {
                try? FileManager.default.removeItem(at: file)
            }
        }
        do {
            try FileManager.default.copyItem(at: url, to: dest)
            return dest.path
        } catch {
            return url.path
        }
    }

    func setUserCardCircleImage(from url: URL) {
        userCardCircleImagePath = importUserCardImage(from: url, named: "circle")
        persistUserCard()
    }

    func setUserCardAvatarImage(from url: URL) {
        userCardAvatarImagePath = importUserCardImage(from: url, named: "avatar")
        persistUserCard()
    }

    var activeToast: ToastNotification? = nil
    var notifications: [ToastNotification] = []
    var unreadNotificationCount: Int = 0

    var showSettingsWindow: Bool = false
    var selectedSettingsTab: SettingsTab = .quick
    var showAppGrid: Bool = false
    var dockPinned: Bool = true

    var theme: MaterialTheme {
        MaterialTheme(seedHex: seedColorHex, isDark: isDark, scheme: scheme, transparency: transparencyEnabled)
    }

    /// Keeps Automatic honest: follows the macOS Light/Dark appearance and
    /// extracts the accent from the current desktop wallpaper. Cheap to call
    /// often — it only does work when the appearance or wallpaper changed.
    func applyAutomaticTheme(force: Bool = false) {
        guard automaticTheme else { return }
        let systemDark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        if isDark != systemDark {
            withAnimation(.easeInOut(duration: 0.25)) { isDark = systemDark }
        }
        let currentWallpaper = Self.systemWallpaperPath
        if force || autoSeedWallpaperPath != currentWallpaper {
            autoSeedWallpaperPath = currentWallpaper
            if let path = currentWallpaper,
               let image = NSImage(contentsOfFile: path),
               let hex = MaterialTheme.extractDominantHex(from: image) {
                withAnimation(.easeInOut(duration: 0.25)) { seedColorHex = hex }
            }
        }
    }

    func setWallpaper(url: URL, updateSeed: Bool = true, animate: Bool = true) {
        let oldPath = effectiveWallpaperPath
        let newPath = url.path
        customWallpaperPath = newPath
        lastWallpaperChangeAt = Date()
        wallpaperRevision &+= 1
        recordRecentWallpaper(newPath)
        let applySystem: @MainActor @Sendable () -> Void = {
            if let screen = NSScreen.main ?? NSScreen.screens.first {
                try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
            }
            Task { @MainActor in
                ShellState.shared.wallpaperRevision &+= 1
            }
        }
        if animate {
            WallpaperRevealController.shared.reveal(newPath: newPath, oldPath: oldPath, applyDesktopImage: applySystem)
        } else {
            applySystem()
        }
        if updateSeed, let img = NSImage(contentsOf: url), let hex = MaterialTheme.extractDominantHex(from: img) {
            seedColorHex = hex
        }
        autoSeedWallpaperPath = newPath
        if automaticTheme { applyAutomaticTheme(force: false) }
    }

    /// Applies the saved look of a preset immediately (used by one-time
    /// upgrades on launch, without the animated transition).
    private func applyPresetState(_ preset: ShellPreset) {
        activePresetID = preset.id
        seedColorHex = preset.seedHex
        isDark = preset.isDark
        scheme = preset.scheme
        barStyle = preset.barStyle
        glassStyleEnabled = preset.glassStyle ?? false
        roseStyleEnabled = preset.roseStyle ?? false
        if preset.id == "preset_3" || preset.id == "preset_4" { converterFormat = "WEBP" }
        if let gs = preset.groupStyle { groupStyle = gs }
        if let bp = preset.barPosition { barPosition = bp }
        if let widgets = preset.enabledWidgets { enabledWidgets = Set(widgets) }
        if let bg = preset.widgetBackgroundHex { userCardBackgroundHex = bg }
        if let txt = preset.widgetTextHex { userCardTextHex = txt }
        if let acc = preset.widgetAccentHex { userCardAccentHex = acc }
        userCardCircleImagePath = preset.userCardCircleImagePath
        userCardAvatarImagePath = preset.userCardAvatarImagePath
        weatherThumbnailPath = preset.weatherThumbnailPath
        clockCompactStyle = preset.clockCompactStyle ?? false
        userCardCompactStyle = preset.userCardCompactStyle ?? false
        persistUserCard()
        let resolvedPositions: [String: [Double]]? = preset.roseStyle == true
            ? Self.preset4Positions()
            : (preset.glassStyle == true ? Self.preset3Positions() : preset.widgetPositions)
        if let positions = resolvedPositions,
           let screen = NSScreen.main ?? NSScreen.screens.first {
            let scale = max(0.55, min(1.0, screen.frame.height / 1080.0))
            for (id, coords) in positions where coords.count == 2 {
                let x = Double(screen.frame.minX) + coords[0] * Double(scale)
                let top = coords[1] * Double(scale)
                UserDefaults.standard.set(["x": x, "top": top], forKey: "end4mac.widget.\(id)")
            }
        }
        if let wp = preset.wallpaperPath, FileManager.default.fileExists(atPath: wp) {
            customWallpaperPath = wp
            lastWallpaperChangeAt = Date()
            wallpaperRevision &+= 1
            recordRecentWallpaper(wp)
        }
        NotificationCenter.default.post(name: .animateWidgetPositions, object: nil)
    }

    func applyPreset(_ preset: ShellPreset) {
        automaticTheme = false
        autoSeedWallpaperPath = nil
        let oldWallpaper = effectiveWallpaperPath

        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
            activePresetID = preset.id
            seedColorHex = preset.seedHex
            isDark = preset.isDark
            scheme = preset.scheme
            barStyle = preset.barStyle
            glassStyleEnabled = preset.glassStyle ?? false
            roseStyleEnabled = preset.roseStyle ?? false
            if preset.id == "preset_3" || preset.id == "preset_4" { converterFormat = "WEBP" }
            if let gs = preset.groupStyle { groupStyle = gs }
            if let bp = preset.barPosition { barPosition = bp }
            if let widgets = preset.enabledWidgets {
                enabledWidgets = Set(widgets)
            }
            if let bg = preset.widgetBackgroundHex { userCardBackgroundHex = bg }
            if let txt = preset.widgetTextHex { userCardTextHex = txt }
            if let acc = preset.widgetAccentHex { userCardAccentHex = acc }

            if preset.id == "preset_1" || preset.userCardCircleImagePath != nil {
                userCardCircleImagePath = preset.userCardCircleImagePath
            }
            if preset.id == "preset_1" || preset.userCardAvatarImagePath != nil {
                userCardAvatarImagePath = preset.userCardAvatarImagePath
            }
            weatherThumbnailPath = preset.weatherThumbnailPath
            clockCompactStyle = preset.clockCompactStyle ?? false
            userCardCompactStyle = preset.userCardCompactStyle ?? false
            persistUserCard()

            let resolvedPositions: [String: [Double]]? = preset.id == "preset_2"
                ? Self.preset2Positions()
                : (preset.roseStyle == true ? Self.preset4Positions()
                   : (preset.glassStyle == true ? Self.preset3Positions() : preset.widgetPositions))
            if let positions = resolvedPositions,
               let screen = NSScreen.main ?? NSScreen.screens.first {
                let scale = max(0.55, min(1.0, screen.frame.height / 1080.0))
                for (id, coords) in positions where coords.count == 2 {
                    let x = Double(screen.frame.minX) + coords[0] * Double(scale)
                    let top = coords[1] * Double(scale)
                    UserDefaults.standard.set(["x": x, "top": top], forKey: "end4mac.widget.\(id)")
                }
            }

            if let wp = preset.wallpaperPath, FileManager.default.fileExists(atPath: wp) {
                customWallpaperPath = wp
                lastWallpaperChangeAt = Date()
                wallpaperRevision &+= 1
                recordRecentWallpaper(wp)
                let url = URL(fileURLWithPath: wp)
                WallpaperRevealController.shared.reveal(newPath: wp, oldPath: oldWallpaper) {
                    if let screen = NSScreen.main ?? NSScreen.screens.first {
                        try? NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:])
                    }
                    Task { @MainActor in
                        ShellState.shared.wallpaperRevision &+= 1
                    }
                }
            }
        }
        NotificationCenter.default.post(name: .animateWidgetPositions, object: nil)
    }

    func updatePresetWithCurrentLook(_ preset: ShellPreset) {
        guard let idx = presets.firstIndex(where: { $0.id == preset.id }) else { return }
        var updated = snapshotCurrentPreset(id: preset.id, name: preset.name, subtitle: preset.subtitle)
        updated.isLocked = preset.isLocked
        presets[idx] = updated
        persistPresets()
        showToast(title: "Updated preset", subtitle: preset.name, icon: "checkmark.circle")
    }

    private func snapshotCurrentPreset(id: String, name: String, subtitle: String) -> ShellPreset {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let scale = max(0.55, min(1.0, (screen?.frame.height ?? 1080.0) / 1080.0))
        let minX = Double(screen?.frame.minX ?? 0)
        var positions: [String: [Double]] = [:]
        let ids = ["userCard", "worldClock", "imageConverter", "clock", "media", "weather", "cpu", "ram", "battery", "calendar", "avatar"]
        for wid in ids {
            if let saved = UserDefaults.standard.dictionary(forKey: "end4mac.widget.\(wid)"),
               let x = saved["x"] as? Double, let top = saved["top"] as? Double {
                positions[wid] = [(x - minX) / Double(scale), top / Double(scale)]
            }
        }
        return ShellPreset(
            id: id,
            name: name,
            subtitle: subtitle,
            seedHex: seedColorHex,
            isDark: isDark,
            scheme: scheme,
            barStyle: barStyle,
            wallpaperPath: customWallpaperPath ?? effectiveWallpaperPath,
            groupStyle: groupStyle,
            barPosition: barPosition,
            enabledWidgets: Array(enabledWidgets),
            widgetBackgroundHex: userCardBackgroundHex,
            widgetTextHex: userCardTextHex,
            widgetAccentHex: userCardAccentHex,
            userCardCircleImagePath: userCardCircleImagePath,
            userCardAvatarImagePath: userCardAvatarImagePath,
            weatherThumbnailPath: weatherThumbnailPath,
            clockCompactStyle: clockCompactStyle,
            userCardCompactStyle: userCardCompactStyle,
            widgetPositions: positions.isEmpty ? nil : positions,
            isLocked: false,
            glassStyle: glassStyleEnabled,
            roseStyle: roseStyleEnabled
        )
    }

    /// Saves the current look as a preset. The name field accepts
    /// "name, description (optional)": the part after the first comma
    /// becomes the preset's description.
    func saveNewPreset(name: String) {
        let parts = name.split(separator: ",", maxSplits: 1, omittingEmptySubsequences: false)
        let presetName = parts.first.map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        guard !presetName.isEmpty else { return }
        let description = parts.count > 1
            ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines)
            : ""
        let preset = snapshotCurrentPreset(
            id: UUID().uuidString,
            name: presetName,
            subtitle: description.isEmpty ? "Saved preset" : description
        )
        presets.insert(preset, at: 0)
        persistPresets()
        showToast(title: "Saved preset", subtitle: presetName, icon: "square.and.arrow.down")
    }

    func removePreset(_ preset: ShellPreset) {
        presets.removeAll { $0.id == preset.id }
        persistPresets()
    }

    func toggleWidget(_ kind: WidgetKind) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) {
            if enabledWidgets.contains(kind) {
                enabledWidgets.remove(kind)
            } else {
                enabledWidgets.insert(kind)
            }
        }
    }

    /// On-screen design size for a desktop widget in the current style.
    func activeDesignSize(for id: DesktopWidgetID) -> CGSize {
        if roseStyleEnabled {
            // Measured 1:1 from frame_017.jpg at 1920x1080.
            switch id {
            case .userCard: return CGSize(width: 275, height: 252)
            case .worldClock: return CGSize(width: 275, height: 251)
            case .imageConverter: return CGSize(width: 275, height: 251)
            case .clock: return CGSize(width: 150, height: 210)
            case .media: return CGSize(width: 420, height: 120)
            case .weather: return CGSize(width: 275, height: 119)
            case .cpu, .ram, .battery: return CGSize(width: 131, height: 120)
            case .calendar: return CGSize(width: 275, height: 118)
            case .avatar: return CGSize(width: 111, height: 120)
            }
        }
        if glassStyleEnabled {
            // Measured 1:1 from frame_010.jpg at 1920x1080.
            switch id {
            case .userCard: return CGSize(width: 271, height: 215)
            case .worldClock: return CGSize(width: 416, height: 117)
            case .imageConverter: return CGSize(width: 277, height: 251)
            case .clock: return CGSize(width: 380, height: 150)
            case .media: return CGSize(width: 416, height: 118)
            case .weather: return CGSize(width: 274, height: 118)
            case .cpu, .ram, .battery: return CGSize(width: 132, height: 120)
            case .calendar: return CGSize(width: 148, height: 120)
            case .avatar: return CGSize(width: 132, height: 132)
            }
        }
        if id == .avatar { return CGSize(width: 118, height: 118) }
        if id == .userCard && userCardCompactStyle {
            return CGSize(width: 276, height: 244)
        }
        if id == .clock && clockCompactStyle {
            return CGSize(width: 420, height: 240)
        }
        if id == .weather && weatherThumbnailPath != nil {
            return CGSize(width: 396, height: 116)
        }
        return id.designSize
    }

    func showToast(title: String, subtitle: String, icon: String = "bell.fill") {
        guard notificationsEnabled else { return }
        let notification = ToastNotification(title: title, subtitle: subtitle, timestamp: "Now", icon: icon)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            activeToast = notification
            notifications.insert(notification, at: 0)
            if notifications.count > 25 { notifications.removeLast(notifications.count - 25) }
            unreadNotificationCount += 1
        }
        ShellWindowManager.shared.showToastPanel()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            if activeToast?.id == notification.id {
                dismissActiveToast()
            }
        }
    }

    func dismissActiveToast() {
        guard activeToast != nil else { return }
        withAnimation(.easeOut(duration: 0.25)) {
            activeToast = nil
        }
        ShellWindowManager.shared.hideToastPanel()
    }
}
