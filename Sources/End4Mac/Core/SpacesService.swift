import AppKit
import Foundation

/// Reads and switches macOS Spaces (Desktops) using the same SkyLight calls
/// Mission Control uses. Symbols are resolved dynamically so the app still runs
/// if a future macOS build changes them.
@MainActor
@Observable
final class SpacesService {
    static let shared = SpacesService()

    private(set) var spaceCount: Int = 1
    private(set) var activeIndex: Int = 1

    private var displayIdentifier: String = ""
    private var spaceIDs: [UInt64] = []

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
        if let h, let byWindow = dlsym(h, "SLSCopySpacesForWindows") ?? dlsym(h, "CGSCopySpacesForWindows") {
            copySpacesForWindows = unsafeBitCast(byWindow, to: CopySpacesForWindows.self)
        } else {
            copySpacesForWindows = nil
        }
        if let h,
           let main = dlsym(h, "CGSMainConnectionID"),
           let copy = dlsym(h, "CGSCopyManagedDisplaySpaces"),
           let active = dlsym(h, "CGSGetActiveSpace"),
           let set = dlsym(h, "CGSManagedDisplaySetCurrentSpace") {
            mainConnection = unsafeBitCast(main, to: MainConnection.self)
            copySpaces = unsafeBitCast(copy, to: CopySpaces.self)
            getActiveSpace = unsafeBitCast(active, to: GetActiveSpace.self)
            setCurrentSpace = unsafeBitCast(set, to: SetCurrentSpace.self)
        } else {
            mainConnection = nil
            copySpaces = nil
            getActiveSpace = nil
            setCurrentSpace = nil
        }
        refresh()
    }

    func refresh() {
        guard let mainConnection, let copySpaces, let getActiveSpace else { return }
        let conn = mainConnection()
        let activeID = getActiveSpace(conn)
        guard let displays = copySpaces(conn)?.takeRetainedValue() as? [[String: Any]], !displays.isEmpty else { return }

        let display = displays.first(where: { display in
            let current = display["Current Space"] as? [String: Any]
            return (current?["ManagedSpaceID"] as? NSNumber)?.uint64Value == activeID
        }) ?? displays[0]

        let ids: [UInt64] = (display["Spaces"] as? [[String: Any]] ?? []).compactMap { space in
            if let number = space["ManagedSpaceID"] as? NSNumber { return number.uint64Value }
            if let number = space["id64"] as? NSNumber { return number.uint64Value }
            return nil
        }
        guard !ids.isEmpty else { return }

        displayIdentifier = display["Display Identifier"] as? String ?? ""
        spaceIDs = ids
        spaceCount = ids.count
        activeIndex = (ids.firstIndex(of: activeID).map { $0 + 1 }) ?? 1
    }

    func switchTo(index: Int) {
        guard index >= 1, index <= spaceIDs.count,
              let mainConnection, let setCurrentSpace, !displayIdentifier.isEmpty else { return }
        let conn = mainConnection()
        setCurrentSpace(conn, displayIdentifier as CFString, spaceIDs[index - 1])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.refresh()
        }
    }

    /// Switches to the Desktop (Space) that holds a normal window of `pid` —
    /// used when a bar shortcut's app lives on another Space. Returns true when
    /// such a Desktop was found; does nothing if it is already the active one.
    @discardableResult
    func switchToWorkspace(holdingWindowsOf pid: pid_t) -> Bool {
        refresh()
        guard spaceCount > 1, let mainConnection, let copySpacesForWindows else { return false }
        let conn = mainConnection()
        let live = Set(spaceIDs)
        let windows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for window in windows {
            guard let owner = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, owner == pid,
                  let layer = (window[kCGWindowLayer as String] as? NSNumber)?.intValue, layer == 0,
                  let number = (window[kCGWindowNumber as String] as? NSNumber)?.intValue else { continue }
            let spaces = (copySpacesForWindows(conn, 7, [number] as CFArray)?.takeRetainedValue() as? [UInt64]) ?? []
            if let match = spaces.first(where: { live.contains($0) }), let index = spaceIDs.firstIndex(of: match) {
                if index + 1 == activeIndex { return true }
                switchTo(index: index + 1)
                return true
            }
        }
        return false
    }
}
