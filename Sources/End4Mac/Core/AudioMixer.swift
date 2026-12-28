import AppKit
import CoreAudio
import Darwin
import Foundation

// Per-app audio mixer for the Sound popup's Apps card, adapted from StableBar's
// AudioMixer/AppAudioTap/MixerState (MIT License, Copyright (c) 2026 Sebastien
// Graf and Steve Mendes Reis), trimmed to volume, boost, mute and output.
//
// Each app is captured with a CoreAudio process tap, its processes are muted
// at the source and its sound is played back on the chosen output at the app's
// own gain, so every app gets an independent volume without a kernel driver.

// MARK: - State

struct MixerState: Equatable {
    /// A process that talks to CoreAudio.
    struct Client: Equatable, Sendable {
        let object: UInt32
        let bundleID: String
        let name: String
        let playing: Bool
    }

    /// An app and the processes that play its sound, such as a browser and its helpers.
    struct App: Equatable, Sendable, Identifiable {
        let id: String
        let name: String
        let processes: [UInt32]
        let playing: Bool
        /// Whether it's a regular app (one with a Dock icon).
        let regular: Bool
    }

    struct Output: Equatable, Sendable {
        let uid: String
        let name: String
    }

    /// What the person chose for an app. The default plays as macOS does, without a tap.
    struct Setting: Codable, Equatable, Sendable {
        var volume = 1.0
        var muted = false
        /// The output device's UID, or nil for the default output.
        var output: String?
        /// Gain over the volume, from 1 to 3; the limiter keeps a boosted app from clipping.
        var boost = 1.0

        var isDefault: Bool { volume == 1 && !muted && output == nil && boost == 1 }
        /// Loudness follows the square of the volume, closer to how ears hear a slider.
        var gain: Double { muted ? 0 : volume * volume * boost }
    }

    enum Permission: Equatable, Sendable {
        case unknown, asking, allowed, denied
    }

    /// A tap running for an app: the processes it mutes at the source, the
    /// output device it plays them on, at what gain, and whether it plays now.
    struct Tap: Equatable, Sendable {
        let processes: [UInt32]
        let output: String
        let gain: Double
        let playing: Bool
    }

    enum Event: Equatable {
        case processesChanged([Client], apps: [String: String])
        case outputsChanged([Output], defaultOutput: String?)
        case permissionChecked(Permission)
        case permissionAnswered(allowed: Bool)
        case setVolume(String, Double)
        case setMuted(String, Bool)
        case setOutput(String, String?)
        case setBoost(String, Double)
        case requestPermission
        case tapFailed(String, Tap)
    }

    enum Effect: Equatable {
        case askPermission
        case save([String: Setting])
        case stopTap(String)
        case startTap(String, Tap)
        case setProcesses(String, [UInt32])
        case setGain(String, Double)
        case setPlaying(String, Bool)
    }

    private(set) var apps: [App] = []
    private(set) var outputs: [Output] = []
    private(set) var defaultOutput: String?
    /// The apps whose choice isn't the default, by ID.
    private(set) var settings: [String: Setting]
    private(set) var permission = Permission.unknown
    private(set) var taps: [String: Tap] = [:]
    private var failed: [String: Tap] = [:]

    init(settings: [String: Setting] = [:]) {
        self.settings = settings
    }

    func setting(_ id: String) -> Setting { settings[id] ?? Setting() }

    /// The output the app plays on: the one chosen for it while it's connected, otherwise the default output.
    func output(of id: String) -> String? {
        setting(id).output.flatMap { uid in outputs.contains { $0.uid == uid } ? uid : nil } ?? defaultOutput
    }

    func fallsBack(_ id: String) -> Bool {
        settings[id]?.output.map { uid in !outputs.contains { $0.uid == uid } } ?? false
    }

    /// The apps the mixer lists: regular apps, those playing now, those with a
    /// choice of their own, and the apps the person pinned to the Sound popup.
    func shown(pinned: [MixerPinnedApp]) -> [App] {
        let pinnedIDs = Set(pinned.map(\.bundleID))
        var listed = apps.filter { $0.regular || $0.playing || settings[$0.id] != nil || pinnedIDs.contains($0.id) }
        let known = Set(listed.map(\.id))
        for app in pinned where !known.contains(app.bundleID) {
            listed.append(App(id: app.bundleID, name: app.name, processes: [], playing: false, regular: true))
        }
        return listed.sorted { ($0.name.localizedLowercase, $0.id) < ($1.name.localizedLowercase, $1.id) }
    }

