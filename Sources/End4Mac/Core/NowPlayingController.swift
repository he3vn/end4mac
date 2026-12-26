import AppKit
import Foundation

/// Reads now-playing metadata and sends media commands through macOS
/// MediaRemote (resolved with `dlsym`, no private headers or helper binaries).
/// This works with Music, Spotify, browsers and most other players.
enum NowPlayingController {
    struct NowPlayingInfo: Sendable {
        var title: String
        var artist: String
        var album: String
        var isPlaying: Bool
        var appName: String
        var elapsed: Double
        var duration: Double
        var artworkData: Data?
        /// The regular app that owns the sound (Safari for its WebKit helper).
        var bundleID: String = ""
    }

    private typealias GetInfo = @convention(c) (DispatchQueue, @escaping @convention(block) (CFDictionary?) -> Void) -> Void
    private typealias GetAppCall = @convention(c) (DispatchQueue, @escaping @convention(block) (CFString?) -> Void) -> Void
    private typealias GetPlayingCall = @convention(c) (DispatchQueue, @escaping @convention(block) (Bool) -> Void) -> Void
    private typealias GetPIDCall = @convention(c) (DispatchQueue, @escaping @convention(block) (Int32) -> Void) -> Void
    private typealias RegisterNotifications = @convention(c) (DispatchQueue) -> Void
    private typealias SendCommand = @convention(c) (Int, CFDictionary?) -> Void
    private typealias SetElapsed = @convention(c) (Double) -> Void

    nonisolated(unsafe) private static let mediaRemote: UnsafeMutableRawPointer? = dlopen(
        "/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW
    )
    private static let getInfoFunction: GetInfo? = {
        guard let handle = mediaRemote, let symbol = dlsym(handle, "MRMediaRemoteGetNowPlayingInfo") else { return nil }
        return unsafeBitCast(symbol, to: GetInfo.self)
    }()
    private static let sendCommandFunction: SendCommand? = {
        guard let handle = mediaRemote, let symbol = dlsym(handle, "MRMediaRemoteSendCommand") else { return nil }
        return unsafeBitCast(symbol, to: SendCommand.self)
    }()

    private static let setElapsedFunction: SetElapsed? = {
        guard let handle = mediaRemote, let symbol = dlsym(handle, "MRMediaRemoteSetElapsedTime") else { return nil }
        return unsafeBitCast(symbol, to: SetElapsed.self)
    }()

    private static let getAppFunction: GetAppCall? = {
        guard let handle = mediaRemote, let symbol = dlsym(handle, "MRMediaRemoteGetNowPlayingApplicationDisplayID") else { return nil }
        return unsafeBitCast(symbol, to: GetAppCall.self)
    }()

    private static let getIsPlayingFunction: GetPlayingCall? = {
        guard let handle = mediaRemote, let symbol = dlsym(handle, "MRMediaRemoteGetNowPlayingApplicationIsPlaying") else { return nil }
        return unsafeBitCast(symbol, to: GetPlayingCall.self)
    }()

    private static let getPIDFunction: GetPIDCall? = {
        guard let handle = mediaRemote, let symbol = dlsym(handle, "MRMediaRemoteGetNowPlayingApplicationPID") else { return nil }
        return unsafeBitCast(symbol, to: GetPIDCall.self)
    }()

    private static let registerNotificationsFunction: RegisterNotifications? = {
        guard let handle = mediaRemote, let symbol = dlsym(handle, "MRMediaRemoteRegisterForNowPlayingNotifications") else { return nil }
        return unsafeBitCast(symbol, to: RegisterNotifications.self)
    }()

    private static let queue = DispatchQueue(label: "com.end4mac.nowplaying", qos: .utility)
    /// MediaRemote only keeps its now-playing state fresh after an app registers for its notifications.
    nonisolated(unsafe) private static var didRegister = false

