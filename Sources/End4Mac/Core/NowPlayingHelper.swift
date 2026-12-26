import AppKit
import Foundation

/// Talks to MediaRemote through End4Mac's small helper library loaded into
/// `/usr/bin/perl` (see `Resources/NowPlaying/`). Since macOS 15.4 MediaRemote
/// only answers Apple's own binaries, so asking from inside End4Mac itself gets
/// an empty answer — no title, artist, position or artwork, even while Safari,
/// Search or Music plays. One persistent perl helper watches MediaRemote's
/// notifications and prints a JSON line on every change and once a second while
/// something plays; media commands go through the same helper in a short-lived
/// perl process, so play/pause, next/previous and ±15 s work for every player.
///
/// When the helper files aren't bundled, `scriptURL`/`libraryURL` are nil and
/// `start` returns false; End4Mac then falls back to calling MediaRemote
/// in-process plus CoreAudio's "is outputting sound" state.
@MainActor
final class NowPlayingHelper {
    static let shared = NowPlayingHelper()

    /// True once the helper has been launched successfully. While active it
    /// pushes updates, so the in-process timer poll stays out of the way.
    private(set) var isActive = false

    private var process: Process?
    private var scriptURL: URL?
    private var libraryURL: URL?
    private var onUpdate: (@MainActor @Sendable (NowPlayingController.NowPlayingInfo?) -> Void)?
    private var launchFailures = 0
    private var lastArtworkPath: String?
    private var lastArtworkData: Data?

    private init() {}

    // MARK: Locating the helper inside the app bundle (or next to a dev build)