    mutating func handle(_ event: Event) -> [Effect] {
        var effects: [Effect] = []
        switch event {
        case let .processesChanged(processes, running):
            apps = Self.apps(processes, running: running)
        case let .outputsChanged(outputs, defaultOutput):
            self.outputs = outputs
            self.defaultOutput = defaultOutput
        case let .permissionChecked(permission):
            if self.permission != .asking || permission != .unknown { self.permission = permission }
        case let .permissionAnswered(allowed):
            permission = allowed ? .allowed : .denied
        case let .setVolume(id, volume):
            effects = change(id) { $0.volume = min(max(volume, 0), 1) }
        case let .setMuted(id, muted):
            effects = change(id) { $0.muted = muted }
        case let .setOutput(id, output):
            effects = change(id) { $0.output = output }
        case let .setBoost(id, boost):
            effects = change(id) { $0.boost = min(max(boost, 1), AudioDSP.maximumBoost) }
        case .requestPermission:
            guard permission == .unknown else { break }
            permission = .asking
            effects = [.askPermission]
        case let .tapFailed(id, tap):
            guard let current = taps[id], current.processes == tap.processes, current.output == tap.output else { break }
            failed[id] = taps.removeValue(forKey: id)
            effects = [.stopTap(id)]
        }
        return effects + tapEffects()
    }

    /// The apps among `processes`. A process whose bundle ID extends a running
    /// regular app's counts as that app; any other is an app of its own.
    static func apps(_ processes: [Client], running: [String: String]) -> [App] {
        var found: [String: App] = [:]
        for process in processes {
            let id = running[process.bundleID] != nil ? process.bundleID
                : running.keys.filter { process.bundleID.hasPrefix($0 + ".") }.max { $0.count < $1.count } ?? process.bundleID
            let app = found[id]
            found[id] = App(id: id, name: running[id] ?? process.name, processes: (app?.processes ?? []) + [process.object],
                            playing: app?.playing == true || process.playing, regular: running[id] != nil)
        }
        return found.values.sorted { ($0.name.localizedLowercase, $0.id) < ($1.name.localizedLowercase, $1.id) }
    }

    /// Changes an app's choice and saves it, and asks for System Audio Recording the first time.
    private mutating func change(_ id: String, _ edit: (inout Setting) -> Void) -> [Effect] {
        guard permission != .denied else { return [] }
        var setting = setting(id)
        edit(&setting)
        settings[id] = setting.isDefault ? nil : setting
        guard permission == .unknown else { return [.save(settings)] }
        permission = .asking
        return [.save(settings), .askPermission]
    }

    /// Stops the taps no longer wanted, replaces those wanted on another output, and updates the rest.
    private mutating func tapEffects() -> [Effect] {
        let wanted = wantedTaps()
        var effects: [Effect] = []
        for id in taps.keys.sorted() where wanted[id] == nil {
            effects.append(.stopTap(id))
            taps[id] = nil
        }
        for (id, tap) in wanted.sorted(by: { $0.key < $1.key }) {
            if let running = taps[id], running.output == tap.output {
                if running.processes != tap.processes { effects.append(.setProcesses(id, tap.processes)) }
                if running.gain != tap.gain { effects.append(.setGain(id, tap.gain)) }
                if running.playing != tap.playing { effects.append(.setPlaying(id, tap.playing)) }
            } else {
                effects.append(.startTap(id, tap))
                failed[id] = nil
            }
            taps[id] = tap
        }
        return effects
    }

    private func wantedTaps() -> [String: Tap] {
        guard permission == .allowed, let defaultOutput else { return [:] }
        var wanted: [String: Tap] = [:]
        for app in apps {
            guard settings[app.id] != nil, !app.processes.isEmpty else { continue }
            let setting = setting(app.id)
            let output = output(of: app.id) ?? defaultOutput
            let tap = Tap(processes: app.processes, output: output, gain: setting.gain, playing: app.playing)
            if let failed = failed[app.id], failed.processes == tap.processes, failed.output == tap.output { continue }
            wanted[app.id] = tap
        }
        return wanted
    }
}

extension MixerState.Setting {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        volume = try values.decodeIfPresent(Double.self, forKey: .volume) ?? 1
        muted = try values.decodeIfPresent(Bool.self, forKey: .muted) ?? false
        output = try values.decodeIfPresent(String.self, forKey: .output)
        boost = try values.decodeIfPresent(Double.self, forKey: .boost) ?? 1
    }
}

/// An app's slider in the Sound details: up to `unity` it sets the volume, and
/// past it the boost, up to `AudioDSP.maximumBoost`. The slider's detent holds a drag at `unity`.
enum MixerSliderScale {
    static let unity = 0.7
    static let snap = 0.001

    static func position(volume: Double, boost: Double) -> Double {
        boost > 1 ? unity + (min(boost, AudioDSP.maximumBoost) - 1) / (AudioDSP.maximumBoost - 1) * (1 - unity)
                  : min(max(volume, 0), 1) * unity
    }

    static func percent(at position: Double) -> Int {
        let choice = setting(at: position)
        return Int((choice.volume * choice.boost * 100).rounded())
    }

    static func setting(at position: Double) -> (volume: Double, boost: Double) {
        let position = min(max(position, 0), 1)
        if abs(position - unity) <= snap { return (1, 1) }
        if position < unity { return (position / unity, 1) }
        let boost = 1 + (position - unity) / (1 - unity) * (AudioDSP.maximumBoost - 1)
        return (1, (boost * 20).rounded() / 20)
    }
}

// MARK: - Private TCC calls (System Audio Recording)

