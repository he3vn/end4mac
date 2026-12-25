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

    private let handle: UnsafeMutableRawPointer?
    private let mainConnection: MainConnection?
    private let copySpaces: CopySpaces?
    private let getActiveSpace: GetActiveSpace?
    private let setCurrentSpace: SetCurrentSpace?

    private init() {
        let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
        handle = h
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
}