    private static let scriptCandidates: [URL] = {
        var urls: [URL] = []
        if let resources = Bundle.main.resourceURL {
            urls.append(resources.appendingPathComponent("now-playing.pl"))
        }
        urls.append(Bundle.main.bundleURL.appendingPathComponent("now-playing.pl"))
        urls.append(Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/now-playing.pl"))
        urls.append(Bundle.main.bundleURL.appendingPathComponent("Resources/NowPlaying/now-playing.pl"))
        return urls
    }()

    private static let libraryCandidates: [URL] = {
        var urls: [URL] = []
        if let frameworks = Bundle.main.privateFrameworksURL {
            urls.append(frameworks.appendingPathComponent("libEnd4MacNowPlaying.dylib"))
        }
        urls.append(Bundle.main.bundleURL.appendingPathComponent("libEnd4MacNowPlaying.dylib"))
        urls.append(Bundle.main.bundleURL.appendingPathComponent("Contents/Frameworks/libEnd4MacNowPlaying.dylib"))
        urls.append(Bundle.main.bundleURL.appendingPathComponent("Resources/NowPlaying/libEnd4MacNowPlaying.dylib"))
        return urls
    }()

    private static func firstExisting(_ urls: [URL]) -> URL? {
        urls.first { FileManager.default.isExecutableFile(atPath: "/usr/bin/perl") && FileManager.default.fileExists(atPath: $0.path) }
    }

    // MARK: Lifecycle

    /// Starts the persistent watch helper. Returns false when the bundled
    /// helper or perl is unavailable, so the caller keeps its old path.
    @discardableResult
    func start(onUpdate: @escaping @MainActor @Sendable (NowPlayingController.NowPlayingInfo?) -> Void) -> Bool {
        guard let script = Self.firstExisting(Self.scriptCandidates),
              let library = Self.firstExisting(Self.libraryCandidates) else { return false }
        scriptURL = script
        libraryURL = library
        self.onUpdate = onUpdate
        isActive = launch()
        return isActive
    }

    /// Called from the regular stats tick: brings the helper back if it died
    /// unexpectedly (no extra timer), and gives up after a few failures so the
    /// in-process fallback can take over.
    func ensureRunning() {
        guard isActive, process?.isRunning != true else { return }
        guard launchFailures < 3 else {
            isActive = false
            return
        }
        launchFailures += 1
        if !launch() {
            isActive = false
        }
    }

    private func launch() -> Bool {
        guard let scriptURL, let libraryURL else { return false }
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        helper.arguments = [scriptURL.path, libraryURL.path, "watch"]
        let pipe = Pipe()
        helper.standardOutput = pipe
        helper.standardInput = FileHandle.nullDevice
        helper.standardError = FileHandle.nullDevice
        do {
            try helper.run()
        } catch {
            return false
        }
        process = helper
        lastArtworkPath = nil
        lastArtworkData = nil

        let handle = pipe.fileHandleForReading
        Task { @MainActor [weak self] in
            do {
                for try await line in handle.bytes.lines {
                    guard let self else { break }
                    self.consume(line)
                }
            } catch {
                // The helper exited; ensureRunning() decides whether to relaunch.
            }
        }
        return true
    }

    // MARK: Reading the helper's lines

    private func consume(_ line: String) {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }

        let title = (object["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = (object["artist"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let album = (object["album"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let playing = object["playing"] as? Bool ?? false
        let displayID = object["app"] as? String ?? ""
        let pid = (object["pid"] as? NSNumber)?.int32Value ?? 0
        let elapsed = (object["elapsed"] as? NSNumber)?.doubleValue ?? 0
        let duration = (object["duration"] as? NSNumber)?.doubleValue ?? 0

        // Artwork arrives as a file path so each second's line stays tiny; the
        // image is read only when the path changes.
        let artworkPath = object["artwork"] as? String
        if let artworkPath {
            if artworkPath != lastArtworkPath {
                lastArtworkPath = artworkPath
                let imageData = try? Data(contentsOf: URL(fileURLWithPath: artworkPath))
                lastArtworkData = (imageData?.count ?? 0) <= 12_000_000 ? imageData : nil
            }
        } else {
            lastArtworkPath = nil
            lastArtworkData = nil
        }

        guard !title.isEmpty else {
            onUpdate?(nil)
            return
        }

        let identity = Self.appIdentity(displayID: displayID, pid: pid)
        onUpdate?(NowPlayingController.NowPlayingInfo(
            title: title,
            artist: artist.isEmpty ? album : artist,
            album: album,
            isPlaying: playing,
            appName: identity.name,
            elapsed: max(0, elapsed),
            duration: max(0, duration),
            artworkData: lastArtworkData,
            bundleID: identity.bundleID
        ))
    }

    /// Which app is really playing. MediaRemote often names WebKit's GPU
    /// service (`com.apple.WebKit.GPU`) for Safari/Search tab audio, or a
    /// Chromium/Electron helper for other apps; those processes are attributed
    /// to the regular app responsible for them, like the Sound mixer does.
    private static func appIdentity(displayID: String, pid: Int32) -> (name: String, bundleID: String) {
        if pid > 0 {
            if let owner = AudioMixer.owningApp(for: pid_t(pid)) {
                return (owner.localizedName ?? displayID, owner.bundleIdentifier ?? "")
            }
            if let app = NSRunningApplication(processIdentifier: pid_t(pid)) {
                let bundleID = app.bundleIdentifier ?? displayID
                if !bundleID.isEmpty, !bundleID.hasPrefix("com.apple.WebKit.") {
                    return (app.localizedName ?? displayID, bundleID)
                }
            }
        }
        if !displayID.isEmpty {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: displayID),
               let bundle = Bundle(url: url) {
                let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? displayID
                return (name, displayID)
            }
            return (displayID, displayID)
        }
        return ("", "")
    }

    // MARK: Sending commands

    /// Runs the helper's `send` mode in a short-lived perl process. Its result
    /// shows up as a fresh line from the watch helper.
    func send(_ command: String, seconds: Double? = nil) {
        guard let scriptURL, let libraryURL else { return }
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        var arguments = [scriptURL.path, libraryURL.path, "send", command]
        if let seconds { arguments.append(String(seconds)) }
        helper.arguments = arguments
        helper.standardInput = FileHandle.nullDevice
        helper.standardOutput = FileHandle.nullDevice
        helper.standardError = FileHandle.nullDevice
        helper.terminationHandler = { _ in }
        try? helper.run()
    }
}
