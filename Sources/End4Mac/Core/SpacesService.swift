import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

/// Reads and switches macOS Spaces (Desktops) using the same SkyLight calls
/// Mission Control uses. Symbols are resolved dynamically so the app still runs
/// if a future macOS build changes them.
///
/// Every user Desktop of the active display is a numbered *workspace* (1…N):
/// the bar shows the active one, the Workspaces popup lists them with the apps
/// that live on each, and clicking one switches Space right away.
@MainActor
@Observable
final class SpacesService {
    static let shared = SpacesService()

    /// An app that owns at least one window on a workspace.
    struct WorkspaceApp: Identifiable, Equatable, Sendable {
        let bundleID: String
        let name: String
        var id: String { bundleID }
    }

    /// A normal window on a workspace.
    struct WorkspaceWindow: Identifiable, Equatable, Sendable {
        let id: Int
        let title: String
        let app: WorkspaceApp
    }

    /// One numbered Desktop (Space) and what is open on it.
    struct Workspace: Identifiable, Equatable, Sendable {
        let id: UInt64
        /// 1-based number, left to right in Mission Control.
        let number: Int
        var isActive: Bool
        var windows: [WorkspaceWindow] = []

        var name: String { "Workspace \(number)" }

        /// One entry per app that has a window on this workspace, sorted by name.
        var apps: [WorkspaceApp] {
            var seen = Set<String>()
            var result: [WorkspaceApp] = []
            for window in windows where seen.insert(window.app.bundleID).inserted {
                result.append(window.app)
            }
            return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    private(set) var workspaces: [Workspace] = []
    private(set) var activeIndex: Int = 1
    /// The display whose Desktops are being listed (the one with the active Space).
    private(set) var displayName: String = ""

    var spaceCount: Int { max(workspaces.count, 1) }
    var activeWorkspace: Workspace? {
        workspaces.first(where: \.isActive) ?? workspaces.first
    }

    /// True when macOS gave us at least one user Desktop.
    var isAvailable: Bool { !workspaces.isEmpty }

    private var displayIdentifier: String = ""
    private var spaceIDs: [UInt64] = []
    private var windowsBySpace: [UInt64: [WorkspaceWindow]] = [:]
    private var detailsLoaded = false

    private typealias MainConnection = @convention(c) () -> UInt32
    private typealias CopySpaces = @convention(c) (UInt32) -> Unmanaged<CFArray>?
    private typealias GetActiveSpace = @convention(c) (UInt32) -> UInt64
    private typealias SetCurrentSpace = @convention(c) (UInt32, CFString, UInt64) -> Void
    private typealias CopySpacesForWindows = @convention(c) (UInt32, Int, CFArray) -> Unmanaged<CFArray>?

    private let handle: UnsafeMutableRawPointer?
    private let mainConnection: MainConnection?
    private let copySpaces: CopySpaces?
    private let getActiveSpace: GetActiveSpace?
    private let setCurrentSpace: SetCurrentSpace?
    private let copySpacesForWindows: CopySpacesForWindows?

    private init() {
        let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
        handle = h
        func symbol<T>(_ name: String, as type: T.Type) -> T? {
            guard let h, let pointer = dlsym(h, name) else { return nil }
            return unsafeBitCast(pointer, to: T.self)
        }
        mainConnection = symbol("CGSMainConnectionID", as: MainConnection.self)
            ?? symbol("SLSMainConnectionID", as: MainConnection.self)
        copySpaces = symbol("CGSCopyManagedDisplaySpaces", as: CopySpaces.self)
            ?? symbol("SLSCopyManagedDisplaySpaces", as: CopySpaces.self)
        getActiveSpace = symbol("CGSGetActiveSpace", as: GetActiveSpace.self)
            ?? symbol("SLSGetActiveSpace", as: GetActiveSpace.self)
        setCurrentSpace = symbol("CGSManagedDisplaySetCurrentSpace", as: SetCurrentSpace.self)
            ?? symbol("SLSManagedDisplaySetCurrentSpace", as: SetCurrentSpace.self)
        copySpacesForWindows = symbol("SLSCopySpacesForWindows", as: CopySpacesForWindows.self)
            ?? symbol("CGSCopySpacesForWindows", as: CopySpacesForWindows.self)
        refresh()
        if detailsLoaded == false { refreshDetails() }
    }

    // MARK: - Reading Spaces

    /// Cheap refresh: the numbered Desktops, which one is active, and their
    /// cached windows. Called by the bar's timer and on Space changes.
    func refresh() {
        guard let mainConnection, let copySpaces, let getActiveSpace else {
            if workspaces.isEmpty { fallbackSingleWorkspace() }
            return
        }
        let conn = mainConnection()
        let activeID = getActiveSpace(conn)
        guard let displays = copySpaces(conn)?.takeRetainedValue() as? [[String: Any]], !displays.isEmpty else {
            if workspaces.isEmpty { fallbackSingleWorkspace() }
            return
        }

        let display = displays.first(where: { display in
            let current = display["Current Space"] as? [String: Any]
            return (current?["ManagedSpaceID"] as? NSNumber)?.uint64Value == activeID
        }) ?? displays[0]

        let rawSpaces = display["Spaces"] as? [[String: Any]] ?? []
        // Type 0 is a normal Desktop. Full-screen apps live in their own
        // non-desktop Spaces and are not listed as separate workspaces.
        let ids: [UInt64] = rawSpaces.compactMap { space in
            let type = (space["type"] as? NSNumber)?.intValue ?? 0
            guard type == 0 else { return nil }
            if let number = space["ManagedSpaceID"] as? NSNumber { return number.uint64Value }
            if let number = space["id64"] as? NSNumber { return number.uint64Value }
            return nil
        }
        guard !ids.isEmpty else {
            fallbackSingleWorkspace()
            return
        }

        let newDisplayIdentifier = display["Display Identifier"] as? String ?? ""
        let identifierChanged = newDisplayIdentifier != displayIdentifier
        displayIdentifier = newDisplayIdentifier
        spaceIDs = ids
        displayName = displayDisplayName(display)

        // Drop cached windows for Spaces that no longer exist.
        let live = Set(ids)
        windowsBySpace = windowsBySpace.filter { live.contains($0.key) }
        if identifierChanged { windowsBySpace = [:] }

        let activePosition = ids.firstIndex(of: activeID).map { $0 + 1 } ?? 1
        activeIndex = min(max(activePosition, 1), ids.count)
        workspaces = ids.enumerated().map { index, id in
            Workspace(
                id: id,
                number: index + 1,
                isActive: id == activeID,
                windows: windowsBySpace[id] ?? []
            )
        }
        if identifierChanged { detailsLoaded = false }
    }

    /// Full refresh: Spaces plus every normal window and the app that owns it,
    /// so the Workspaces popup can show what lives on each Desktop.
    func refreshDetails() {
        refresh()
        guard let mainConnection, let copySpacesForWindows, !spaceIDs.isEmpty else { return }
        let conn = mainConnection()
        let liveSpaces = Set(spaceIDs)

        var appsByPID: [Int32: WorkspaceApp] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let bundleID = app.bundleIdentifier else { continue }
            appsByPID[app.processIdentifier] = WorkspaceApp(
                bundleID: bundleID,
                name: app.localizedName ?? bundleID
            )
        }

        let info = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var bySpace: [UInt64: [WorkspaceWindow]] = [:]
        for window in info {
            guard let layer = (window[kCGWindowLayer as String] as? NSNumber)?.intValue, layer == 0,
                  let pid = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let app = appsByPID[pid],
                  let number = (window[kCGWindowNumber as String] as? NSNumber)?.intValue else { continue }
            let windowSpaces = (copySpacesForWindows(conn, 7, [number] as CFArray)?.takeRetainedValue() as? [UInt64]) ?? []
            let title = ((window[kCGWindowName as String] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let entry = WorkspaceWindow(id: number, title: title.isEmpty ? app.name : title, app: app)
            for space in windowSpaces where liveSpaces.contains(space) {
                bySpace[space, default: []].append(entry)
            }
        }
        for key in bySpace.keys {
            bySpace[key]?.sort {
                let order = $0.app.name.localizedStandardCompare($1.app.name)
                if order != .orderedSame { return order == .orderedAscending }
                return $0.id < $1.id
            }
        }
        windowsBySpace = bySpace
        detailsLoaded = true
        // Rebuild with the new windows while keeping the same numbering.
        workspaces = workspaces.map { workspace in
            var updated = workspace
            updated.windows = bySpace[workspace.id] ?? []
            return updated
        }
    }

    /// Called when the popup closes so the next cheap refresh does not keep
    /// carrying stale window lists around.
    func trimDetails() {
        guard detailsLoaded else { return }
        windowsBySpace = [:]
        detailsLoaded = false
        workspaces = workspaces.map { workspace in
            var updated = workspace
            updated.windows = []
            return updated
        }
    }

    private func fallbackSingleWorkspace() {
        if workspaces.isEmpty {
            workspaces = [Workspace(id: 0, number: 1, isActive: true, windows: [])]
        }
        spaceIDs = []
        activeIndex = 1
    }

    private func displayDisplayName(_ display: [String: Any]) -> String {
        if let name = display["Display Name"] as? String, !name.isEmpty { return name }
        if let identifier = display["Display Identifier"] as? String {
            if identifier == "Main" { return "Main Display" }
            if let screen = NSScreen.main { return screen.localizedName }
        }
        return NSScreen.main?.localizedName ?? "Display"
    }

    // MARK: - Switching Spaces

    /// Switches to the workspace numbered `number` (1-based).
    ///
    /// Tries macOS's own SkyLight call first (no permission prompt, instant),
    /// then — if the Space did not change — the user's "Switch to Desktop N"
    /// keyboard shortcut, and finally opens Mission Control so the Desktop can
    /// still be picked with one click. Returns false only when the number does
    /// not exist.
    @discardableResult
    func switchTo(index: Int) -> Bool {
        refresh()
        guard workspaces.indices.contains(index - 1) else { return false }
        let target = workspaces[index - 1]
        guard !target.isActive else { return true }

        if let mainConnection, let setCurrentSpace, !displayIdentifier.isEmpty, target.id != 0 {
            setCurrentSpace(mainConnection(), displayIdentifier as CFString, target.id)
        } else {
            // Without the SkyLight call there is nothing to wait for.
            if sendDesktopShortcut(number: target.number) { return true }
            QuickSystem.shared.openMissionControl()
            return true
        }

        // Verify the switch a moment later; if macOS ignored the direct call,
        // fall back to the keyboard shortcut, then to Mission Control.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { [weak self] in
            guard let self else { return }
            self.refresh()
            let current = self.workspaces.first(where: \.isActive)?.id
            guard current != target.id else { return }
            if !self.sendDesktopShortcut(number: target.number) {
                QuickSystem.shared.openMissionControl()
            }
        }
        return true
    }

    /// Cycles to the next (+1) or previous (-1) workspace, wrapping around.
    func step(_ delta: Int) {
        refresh()
        guard workspaces.count > 1 else { return }
        let current = workspaces.first(where: \.isActive)?.number ?? activeIndex
        let count = workspaces.count
        let next = ((current - 1 + delta) % count + count) % count + 1
        _ = switchTo(index: next)
    }

    /// The user's configured "Switch to Desktop N" shortcut (System Settings →
    /// Keyboard → Keyboard Shortcuts → Mission Control). Returns false when the
    /// shortcut is off or End4Mac may not post key events.
    @discardableResult
    private func sendDesktopShortcut(number: Int) -> Bool {
        guard number >= 1, number <= 16, AXIsProcessTrusted() else { return false }
        guard let hotKeys = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys"),
              let hotKey = hotKeys[String(117 + number)] as? [String: Any],
              hotKey["enabled"] as? Bool == true,
              let parameters = (hotKey["value"] as? [String: Any])?["parameters"] as? [Int],
              parameters.count == 3,
              let key = CGKeyCode(exactly: parameters[1]),
              key != CGKeyCode.max,
              let modifiers = UInt64(exactly: parameters[2]) else { return false }

        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false) else { return false }
        down.flags = CGEventFlags(rawValue: modifiers)
        up.flags = CGEventFlags(rawValue: modifiers)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }
}
