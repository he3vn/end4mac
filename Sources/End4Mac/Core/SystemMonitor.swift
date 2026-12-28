import AppKit
import CoreGraphics
import Darwin
import Foundation
import IOKit.ps

struct DockAppItem: Identifiable, Equatable {
    let id: String
    let name: String
    let bundleIdentifier: String
    let icon: NSImage
    let isRunning: Bool
    let isActive: Bool
}

@MainActor
@Observable
final class SystemMonitor {
    static let shared = SystemMonitor()

    var cpuPercent: Int = 0
    var ramPercent: Int = 0
    var batteryPercent: Int = 0
    var hasBattery: Bool = true
    var isCharging: Bool = false

    // Real weather (CoreLocation / IP fallback + Open-Meteo).
    var hasWeather: Bool = false
    var temperatureC: Int = 0
    var weatherCondition: String = "—"
    var city: String = ""
    var humidity: Int = 0
    var cloudCover: Int = 0
    var windSpeed: Double = 0
    var visibilityKm: Double = 0
    var sunrise: String = "--"
    var sunset: String = "--"
    var weatherSymbol: String = "cloud.sun.fill"
    var weatherQuip: String = "a bit cloudy today"

    var username: String = NSUserName()
    var hostname: String = ProcessInfo.processInfo.hostName.replacingOccurrences(of: ".local", with: "")
    var uptimeText: String = "Up • 0m"
    var macOSVersion: String = {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return v.patchVersion > 0 ? "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)" : "macOS \(v.majorVersion).\(v.minorVersion)"
    }()

    var dockApps: [DockAppItem] = []
    var hiddenDockBundles: Set<String> = []

    // Real now-playing via MediaRemote.
    var mediaTitle: String = ""
    var mediaArtist: String = ""
    var hasMedia: Bool = false
    var isMediaPlaying: Bool = false
    var mediaApp: String = ""
    var mediaAlbum: String = ""
    /// Bundle ID of the app that owns the audio (Safari for its WebKit helper…).
    var mediaBundleID: String = ""
    var mediaElapsed: Double = 0
    var mediaDuration: Double = 0
    var mediaUpdatedAt: Date = Date()
    @ObservationIgnored var mediaArtworkData: Data?
    var mediaArtwork: NSImage?

    var volumePercent: Int = 0
    var isMuted: Bool = false
    var micMuted: Bool = false

    /// Battery runtime estimates (minutes), from IOKit. Zero when unavailable.
    var batteryMinutesToEmpty: Int = 0
    var batteryMinutesToFull: Int = 0
    var batteryOnAC: Bool = false
    var batteryCondition: String = "Normal"

    private var statsTimer: Timer?
    private var prevCPUInfo: host_cpu_load_info?
    private var iconCache: [String: NSImage] = [:]
    private var isFetchingMedia = false
    private var mediaRequestGeneration = 0
    private var memoryPressureSource: DispatchSourceMemoryPressure?

    private init() {
        refreshResources()
        refreshVolume()
        refreshDockApps()
        observeWorkspace()
        startTimers()
        // Ask MediaRemote through the perl helper (macOS 15.4+ only answers
        // Apple-signed processes). Without the helper, startTimers' media timer
        // keeps polling in-process as before.
        _ = NowPlayingHelper.shared.start { [weak self] info in
            self?.applyNowPlaying(info)
        }

        WeatherService.shared.onUpdate = { [weak self] snapshot in
            self?.applyWeather(snapshot)
        }
        WeatherService.shared.start()
        observeMemoryPressure()
    }