private enum MixerPrivateAPI {
    /// Whether End4Mac may use `kTCCServiceAudioCapture`: 0 allowed, 1 refused, anything else undecided.
    static let accessPreflight: (@convention(c) (CFString, CFDictionary?) -> Int)? = {
        guard let tcc = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_LAZY),
              let symbol = dlsym(tcc, "TCCAccessPreflight") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) (CFString, CFDictionary?) -> Int).self)
    }()

    /// Asks for the service with macOS's own prompt and calls back with whether it's allowed.
    static let accessRequest: (@convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void)? = {
        guard let tcc = dlopen("/System/Library/PrivateFrameworks/TCC.framework/Versions/A/TCC", RTLD_LAZY),
              let symbol = dlsym(tcc, "TCCAccessRequest") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) (CFString, CFDictionary?, @escaping @convention(block) (Bool) -> Void) -> Void).self)
    }()
}

private enum MixerWork {
    static func offMain<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result(catching: work))
            }
        }
    }
}

// MARK: - The mixer

@MainActor
@Observable
final class AudioMixer {
    static let shared = AudioMixer()
    static let settingsKey = "end4mac.audioMixer"
    private nonisolated static let service = "kTCCServiceAudioCapture"

    /// Apps that should always be listed by the mixer when they are running,
    /// even if their activation policy is not `.regular`.
    private static let userAudioApps: Set<String> = [
        "com.apple.Safari", "com.apple.SafariTechnologyPreview",
        "com.apple.Music", "com.apple.TV", "com.apple.podcasts", "com.apple.QuickTimePlayerX",
        "com.google.Chrome", "org.mozilla.firefox", "com.microsoft.edgemac", "com.brave.Browser",
        "company.thebrowser.Browser", "com.operasoftware.Opera", "com.vivaldi.Vivaldi",
        "com.spotify.client"
    ]

    /// Taps came with macOS 14.2, and only TCC's private calls tell whether the permission they need is allowed.
    static var isAvailable: Bool {
        guard #available(macOS 14.2, *) else { return false }
        return MixerPrivateAPI.accessPreflight != nil && MixerPrivateAPI.accessRequest != nil
    }

