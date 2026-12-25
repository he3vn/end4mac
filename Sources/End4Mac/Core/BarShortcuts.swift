import AppKit
import UniformTypeIdentifiers

/// One shortcut in the bar's customizable shortcut strip (the middle item
/// between weather and date). A shortcut is either a built-in tool (Pomodoro,
/// Media, Lock Screen, Mission Control, End4Mac Settings) or an app whose real
/// icon is shown in the bar and opened with a click.
struct BarShortcut: Codable, Identifiable, Hashable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case pomodoro
        case media
        case lockScreen
        case missionControl
        case settings
        case app

        var id: String { rawValue }

        /// Built-in shortcuts that can be added more than once (apps aside).
        static let builtins: [Kind] = [.pomodoro, .media, .lockScreen, .missionControl, .settings]
        var isBuiltin: Bool { self != .app }

        var title: String {
            switch self {
            case .pomodoro: return "Pomodoro"
            case .media: return "Media Play/Pause"
            case .lockScreen: return "Lock Screen"
            case .missionControl: return "Mission Control"
            case .settings: return "End4Mac Settings"
            case .app: return "App"
            }
        }

        /// SF Symbol shown in the bar and in menus.
        var symbol: String {
            switch self {
            case .pomodoro: return "timer"
            case .media: return "playpause.fill"
            case .lockScreen: return "lock.fill"
            case .missionControl: return "rectangle.3.group"
            case .settings: return "gearshape.fill"
            case .app: return "app"
            }
        }
    }

    var kind: Kind
    /// For `.app` shortcuts: bundle identifier, display name and (optionally)
    /// the app's path when macOS can't resolve the bundle id (e.g. a dev build).
    var bundleID: String?
    var name: String?
    var path: String?

    init(kind: Kind, bundleID: String? = nil, name: String? = nil, path: String? = nil) {
        self.kind = kind
        self.bundleID = bundleID
        self.name = name
        self.path = path
    }

    var id: String {
        switch kind {
        case .app: return "app:" + (bundleID ?? path ?? name ?? "unknown")
        default: return "builtin:" + kind.rawValue
        }
    }

    /// What the default bar shows: the five-dot Pomodoro strip, unchanged.
    static let defaultShortcuts: [BarShortcut] = [BarShortcut(kind: .pomodoro)]
}

/// Resolves icons, names and launching for app shortcuts.
enum ShortcutApp {
    struct RunningApp: Identifiable {
        let bundleID: String
        let name: String
        let icon: NSImage
        var id: String { bundleID }
    }

    static func icon(for shortcut: BarShortcut) -> NSImage {
        guard shortcut.kind == .app else {
            return NSImage(systemSymbolName: shortcut.kind.symbol, accessibilityDescription: shortcut.kind.title)
                ?? NSWorkspace.shared.icon(for: .application)
        }
        if let running = runningApplication(for: shortcut), let icon = running.icon { return icon }
        if let url = url(for: shortcut) { return NSWorkspace.shared.icon(forFile: url.path) }
        return NSWorkspace.shared.icon(for: .application)
    }

    static func displayName(_ shortcut: BarShortcut) -> String {
        if shortcut.kind != .app { return shortcut.kind.title }
        if let name = shortcut.name, !name.isEmpty { return name }
        if let running = runningApplication(for: shortcut), let name = running.localizedName { return name }
        if let url = url(for: shortcut) { return FileManager.default.displayName(atPath: url.path) }
        return shortcut.bundleID ?? "App"
    }

    /// Regular apps currently running, one entry per bundle id, sorted by name.
    static func runningApps(excluding ids: Set<String>) -> [RunningApp] {
        var seen = Set<String>()
        var result: [RunningApp] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let bundleID = app.bundleIdentifier, !seen.contains(bundleID) else { continue }
            guard !ids.contains("app:" + bundleID) else { continue }
            seen.insert(bundleID)
            let name = app.localizedName ?? bundleID
            let icon = app.icon
                ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) }
                ?? NSWorkspace.shared.icon(for: .application)
            result.append(RunningApp(bundleID: bundleID, name: name, icon: icon))
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Opens the app (or brings it to the front with all its windows).
    static func open(_ shortcut: BarShortcut) {
        guard shortcut.kind == .app else { return }
        if let app = runningApplication(for: shortcut) {
            app.unhide()
            app.activate(options: [.activateAllWindows])
            return
        }
        guard let url = url(for: shortcut), FileManager.default.fileExists(atPath: url.path) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    private static func runningApplication(for shortcut: BarShortcut) -> NSRunningApplication? {
        let running = NSWorkspace.shared.runningApplications
        if let bundleID = shortcut.bundleID, !bundleID.isEmpty,
           let app = running.first(where: { $0.bundleIdentifier == bundleID }) {
            return app
        }
        if let path = shortcut.path {
            return running.first(where: { $0.bundleURL?.path == path })
        }
        return nil
    }

    private static func url(for shortcut: BarShortcut) -> URL? {
        if let bundleID = shortcut.bundleID, !bundleID.isEmpty,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return url
        }
        if let path = shortcut.path { return URL(fileURLWithPath: path) }
        return nil
    }
}

/// Lets Settings and the bar's right-click menu add an app from disk.
@MainActor
enum ShortcutAppPicker {
    /// Presents the standard app chooser and returns the chosen `.app` bundles.
    static func chooseApps() -> [URL] {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.title = "Add App Shortcut"
        panel.message = "Choose one or more apps to pin to the bar's shortcut strip."
        panel.prompt = "Add"
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        return panel.runModal() == .OK ? panel.urls : []
    }

    /// Builds an app shortcut from a chosen bundle, or nil when it isn't an app.
    static func shortcut(for url: URL) -> BarShortcut? {
        guard let bundle = Bundle(url: url) else { return nil }
        let info = bundle.localizedInfoDictionary ?? bundle.infoDictionary
        let name = (info?["CFBundleDisplayName"] as? String)
            ?? (info?["CFBundleName"] as? String)
            ?? FileManager.default.displayName(atPath: url.path)
        let bundleID = bundle.bundleIdentifier
        return BarShortcut(
            kind: .app,
            bundleID: bundleID,
            name: name.replacingOccurrences(of: ".app", with: ""),
            path: bundleID == nil ? url.path : nil
        )
    }
}