    /// System memory pressure (or a critical warning): drop cached images and
    /// hand free allocator pages back so End4Mac stays lean after long sessions.
    private func observeMemoryPressure() {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .global(qos: .utility))
        source.setEventHandler {
            Task { @MainActor in
                ShellState.clearImageCache()
                _ = malloc_zone_pressure_relief(nil, 0)
            }
        }
        source.resume()
        memoryPressureSource = source
    }

    var cityDisplay: String {
        city.isEmpty ? "Locating…" : city
    }

    var temperatureText: String {
        hasWeather ? "\(temperatureC)°C" : "--°C"
    }

    var weatherSymbolName: String {
        hasWeather ? weatherSymbol : "cloud.sun.fill"
    }

    var usernameAtHost: String {
        "\(username)@\(hostname)"
    }

    private func applyWeather(_ snapshot: WeatherSnapshot) {
        city = snapshot.city
        temperatureC = Int(snapshot.temperatureC.rounded())
        weatherCondition = snapshot.condition
        humidity = snapshot.humidity
        cloudCover = snapshot.cloudCover
        windSpeed = snapshot.windSpeedMs
        visibilityKm = snapshot.visibilityKm
        sunrise = snapshot.sunrise
        sunset = snapshot.sunset
        weatherSymbol = WeatherService.symbol(for: snapshot.weatherCode, isDay: snapshot.isDay)
        weatherQuip = snapshot.quip
        hasWeather = true
    }

    private func startTimers() {
        // CPU/RAM/battery/uptime/volume are cheap Mach + CoreAudio calls.
        var tickCount = 0
        statsTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            tickCount += 1
            let refreshQuick = (tickCount % 4 == 0)
            let refreshTheme = (tickCount % 4 == 0)
            let trimMemory = (tickCount % 120 == 0)
            Task { @MainActor in
                self?.refreshResources()
                self?.refreshVolume()
                if refreshQuick {
                    QuickSystem.shared.refresh()
                }
                NowPlayingHelper.shared.ensureRunning()
                // Automatic appearance: follows macOS Light/Dark (and a
                // changed desktop wallpaper) without any extra timer. Only
                // poll the system wallpaper when Automatic is actually on.
                if refreshTheme, ShellState.shared.automaticTheme {
                    ShellState.shared.applyAutomaticTheme()
                }
                // While the perl helper is active it pushes every change itself;
                // only poll in-process when the helper isn't available.
                if !NowPlayingHelper.shared.isActive {
                    self?.refreshNowPlaying()
                }
                // Every ~10 minutes hand free pages back to the system so RSS
                // doesn't creep up over very long sessions.
                if trimMemory {
                    _ = malloc_zone_pressure_relief(nil, 0)
                }
            }
        }
        refreshNowPlaying()
    }

    private func observeWorkspace() {
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshDockApps() }
            }
        }
    }

    func refreshAll() {
        refreshResources()
        refreshDockApps()
        refreshNowPlaying()
    }

    func refreshResources() {
        // Assign only changed fields: every @Observable setter invalidates
        // the bar and all widgets observing the monitor, so unchanged values
        // (battery, RAM, uptime for most of a minute…) should stay quiet.
        let cpu = readCPUUsage()
        if cpuPercent != cpu { cpuPercent = cpu }
        let ram = readRAMUsage()
        if ramPercent != ram { ramPercent = ram }
        let battery = readBattery()
        if batteryPercent != battery.percent { batteryPercent = battery.percent }
        if isCharging != battery.charging { isCharging = battery.charging }
        if hasBattery != battery.hasBattery { hasBattery = battery.hasBattery }
        if batteryMinutesToEmpty != battery.toEmpty { batteryMinutesToEmpty = battery.toEmpty }
        if batteryMinutesToFull != battery.toFull { batteryMinutesToFull = battery.toFull }
        if batteryOnAC != battery.onAC { batteryOnAC = battery.onAC }
        if batteryCondition != battery.condition { batteryCondition = battery.condition }

        let uptime = Self.formatUptime(Int(Date().timeIntervalSince1970 - Self.bootTime()))
        if uptimeText != uptime { uptimeText = uptime }
    }

    /// Seconds since the Mac booted, from `kern.boottime` — the same
    /// wall-clock value Activity Monitor calls "Time since boot" (it keeps
    /// counting while the Mac sleeps, unlike `ProcessInfo.systemUptime`).
    nonisolated static func bootTime() -> TimeInterval {
        var mib = [CTL_KERN, KERN_BOOTTIME]
        var boot = timeval()
        var size = MemoryLayout<timeval>.stride
        if sysctl(&mib, 2, &boot, &size, nil, 0) == 0, boot.tv_sec > 0 {
            return TimeInterval(boot.tv_sec) + TimeInterval(boot.tv_usec) / 1_000_000
        }
        return Date().timeIntervalSince1970 - ProcessInfo.processInfo.systemUptime
    }

    nonisolated static func formatUptime(_ seconds: Int) -> String {
        let total = max(0, seconds)
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let mins = (total % 3_600) / 60
        if days > 0 { return "Up • \(days)d \(hours)h" }
        if hours > 0 { return mins > 0 ? "Up • \(hours)h \(mins)m" : "Up • \(hours)h" }
        return "Up • \(mins)m"
    }

    /// Re-reads the Mac's host name (after the person changes it in Settings).
    func refreshHostname() {
        hostname = ProcessInfo.processInfo.hostName.replacingOccurrences(of: ".local", with: "")
    }

    func refreshVolume() {
        let output = AudioControl.readOutput()
        if volumePercent != output.volume { volumePercent = output.volume }
        if isMuted != output.muted { isMuted = output.muted }
        let mic = AudioControl.readInputMuted()
        if micMuted != mic { micMuted = mic }
    }

    func setVolume(_ percent: Int) {
        AudioControl.setOutputVolume(percent)
        refreshVolume()
    }

    func toggleMute() {
        AudioControl.toggleOutputMute()
        refreshVolume()
    }

    func refreshNowPlaying() {
        // While the perl helper is active it pushes every change itself; the
        // fallback timer only runs when the helper isn't available.
        guard !NowPlayingHelper.shared.isActive else { return }
        guard !isFetchingMedia else { return }
        isFetchingMedia = true
        mediaRequestGeneration += 1
        let generation = mediaRequestGeneration
        NowPlayingController.fetchNowPlaying { [weak self] info in
            Task { @MainActor [weak self] in
                guard let self, generation == self.mediaRequestGeneration else { return }
                self.isFetchingMedia = false
                self.applyNowPlaying(info)
            }
        }
    }

    /// Applies what the helper (or the in-process fallback) reported, with the
    /// CoreAudio fallback when MediaRemote has nothing to show.
    private func applyNowPlaying(_ info: NowPlayingController.NowPlayingInfo?) {
        // MediaRemote sometimes has nothing for Safari/WebKit tab audio even
        // while sound is coming out of it. Only then fall back to what
        // CoreAudio sees playing. A real MediaRemote track is trusted even when
        // paused: CoreAudio keeps reporting a paused browser tab as
        // "outputting" (Twitch, YouTube…), so the same app must never override
        // its own pause — only a *different* media app that is audibly playing
        // takes over a paused track.
        let fallback = playingAudioFallback()
        let resolved: NowPlayingController.NowPlayingInfo? = {
            if let info, !info.title.isEmpty {
                if !info.isPlaying, let fallback, fallback.appName != info.appName { return fallback }
                return info
            }
            return fallback
        }()
        if let info = resolved, !info.title.isEmpty {
            let artist = info.artist.isEmpty ? "Unknown artist" : info.artist
            if mediaTitle != info.title { mediaTitle = info.title }
            if mediaArtist != artist { mediaArtist = artist }
            if mediaAlbum != info.album { mediaAlbum = info.album }
            if !hasMedia { hasMedia = true }
            if isMediaPlaying != info.isPlaying { isMediaPlaying = info.isPlaying }
            if mediaApp != info.appName { mediaApp = info.appName }
            if mediaBundleID != info.bundleID { mediaBundleID = info.bundleID }
            let elapsedChanged = mediaElapsed != info.elapsed
            if elapsedChanged { mediaElapsed = info.elapsed }
            if mediaDuration != info.duration { mediaDuration = info.duration }
            if elapsedChanged { mediaUpdatedAt = Date() }
            if mediaArtworkData != info.artworkData {
                mediaArtworkData = info.artworkData
                mediaArtwork = info.artworkData.flatMap { NSImage(data: $0) }
            }
        } else if hasMedia || mediaArtwork != nil || !mediaTitle.isEmpty {
            mediaTitle = ""
            mediaArtist = ""
            mediaAlbum = ""
            hasMedia = false
            isMediaPlaying = false
            mediaApp = ""
            mediaBundleID = ""
            mediaElapsed = 0
            mediaDuration = 0
            mediaUpdatedAt = Date()
            mediaArtworkData = nil
            mediaArtwork = nil
        }
    }

    /// Media pill fallback for browsers/media apps that MediaRemote doesn't
    /// publish (Safari tab audio): CoreAudio's per-process "is outputting"
    /// flag, read by the Sound mixer's existing two-second poll.
    private func playingAudioFallback() -> NowPlayingController.NowPlayingInfo? {
        guard let app = AudioMixer.shared.playingMediaApp() else { return nil }
        return NowPlayingController.NowPlayingInfo(
            title: app.name,
            artist: "Audio playing in \(app.name)",
            album: "",
            isPlaying: true,
            appName: app.name,
            elapsed: 0,
            duration: 0,
            artworkData: nil,
            bundleID: app.id
        )
    }

    /// Where the track is right now, moved on from the last report while playing.
    private func currentMediaPosition() -> Double {
        guard mediaDuration > 0 else { return 0 }
        var elapsed = mediaElapsed
        if isMediaPlaying {
            elapsed += max(0, Date().timeIntervalSince(mediaUpdatedAt))
        }
        return max(0, min(mediaDuration, elapsed))
    }

    func mediaPlayPause() {
        if NowPlayingHelper.shared.isActive, hasMedia {
            // Answer the first click straight away; the helper's next line
            // confirms the real state (and corrects this if the app ignores it).
            if isMediaPlaying {
                mediaElapsed = currentMediaPosition()
            }
            mediaUpdatedAt = Date()
            isMediaPlaying.toggle()
        }
        NowPlayingController.playPause()
        scheduleMediaRefresh()
    }

    func mediaNext() {
        NowPlayingController.nextTrack()
        scheduleMediaRefresh()
    }

    func mediaPrevious() {
        NowPlayingController.previousTrack()
        scheduleMediaRefresh()
    }

    func mediaSkipBackward() {
        seekMedia(by: -15)
    }

    func mediaSkipForward() {
        seekMedia(by: 15)
    }

    private func seekMedia(by delta: Double) {
        guard hasMedia, mediaDuration > 0 else { return }
        var elapsed = mediaElapsed + (isMediaPlaying ? Date().timeIntervalSince(mediaUpdatedAt) : 0)
        elapsed = max(0, min(mediaDuration, elapsed + delta))
        NowPlayingController.seek(to: elapsed)
        mediaElapsed = elapsed
        mediaUpdatedAt = Date()
        scheduleMediaRefresh()
    }

    func mediaShuffle() {
        NowPlayingController.toggleShuffle()
    }

    func mediaRepeat() {
        NowPlayingController.toggleRepeat()
    }

    func scheduleMediaRefresh() {
        isFetchingMedia = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            Task { @MainActor in self?.refreshNowPlaying() }
        }
    }

    func refreshDockApps() {
        let pinnedBundles = [
            "com.apple.finder",
            "com.apple.Safari",
            "com.apple.Terminal",
            "com.apple.Music",
            "com.apple.systempreferences"
        ]
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        let activeBundle = NSWorkspace.shared.frontmostApplication?.bundleIdentifier

        var items: [DockAppItem] = []
        var seen = Set<String>()

        for bundleId in pinnedBundles {
            guard !hiddenDockBundles.contains(bundleId) else { continue }
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
                let icon = iconCache[bundleId] ?? {
                    let img = NSWorkspace.shared.icon(forFile: url.path)
                    iconCache[bundleId] = img
                    return img
                }()
                let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
                let isRunning = running.contains { $0.bundleIdentifier == bundleId }
                items.append(DockAppItem(
                    id: bundleId,
                    name: name,
                    bundleIdentifier: bundleId,
                    icon: icon,
                    isRunning: isRunning,
                    isActive: activeBundle == bundleId
                ))
                seen.insert(bundleId)
            }
        }

        for app in running {
            guard let bundleId = app.bundleIdentifier,
                  !seen.contains(bundleId),
                  !hiddenDockBundles.contains(bundleId),
                  let icon = app.icon else { continue }
            items.append(DockAppItem(
                id: bundleId,
                name: app.localizedName ?? bundleId,
                bundleIdentifier: bundleId,
                icon: icon,
                isRunning: true,
                isActive: activeBundle == bundleId
            ))
            seen.insert(bundleId)
            if items.count >= 18 { break }
        }

        let changed = items.count != dockApps.count || zip(items, dockApps).contains { new, old in
            new.id != old.id || new.name != old.name || new.isRunning != old.isRunning
                || new.isActive != old.isActive || new.icon !== old.icon
        }
        if changed { dockApps = items }
    }

    func activateOrLaunch(bundleIdentifier: String) {
        if bundleIdentifier == "spotlight.shortcut" {
            openSpotlightSearch()
            return
        }
        if bundleIdentifier == "com.apple.finder" {
            if let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleIdentifier }) {
                app.unhide()
                app.activate(options: [.activateAllWindows])
            }
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                NSWorkspace.shared.openApplication(at: url, configuration: config)
            }
            return
        }
        if let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleIdentifier }) {
            app.unhide()
            app.activate(options: [.activateAllWindows])
            return
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config)
        }
    }

    func openSpotlightSearch() {
        let src = CGEventSource(stateID: .hidSystemState)
        let keyDown = CGEvent(keyboardEventSource: src, virtualKey: 49, keyDown: true)
        keyDown?.flags = .maskCommand
        let keyUp = CGEvent(keyboardEventSource: src, virtualKey: 49, keyDown: false)
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }

    func quitApp(bundleIdentifier: String, force: Bool = false) {
        guard let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleIdentifier }) else { return }
        if force {
            app.forceTerminate()
        } else {
            app.terminate()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.refreshDockApps()
        }
    }

    func removeFromDock(bundleIdentifier: String) {
        hiddenDockBundles.insert(bundleIdentifier)
        refreshDockApps()
    }

    private func readCPUUsage() -> Int {
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        var info = host_cpu_load_info()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return cpuPercent }
        defer { prevCPUInfo = info }
        guard let prev = prevCPUInfo else { return cpuPercent }

        let user = Double(info.cpu_ticks.0 - prev.cpu_ticks.0)
        let sys = Double(info.cpu_ticks.1 - prev.cpu_ticks.1)
        let idle = Double(info.cpu_ticks.2 - prev.cpu_ticks.2)
        let nice = Double(info.cpu_ticks.3 - prev.cpu_ticks.3)
        let total = user + sys + idle + nice
        guard total > 0 else { return 0 }
        return Int(((user + sys + nice) / total) * 100.0)
    }

    private func readRAMUsage() -> Int {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return ramPercent }
        let pageSize = UInt64(getpagesize())
        let used = (UInt64(stats.active_count) + UInt64(stats.wire_count)) * pageSize
        let total = ProcessInfo.processInfo.physicalMemory
        guard total > 0 else { return 0 }
        return Int((Double(used) / Double(total)) * 100.0)
    }

    private func readBattery() -> (percent: Int, charging: Bool, hasBattery: Bool, toEmpty: Int, toFull: Int, onAC: Bool, condition: String) {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef],
              let first = sources.first,
              let desc = IOPSGetPowerSourceDescription(snapshot, first)?.takeUnretainedValue() as? [String: Any] else {
            return (0, false, false, 0, 0, true, "Normal")
        }
        let isPresent = desc[kIOPSIsPresentKey] as? Bool ?? true
        guard isPresent else { return (0, false, false, 0, 0, true, "Normal") }
        let capacity = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
        let charging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
        let toEmpty = desc[kIOPSTimeToEmptyKey] as? Int ?? 0
        let toFull = desc[kIOPSTimeToFullChargeKey] as? Int ?? 0
        let state = desc[kIOPSPowerSourceStateKey] as? String ?? ""
        let onAC = state == (kIOPSACPowerValue as String)
        let rawCondition = (desc[kIOPSBatteryHealthConditionKey] as? String)
            ?? (desc[kIOPSBatteryHealthKey] as? String) ?? ""
        let condition: String
        switch rawCondition.lowercased() {
        case "good", "normal", "":
            condition = "Normal"
        case "fair":
            condition = "Service recommended"
        case "poor":
            condition = "Service battery"
        default:
            condition = rawCondition
        }
        return (capacity, charging, true, max(0, toEmpty), max(0, toFull), onAC, condition)
    }
}
