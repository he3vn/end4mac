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
    }

    private typealias GetInfo = @convention(c) (DispatchQueue, @escaping @convention(block) (CFDictionary?) -> Void) -> Void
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

    private static let queue = DispatchQueue(label: "com.end4mac.nowplaying", qos: .utility)

    // MRMediaRemoteCommand values
    private static let commandPlay: Int = 0
    private static let commandPause: Int = 1
    private static let commandTogglePlayPause: Int = 2
    private static let commandNext: Int = 4
    private static let commandPrevious: Int = 5
    private static let commandShuffle: Int = 6
    private static let commandRepeat: Int = 7

    static func playPause() { send(commandTogglePlayPause) }
    static func nextTrack() { send(commandNext) }
    static func previousTrack() { send(commandPrevious) }
    static func toggleShuffle() { send(commandShuffle) }
    static func toggleRepeat() { send(commandRepeat) }
    static func seek(to seconds: Double) { _ = setElapsedFunction?(max(0, seconds)) }

    private static func send(_ command: Int) {
        _ = sendCommandFunction?(command, nil)
    }

    static func fetchNowPlaying(completion: @escaping @MainActor @Sendable (NowPlayingInfo?) -> Void) {
        guard let getInfoFunction else {
            Task { @MainActor in completion(nil) }
            return
        }
        let box = CompletionBox(completion)
        getInfoFunction(queue) { dictionary in
            guard let dict = dictionary as? [String: Any] else {
                box.finish(nil)
                return
            }
            let title = (dict["kMRMediaRemoteNowPlayingInfoTitle"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !title.isEmpty else {
                box.finish(nil)
                return
            }
            let artist = (dict["kMRMediaRemoteNowPlayingInfoArtist"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let album = (dict["kMRMediaRemoteNowPlayingInfoAlbum"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let rate = (dict["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? NSNumber)?.doubleValue ?? 0
            let elapsed = (dict["kMRMediaRemoteNowPlayingInfoElapsedTime"] as? NSNumber)?.doubleValue ?? 0
            let duration = (dict["kMRMediaRemoteNowPlayingInfoDuration"] as? NSNumber)?.doubleValue ?? 0
            var artwork = dict["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data
            if let data = artwork, data.count > 12_000_000 { artwork = nil }
            box.finish(NowPlayingInfo(
                title: title,
                artist: artist.isEmpty ? album : artist,
                album: album,
                isPlaying: rate > 0.001,
                appName: "",
                elapsed: max(0, elapsed),
                duration: max(0, duration),
                artworkData: artwork
            ))
        }
        // MediaRemote occasionally never answers (no player / daemon restart).
        queue.asyncAfter(deadline: .now() + 1.2) {
            box.finish(nil)
        }
    }

    private final class CompletionBox: @unchecked Sendable {
        private let lock = NSLock()
        private var claimed = false
        private let completion: @MainActor @Sendable (NowPlayingInfo?) -> Void

        init(_ completion: @escaping @MainActor @Sendable (NowPlayingInfo?) -> Void) {
            self.completion = completion
        }

        func finish(_ info: NowPlayingInfo?) {
            lock.lock()
            if claimed {
                lock.unlock()
                return
            }
            claimed = true
            lock.unlock()
            Task { @MainActor in
                completion(info)
            }
        }
    }
}