    private static func registerIfNeeded() {
        guard !didRegister, let registerNotificationsFunction else { return }
        didRegister = true
        registerNotificationsFunction(queue)
    }

    // MRMediaRemoteCommand values
    private static let commandPlay: Int = 0
    private static let commandPause: Int = 1
    private static let commandTogglePlayPause: Int = 2
    private static let commandNext: Int = 4
    private static let commandPrevious: Int = 5
    private static let commandShuffle: Int = 6
    private static let commandRepeat: Int = 7

    // Commands go through the perl helper when it's active: MediaRemote only
    // takes commands from Apple-signed processes on macOS 15.4 and later.
    @MainActor
    static func playPause() {
        if NowPlayingHelper.shared.isActive { NowPlayingHelper.shared.send("togglePlayPause"); return }
        send(commandTogglePlayPause)
    }

    @MainActor
    static func nextTrack() {
        if NowPlayingHelper.shared.isActive { NowPlayingHelper.shared.send("nextTrack"); return }
        send(commandNext)
    }

    @MainActor
    static func previousTrack() {
        if NowPlayingHelper.shared.isActive { NowPlayingHelper.shared.send("previousTrack"); return }
        send(commandPrevious)
    }

    @MainActor
    static func toggleShuffle() {
        if NowPlayingHelper.shared.isActive { return }
        send(commandShuffle)
    }

    @MainActor
    static func toggleRepeat() {
        if NowPlayingHelper.shared.isActive { return }
        send(commandRepeat)
    }

    @MainActor
    static func seek(to seconds: Double) {
        if NowPlayingHelper.shared.isActive { NowPlayingHelper.shared.send("seek", seconds: max(0, seconds)); return }
        _ = setElapsedFunction?(max(0, seconds))
    }

    private static func send(_ command: Int) {
        _ = sendCommandFunction?(command, nil)
    }

    static func fetchNowPlaying(completion: @escaping @MainActor @Sendable (NowPlayingInfo?) -> Void) {
        guard let getInfoFunction else {
            Task { @MainActor in completion(nil) }
            return
        }
        registerIfNeeded()
        let box = CompletionBox(completion)
        // Ask all four questions MediaRemote can answer: the track's metadata,
        // which app is now playing, whether it's playing, and its PID. Safari
        // (and WebKit apps) sometimes play tab audio without publishing title or
        // artist, so the app and playing answers let us still show what plays.
        getInfoFunction(queue) { dictionary in
            box.setInfo(dictionary as? [String: Any])
        }
        if let getAppFunction {
            getAppFunction(queue) { value in box.setDisplayID(value as? String) }
        } else {
            box.setDisplayID(nil)
        }
        if let getIsPlayingFunction {
            getIsPlayingFunction(queue) { playing in box.setPlaying(playing) }
        } else {
            box.setPlaying(nil)
        }
        if let getPIDFunction {
            getPIDFunction(queue) { pid in box.setPID(pid) }
        }
        // MediaRemote occasionally never answers (no player / daemon restart).
        queue.asyncAfter(deadline: .now() + 1.1) {
            box.finish()
        }
    }

    /// Collects MediaRemote's separate answers and finishes once the essential
    /// ones are in (or the timeout fires), building the now-playing info.
    private final class CompletionBox: @unchecked Sendable {
        private let lock = NSLock()
        private var finished = false
        private var infoAnswered = false
        private var info: [String: Any]?
        private var appAnswered = false
        private var displayID: String?
        private var playingAnswered = false
        private var playing: Bool?
        private var pid: Int32?
        private let completion: @MainActor @Sendable (NowPlayingInfo?) -> Void

        init(_ completion: @escaping @MainActor @Sendable (NowPlayingInfo?) -> Void) {
            self.completion = completion
        }

        func setInfo(_ dictionary: [String: Any]?) {
            lock.lock()
            info = dictionary
            infoAnswered = true
            let ready = appAnswered && playingAnswered
            lock.unlock()
            if ready { finish() }
        }