    private(set) var state: MixerState
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let taps = MixerTaps()
    @ObservationIgnored private var tapsTail: Task<Void, Never>?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var isPolling = false
    @ObservationIgnored private var playingSince: [String: Date] = [:]
    @ObservationIgnored private var popupActive = false
    @ObservationIgnored private var lastPollAt = Date.distantPast
    @ObservationIgnored private var timerInterval: TimeInterval = 0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.data(forKey: Self.settingsKey).flatMap {
            try? JSONDecoder().decode([String: MixerState.Setting].self, from: $0)
        }
        state = MixerState(settings: saved ?? [:])
    }

    /// The apps shown in the Sound details' Apps card: real audio apps plus the pinned ones.
    var shownApps: [MixerState.App] {
        state.shown(pinned: ShellState.shared.mixerPinnedApps)
    }

    /// Browsers and media players in the order the media pill prefers them.
    private static let mediaAppOrder: [String] = [
        "com.apple.Safari", "com.apple.SafariTechnologyPreview",
        "com.google.Chrome", "com.brave.Browser", "company.thebrowser.Browser",
        "org.mozilla.firefox", "com.microsoft.edgemac", "com.operasoftware.Opera", "com.vivaldi.Vivaldi",
        "com.apple.Music", "com.spotify.client", "com.apple.TV", "com.apple.podcasts",
        "com.apple.QuickTimePlayerX", "com.colliderli.iina", "org.videolan.vlc"
    ]

    /// System processes and sound utilities that are never "media".
    private static let nonMediaApps: Set<String> = [
        "com.end4mac.shell", "com.apple.finder", "com.apple.dock", "com.apple.controlcenter",
        "com.apple.controlstrip", "com.apple.systemuiserver", "com.apple.notificationcenterui",
        "com.apple.quicklook.QuickLookUIService", "com.apple.universalaccessd",
        "com.apple.avconferenced", "com.apple.CoreSpeech", "com.apple.mediaremoted"
    ]

    /// How long another app's audio must play continuously before it counts as
    /// media, so keyboard clicks, alerts and notification chimes never show up.
    private static let genericMediaDwell: TimeInterval = 1.8

    /// An app that CoreAudio says is outputting sound right now.
    /// MediaRemote sometimes has no metadata at all for Safari/WebKit tab audio
    /// (and YouTube Shorts), so the media pill falls back to this. Browsers and
    /// media players are preferred and shown straight away; any other regular
    /// app (Search, a game, a voice call, an Electron app…) shows up too once
    /// its sound has been playing continuously for a moment.
    func playingMediaApp() -> MixerState.App? {
        if Self.isAvailable, Date().timeIntervalSince(lastPollAt) > 2.0 { poll() }
        let playing = state.apps.filter { $0.playing }
        guard !playing.isEmpty else { return nil }
        for id in Self.mediaAppOrder {
            if let app = playing.first(where: { $0.id == id }) { return app }
        }
        let now = Date()
        let generic = playing.filter { app in
            app.regular
                && !Self.nonMediaApps.contains(app.id)
                && now.timeIntervalSince(playingSince[app.id] ?? now) >= Self.genericMediaDwell
        }
        return generic.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.first
    }

    /// Remembers since when each app has been playing (called after every poll).
    private func updatePlayingSince() {
        let now = Date()
        let playing = Set(state.apps.filter(\.playing).map(\.id))
        for id in playingSince.keys where !playing.contains(id) { playingSince[id] = nil }
        for id in playing where playingSince[id] == nil { playingSince[id] = now }
    }

    var isAvailable: Bool { Self.isAvailable }

    /// The regular app responsible for `pid` when `pid` is a helper process —
    /// WebKit's GPU service playing Safari/Search tab audio, a Chromium or
    /// Electron helper, and so on — or nil when `pid` is an app itself.
    nonisolated static func owningApp(for pid: pid_t) -> NSRunningApplication? {
        guard let owner = MixerHardware.responsibleApp(for: pid), owner.activationPolicy == .regular else { return nil }
        return owner
    }

    /// Starts following CoreAudio. The poll only runs at full speed (2 s)
    /// while the Sound popup is open or an app has a custom volume; otherwise
    /// it idles at 12 s to keep wakeups low during long sessions. Lazy calls
    /// from the media fallback refresh immediately when the snapshot is stale.
    func start() {
        guard Self.isAvailable else { return }
        refreshPermission()
        if lastPollAt == .distantPast { poll() }
        updatePolling()
        // Permission might be granted in System Settings after a denial.
        if state.permission != .allowed && state.permission != .asking {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                Task { @MainActor in self?.refreshPermission() }
            }
        }
    }

    /// Called by the Sound popup while it is on screen: polls fast so app
    /// rows appear immediately, then falls back to the idle cadence when closed.
    func setPopupActive(_ active: Bool) {
        guard Self.isAvailable else { return }
        popupActive = active
        if active { poll() }
        updatePolling()
    }

    private func updatePolling() {
        let wantsFast = popupActive || !state.settings.isEmpty
        let interval: TimeInterval = wantsFast ? 2.0 : 12.0
        if let timer, timerInterval == interval { return }
        timer?.invalidate()
        let newTimer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
        timerInterval = interval
    }

    func refreshPermission() {
        guard Self.isAvailable, let preflight = MixerPrivateAPI.accessPreflight else { return }
        let answer = preflight(Self.service as CFString, nil)
        perform(state.handle(.permissionChecked(answer == 0 ? .allowed : answer == 1 ? .denied : .unknown)))
    }

    /// Asks macOS for System Audio Recording, if it hasn't been asked yet.
    func requestPermission() {
        guard Self.isAvailable else { return }
        perform(state.handle(.requestPermission))
    }

    /// Asks macOS again even when the last preflight said denied, so a person
    /// who turned End4Mac on in System Settings (or never saw the prompt) can
    /// retry from the Sound popup or Settings.
    func retryPermission() {
        guard Self.isAvailable else { return }
        perform(state.handle(.permissionChecked(.unknown)))
        perform(state.handle(.requestPermission))
    }

    func setVolume(_ volume: Double, of app: String) {
        guard Self.isAvailable else { return }
        perform(state.handle(.setVolume(app, volume)))
    }

    func setMuted(_ muted: Bool, of app: String) {
        guard Self.isAvailable else { return }
        perform(state.handle(.setMuted(app, muted)))
    }

    func setOutput(_ output: String?, of app: String) {
        guard Self.isAvailable else { return }
        perform(state.handle(.setOutput(app, output)))
    }

    func setBoost(_ boost: Double, of app: String) {
        guard Self.isAvailable else { return }
        perform(state.handle(.setBoost(app, boost)))
    }

    /// Forgets an app's custom volume/mute/output (back to macOS's own volume).
    func reset(_ app: String) {
        guard Self.isAvailable else { return }
        var effects: [MixerState.Effect] = []
        if state.settings[app] != nil {
            effects += state.handle(.setVolume(app, 1))
            effects += state.handle(.setMuted(app, false))
            effects += state.handle(.setOutput(app, nil))
            effects += state.handle(.setBoost(app, 1))
        }
        perform(effects)
    }

    /// Reads CoreAudio's audio processes, running apps and output devices.
    private func poll() {
        guard Self.isAvailable, !isPolling else { return }
        isPolling = true
        defer {
            isPolling = false
            lastPollAt = Date()
        }
        var next = state
        var effects: [MixerState.Effect] = []
        if let preflight = MixerPrivateAPI.accessPreflight, state.permission != .asking {
            let answer = preflight(Self.service as CFString, nil)
            let observed = answer == 0 ? MixerState.Permission.allowed : answer == 1 ? .denied : .unknown
            if observed != state.permission { effects += next.handle(.permissionChecked(observed)) }
        }
        let clients: [MixerState.Client]
        if #available(macOS 14.2, *) {
            clients = Self.readClients()
        } else {
            clients = []
        }
        var running: [String: String] = [:]
        let runningApps = NSWorkspace.shared.runningApplications
        for app in runningApps {
            guard let id = app.bundleIdentifier else { continue }
            // Regular apps, plus the everyday audio/browser apps even when macOS
            // reports their activation policy oddly (Safari can show up as
            // prohibited when it was launched outside LaunchServices).
            guard app.activationPolicy == .regular || Self.userAudioApps.contains(id) else { continue }
            running[id] = app.localizedName ?? id
        }
        effects += next.handle(.processesChanged(clients, apps: running))
        let (outputs, defaultOutput) = Self.readOutputs()
        effects += next.handle(.outputsChanged(outputs, defaultOutput: defaultOutput))
        // Publish only when something actually changed: assigning an equal
        // state every two seconds used to invalidate every observer (and
        // spin SwiftUI) even while the audio layout stayed identical.
        if next != state {
            state = next
            updatePlayingSince()
        }
        perform(effects)
    }

    @available(macOS 14.2, *)
    private static func readClients() -> [MixerState.Client] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        let objects = MixerHardware.objects(of: system, at: address(kAudioHardwarePropertyProcessObjectList))
        let own = ProcessInfo.processInfo.processIdentifier
        return objects.compactMap { object in
            var pid: pid_t = 0
            var size = UInt32(MemoryLayout<pid_t>.size)
            var pidAddress = address(kAudioProcessPropertyPID)
            guard AudioObjectGetPropertyData(object, &pidAddress, 0, nil, &size, &pid) == noErr, pid != own else { return nil }
            var name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? MixerHardware.processName(pid)
            var bundleID = MixerHardware.string(of: object, at: address(kAudioProcessPropertyBundleID))
                .flatMap { $0.isEmpty ? nil : $0 } ?? name
            // Browsers and Electron/WebKit apps play sound from helper processes:
            // Safari's audio comes from "Safari Graphics and Media"
            // (com.apple.WebKit.GPU), an Electron app's from "... Helper".
            // Attribute those processes to the app responsible for them so the
            // mixer lists "Safari" (with its own icon) and controls its audio.
            if let owner = MixerHardware.responsibleApp(for: pid), let ownerID = owner.bundleIdentifier,
               MixerHardware.isHelperClient(bundleID: bundleID, name: name, ownerID: ownerID) {
                bundleID = ownerID
                name = owner.localizedName ?? name
            }
            return MixerState.Client(
                object: object,
                bundleID: bundleID,
                name: name,
                playing: MixerHardware.flag(of: object, at: address(kAudioProcessPropertyIsRunningOutput))
            )
        }
    }

    private static func readOutputs() -> ([MixerState.Output], String?) {
        let system = AudioObjectID(kAudioObjectSystemObject)
        let devices = MixerHardware.objects(of: system, at: address(kAudioHardwarePropertyDevices))
        let outputs: [MixerState.Output] = devices.compactMap { device in
            guard MixerHardware.hasStreams(device, scope: kAudioDevicePropertyScopeOutput),
                  let uid = MixerHardware.string(of: device, at: address(kAudioDevicePropertyDeviceUID)),
                  !uid.hasPrefix(MixerTap.uidPrefix),
                  let name = MixerHardware.string(of: device, at: address(kAudioObjectPropertyName)) else { return nil }
            return MixerState.Output(uid: uid, name: name)
        }
        var defaultAddress = address(kAudioHardwarePropertyDefaultOutputDevice)
        var defaultDevice = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let defaultUID: String?
        if AudioObjectGetPropertyData(system, &defaultAddress, 0, nil, &size, &defaultDevice) == noErr {
            defaultUID = MixerHardware.string(of: defaultDevice, at: address(kAudioDevicePropertyDeviceUID))
        } else {
            defaultUID = nil
        }
        return (outputs, defaultUID)
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private func perform(_ effects: [MixerState.Effect]) {
        for effect in effects {
            switch effect {
            case .askPermission:
                guard let request = MixerPrivateAPI.accessRequest else {
                    perform(state.handle(.permissionAnswered(allowed: false)))
                    continue
                }
                // TCC's request holds its thread until the person answers the prompt.
                Task { [weak self] in
                    guard let self else { return }
                    _ = try? await MixerWork.offMain {
                        request(Self.service as CFString, nil) { allowed in
                            Task { @MainActor [weak self] in
                                guard let self else { return }
                                self.perform(self.state.handle(.permissionAnswered(allowed: allowed)))
                            }
                        }
                    }
                }
            case let .save(settings):
                if settings.isEmpty {
                    defaults.removeObject(forKey: Self.settingsKey)
                } else {
                    defaults.set(try? JSONEncoder().encode(settings), forKey: Self.settingsKey)
                }
            case let .stopTap(id):
                onTaps { $0.byApp.removeValue(forKey: id)?.stop() }
            case let .startTap(id, tap):
                startTap(tap, of: id)
            case let .setProcesses(id, processes):
                onTaps(failing: state.taps[id].map { (id, $0) }) { taps in
                    guard #available(macOS 14.2, *) else { return }
                    guard let tap = taps.byApp[id] else { throw MixerError("The app's tap isn't running.") }
                    try tap.setProcesses(processes)
                }
            case let .setGain(id, gain):
                onTaps { $0.byApp[id]?.setGain(gain) }
            case let .setPlaying(id, playing):
                onTaps(failing: state.taps[id].map { (id, $0) }) { try $0.byApp[id]?.setPlaying(playing) }
            }
        }
        updatePolling()
    }

    /// Runs `work` on the taps after the work before it, off the main actor.
    private func onTaps(failing plan: (id: String, tap: MixerState.Tap)? = nil, _ work: @escaping @Sendable (MixerTaps) throws -> Void) {
        let previous = tapsTail
        tapsTail = Task { [taps] in
            await previous?.value
            do {
                try await MixerWork.offMain { try work(taps) }
            } catch {
                if let plan {
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.perform(self.state.handle(.tapFailed(plan.id, plan.tap)))
                    }
                }
            }
        }
    }

    private func startTap(_ plan: MixerState.Tap, of id: String, replacing stale: MixerTap? = nil) {
        onTaps(failing: (id, plan)) { [weak self] taps in
            guard #available(macOS 14.2, *) else { return }
            if let stale, taps.byApp[id] !== stale { return }
            let replaced = taps.byApp.removeValue(forKey: id)
            defer { replaced?.stop() }
            let owner = self
            let tap = try MixerTap(processes: plan.processes, output: plan.output, gain: plan.gain, playing: plan.playing) { failed in
                Task { @MainActor in owner?.tapFailed(failed, of: id) }
            }
            taps.byApp[id] = tap
        }
    }

    private func tapFailed(_ tap: MixerTap, of id: String) {
        onTaps(failing: state.taps[id].map { (id, $0) }) { taps in
            guard taps.byApp[id] === tap, tap.lastStartFailed else { return }
            throw MixerError("Could not play the app's sound.")
        }
    }
}

private struct MixerError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

/// The running taps by app. Only the work `AudioMixer` chains touches them, one piece at a time.
private final class MixerTaps: @unchecked Sendable {
    var byApp: [String: MixerTap] = [:]
}

// MARK: - CoreAudio helpers

private enum MixerHardware {
    /// `responsibility_get_pid_responsible_for_pid` from libsystem_coreservices:
    /// tells which app a helper or XPC process is working for. Resolved with
    /// `dlsym` so there is no private header or link-time dependency.
    private typealias ResponsiblePIDFunction = @convention(c) (pid_t) -> pid_t
    private nonisolated(unsafe) static let coreservices: UnsafeMutableRawPointer? = dlopen("/usr/lib/system/libsystem_coreservices.dylib", RTLD_LAZY)
    private static let responsiblePIDFunction: ResponsiblePIDFunction? = {
        guard let handle = coreservices, let symbol = dlsym(handle, "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(symbol, to: ResponsiblePIDFunction.self)
    }()

    /// The running app responsible for `pid`, when it is a different process
    /// (for example Safari for its WebKit GPU process).
    static func responsibleApp(for pid: pid_t) -> NSRunningApplication? {
        guard let function = responsiblePIDFunction else { return nil }
        let responsible = function(pid)
        guard responsible > 0, responsible != pid else { return nil }
        if let app = NSRunningApplication(processIdentifier: responsible), app.bundleIdentifier != nil {
            return app
        }
        return NSWorkspace.shared.runningApplications.first { $0.processIdentifier == responsible && $0.bundleIdentifier != nil }
    }

    /// Whether a client process looks like a helper working for `ownerID`:
    /// WebKit's GPU/WebContent services, an app's own `…`-prefixed helpers,
    /// Chromium/Electron "… Helper" processes, and WebKit's "<App> Graphics and
    /// Media" / "<App> Web Content" processes. A plain command like `afplay`
    /// started from a terminal is left as its own entry.
    static func isHelperClient(bundleID: String, name: String, ownerID: String) -> Bool {
        if bundleID.hasPrefix(ownerID + ".") { return true }
        if bundleID.hasPrefix("com.apple.WebKit.") { return true }
        if bundleID.hasPrefix("com.apple.Safari.") { return true }
        let helperSuffixes = [" Helper", " Helper (Renderer)", " Helper (GPU)", " Helper (Plugin)",
                              " Graphics and Media", " Web Content", " Networking", " Plugin"]
        return helperSuffixes.contains { name.hasSuffix($0) }
    }

    static func objects(of object: AudioObjectID, at address: AudioObjectPropertyAddress) -> [AudioObjectID] {
        var address = address
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &objects) == noErr else { return [] }
        return Array(objects.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    static func flag(of object: AudioObjectID, at address: AudioObjectPropertyAddress) -> Bool {
        var address = address
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr && value != 0
    }

    static func string(of object: AudioObjectID, at address: AudioObjectPropertyAddress) -> String? {
        var address = address
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    static func hasStreams(_ device: AudioDeviceID, scope: AudioObjectPropertyScope) -> Bool {
        var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(device, &streams, 0, nil, &size) == noErr && size > 0
    }

    static func processName(_ pid: pid_t) -> String {
        var name = [UInt8](repeating: 0, count: 256)
        let length = Int(proc_name(pid, &name, UInt32(name.count)))
        return length > 0 ? String(decoding: name.prefix(length), as: UTF8.self) : "Process \(pid)"
    }
}

// MARK: - One app's tap

/// One app's sound played back by End4Mac: a process tap mutes the app's
/// processes at the source, and a private aggregate device reads the tap and
/// plays it on the chosen output at the app's gain.
final class MixerTap: @unchecked Sendable {
    /// The UIDs of the aggregate devices start with this; they're hidden from device lists.
    static let uidPrefix = "org.end4mac.mixer."

    private var tap = AudioObjectID(kAudioObjectUnknown)
    private let tapID = UUID()
    private var aggregate = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?
    private let parameters: AudioDSPParameters
    private(set) var sampleRate = 48_000.0
    private var processes: [AudioObjectID] = []
    /// How many times the processes started or stopped playing, so the device waits only once they stayed quiet.
    private var changes = 0
    /// Whether starting the device makes it wait for the app's sound (macOS 15+ behaviour).
    private var waits = true
    private var startFailed = false
    private let lock = NSLock()
    private lazy var listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.processesChanged() }
    private static let listenerQueue = DispatchQueue(label: "org.end4mac.mixer.taps")
    /// Hears that a start the tap made on its own failed, which leaves the app muted with nothing playing.
    private let failed: @Sendable (MixerTap) -> Void

    @available(macOS 14.2, *)
    init(processes: [UInt32], output: String, gain: Double, playing: Bool, failed: @escaping @Sendable (MixerTap) -> Void) throws {
        self.failed = failed
        parameters = AudioDSPParameters(gain: gain, duck: 1, normalize: false)
        do {
            let description = CATapDescription(stereoMixdownOfProcesses: processes.map { AudioObjectID($0) })
            description.uuid = tapID
            description.muteBehavior = .muted
            description.isPrivate = true
            try Self.check(AudioHardwareCreateProcessTap(description, &tap), "tap the app's sound")
            let device: [String: Any] = [
                kAudioAggregateDeviceNameKey: "End4Mac mixer",
                kAudioAggregateDeviceUIDKey: Self.uidPrefix + UUID().uuidString,
                kAudioAggregateDeviceMainSubDeviceKey: output,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceIsStackedKey: false,
                kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: output]],
                kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: tapID.uuidString, kAudioSubTapDriftCompensationKey: true]],
            ]
            try Self.check(AudioHardwareCreateAggregateDevice(device as CFDictionary, &aggregate), "open the app's output")
            sampleRate = Self.nominalSampleRate(of: aggregate) ?? 48_000
            let processor = Processor(
                dsp: AudioDSP(sampleRate: sampleRate, gain: gain),
                parameters: parameters
            )
            try Self.check(AudioDeviceCreateIOProcIDWithBlock(&proc, aggregate, nil, Self.player(processor)), "play the app's sound")
            follow(processes.map { AudioObjectID($0) })
            try Self.check(lock.withLock { restart() }, "play the app's sound")
        } catch {
            stop()
            throw error
        }
    }

    deinit {
        stop()
    }

    func setGain(_ gain: Double) {
        parameters.gain = Float(gain)
    }

    /// Whether the device's last start failed, which leaves the app muted with nothing playing.
    var lastStartFailed: Bool { lock.withLock { startFailed } }

    /// Changes the processes the tap mutes and plays, without stopping what plays.
    @available(macOS 14.2, *)
    func setProcesses(_ newProcesses: [UInt32]) throws {
        let description = CATapDescription(stereoMixdownOfProcesses: newProcesses.map { AudioObjectID($0) })
        description.uuid = tapID
        description.muteBehavior = .muted
        description.isPrivate = true
        var address = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyDescription, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let status = withUnsafePointer(to: description as CFTypeRef) {
            AudioObjectSetPropertyData(tap, &address, 0, nil, UInt32(MemoryLayout<CFTypeRef>.size), $0)
        }
        try Self.check(status, "follow the app's processes")
        follow(newProcesses.map { AudioObjectID($0) })
        processesChanged()
        // `MixerState` ignores a failure reported for the processes before, so the change reports it again.
        if lastStartFailed { throw MixerError("Could not play the app's sound.") }
    }

    /// Starts the device should CoreAudio not have when the app plays, and makes it wait once the app stops.
    func setPlaying(_ playing: Bool) throws {
        guard playing else { return waitOnceQuiet() }
        try lock.withLock {
            guard proc != nil, !isRunning else { return }
            try Self.check(restart(), "play the app's sound")
        }
    }

    /// Stops the device and starts it again, which makes it wait for the app's sound while the app is quiet.
    @discardableResult
    private func restart() -> OSStatus {
        guard let proc else { return noErr }
        AudioDeviceStop(aggregate, proc)
        let status = start(proc)
        if status == noErr, waits, isRunning, !processes.contains(where: Self.plays) {
            AudioDeviceStop(aggregate, proc)
            waits = false
        }
        return status
    }

    private func waitOnceQuiet() {
        let change = lock.withLock {
            changes += 1
            return changes
        }
        Self.listenerQueue.asyncAfter(deadline: .now() + .milliseconds(500)) { [weak self] in self?.wait(unlessChangedSince: change) }
    }

    private func wait(unlessChangedSince change: Int) {
        lock.withLock {
            guard changes == change, let proc else { return }
            guard isRunning else { return startIfPlaying() }
            guard !processes.contains(where: Self.plays) else { return }
            if waits { reportIfFailed(restart()) } else { AudioDeviceStop(aggregate, proc) }
        }
    }

    private func processesChanged() {
        lock.withLock { startIfPlaying() }
        waitOnceQuiet()
    }

    private func startIfPlaying() {
        guard !waits, let proc, !isRunning, processes.contains(where: Self.plays) else { return }
        reportIfFailed(start(proc))
    }

    private func start(_ proc: AudioDeviceIOProcID) -> OSStatus {
        let status = AudioDeviceStart(aggregate, proc)
        startFailed = status != noErr
        return status
    }

    private func reportIfFailed(_ status: OSStatus) {
        if status != noErr { failed(self) }
    }

    private func follow(_ newProcesses: [AudioObjectID]) {
        let followed = lock.withLock {
            defer { self.processes = newProcesses }
            return self.processes
        }
        var address = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunning, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        for process in followed { AudioObjectRemovePropertyListenerBlock(process, &address, Self.listenerQueue, listener) }
        for process in newProcesses { AudioObjectAddPropertyListenerBlock(process, &address, Self.listenerQueue, listener) }
    }

    private static func plays(_ process: AudioObjectID) -> Bool {
        var playing: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunningOutput, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(process, &address, 0, nil, &size, &playing) == noErr && playing != 0
    }

    private static func nominalSampleRate(of device: AudioObjectID) -> Double? {
        var rate: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate) == noErr && rate > 0 ? rate : nil
    }

    private var isRunning: Bool {
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunning, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        return AudioObjectGetPropertyData(aggregate, &address, 0, nil, &size, &running) == noErr && running != 0
    }

    /// Ends the tap, so the app plays as macOS does again.
    func stop() {
        follow([])
        lock.withLock {
            if aggregate != kAudioObjectUnknown, let proc {
                AudioDeviceStop(aggregate, proc)
                AudioDeviceDestroyIOProcID(aggregate, proc)
            }
            if aggregate != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregate) }
            if tap != kAudioObjectUnknown, #available(macOS 14.2, *) { AudioHardwareDestroyProcessTap(tap) }
            proc = nil
            aggregate = AudioObjectID(kAudioObjectUnknown)
            tap = AudioObjectID(kAudioObjectUnknown)
        }
    }

    private static func check(_ status: OSStatus, _ action: String) throws {
        guard status == noErr else { throw MixerError("Could not \(action) (\(status)).") }
    }

    /// What the I/O thread processes with: the DSP's state, which only it touches, and the gain the main actor sets.
    private final class Processor: @unchecked Sendable {
        let dsp: UnsafeMutablePointer<AudioDSP>
        let parameters: AudioDSPParameters

        init(dsp: AudioDSP, parameters: AudioDSPParameters) {
            self.dsp = .allocate(capacity: 1)
            self.dsp.initialize(to: dsp)
            self.parameters = parameters
        }

        deinit {
            dsp.deinitialize(count: 1)
            dsp.deallocate()
        }
    }

    /// Copies the tap's sound into the output's first two channels at the app's gain and silences the rest.
    private nonisolated static func player(_ processor: Processor) -> AudioDeviceIOBlock {
        { _, input, _, output, _ in
            let outputs = UnsafeMutableAudioBufferListPointer(output)
            var channels = 0
            for buffer in outputs {
                if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
                channels += Int(buffer.mNumberChannels)
            }
            let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard let source = inputs.last, source.mNumberChannels > 0,
                  let samples = source.mData?.assumingMemoryBound(to: Float.self) else { return }
            let width = Int(source.mNumberChannels)
            let frames = Int(source.mDataByteSize) / MemoryLayout<Float>.size / width
            guard channels > 0 else { return }
            let parameters = processor.parameters
            processor.dsp.pointee.process(frames: frames, target: parameters.gain, duckTarget: 1, normalize: false, read: { frame in
                let left = samples[frame * width]
                return (left, width > 1 ? samples[frame * width + 1] : left)
            }, write: { frame, left, right in
                var channel = 0
                for buffer in outputs where channel < 2 {
                    let count = Int(buffer.mNumberChannels)
                    guard count > 0, let data = buffer.mData?.assumingMemoryBound(to: Float.self),
                          frame < Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / count else {
                        channel += count
                        continue
                    }
                    for index in 0..<min(count, 2 - channel) {
                        data[frame * count + index] = channels == 1 ? (left + right) / 2
                            : channel + index == 0 ? left : right
                    }
                    channel += count
                }
            })
        }
    }
}