        func setDisplayID(_ value: String?) {
            lock.lock()
            displayID = value
            appAnswered = true
            let ready = infoAnswered && playingAnswered
            lock.unlock()
            if ready { finish() }
        }

        func setPlaying(_ value: Bool?) {
            lock.lock()
            playing = value
            playingAnswered = true
            let ready = infoAnswered && appAnswered
            lock.unlock()
            if ready { finish() }
        }

        func setPID(_ value: Int32) {
            lock.lock()
            pid = value
            lock.unlock()
        }

        /// Releases the result once; later calls (timeout, duplicate answers) do nothing.
        func finish() {
            lock.lock()
            if finished {
                lock.unlock()
                return
            }
            finished = true
            let snapshot = (info, displayID, playing, pid)
            lock.unlock()
            let result = Self.makeInfo(info: snapshot.0, displayID: snapshot.1, playing: snapshot.2, pid: snapshot.3)
            Task { @MainActor in
                completion(result)
            }
        }

        private static func makeInfo(info: [String: Any]?, displayID: String?, playing: Bool?, pid: Int32?) -> NowPlayingInfo? {
            let dict = info ?? [:]
            func clean(_ key: String) -> String {
                (dict[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            }
            let title = clean("kMRMediaRemoteNowPlayingInfoTitle")
            let artist = clean("kMRMediaRemoteNowPlayingInfoArtist")
            let album = clean("kMRMediaRemoteNowPlayingInfoAlbum")
            let rate = (dict["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? NSNumber)?.doubleValue ?? 0
            let elapsed = (dict["kMRMediaRemoteNowPlayingInfoElapsedTime"] as? NSNumber)?.doubleValue ?? 0
            let duration = (dict["kMRMediaRemoteNowPlayingInfoDuration"] as? NSNumber)?.doubleValue ?? 0
            var artwork = dict["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data
            if let data = artwork, data.count > 12_000_000 { artwork = nil }

            // Which app is playing: the bundle's display name via its PID when
            // possible (helpers attributed to the app responsible for them),
            // otherwise whatever MediaRemote reports.
            var appName = ""
            var appBundle = ""
            if let pid, pid > 0 {
                if let owner = AudioMixer.owningApp(for: pid_t(pid)) {
                    appName = owner.localizedName ?? ""
                    appBundle = owner.bundleIdentifier ?? ""
                } else if let app = NSRunningApplication(processIdentifier: pid_t(pid)) {
                    appName = app.localizedName ?? ""
                    appBundle = app.bundleIdentifier ?? ""
                }
            }
            if appName.isEmpty, let displayID, !displayID.isEmpty {
                if let app = NSWorkspace.shared.runningApplications.first(where: {
                    $0.bundleIdentifier == displayID || $0.localizedName == displayID
                }) {
                    appName = app.localizedName ?? displayID
                    appBundle = app.bundleIdentifier ?? ""
                } else {
                    appName = displayID
                }
            }

            let isPlaying = playing ?? (rate > 0.001)

            if title.isEmpty {
                // Safari and other WebKit apps can play tab audio without giving
                // MediaRemote a title or artist. If macOS still says an app is
                // playing, show the app instead of "No media".
                guard isPlaying, !appName.isEmpty else { return nil }
                return NowPlayingInfo(
                    title: appName,
                    artist: "Audio playing in \(appName)",
                    album: "",
                    isPlaying: true,
                    appName: appName,
                    elapsed: 0,
                    duration: 0,
                    artworkData: artwork,
                    bundleID: appBundle
                )
            }

            return NowPlayingInfo(
                title: title,
                artist: artist.isEmpty ? album : artist,
                album: album,
                isPlaying: isPlaying,
                appName: appName,
                elapsed: max(0, elapsed),
                duration: max(0, duration),
                artworkData: artwork,
                bundleID: appBundle
            )
        }
    }
}
