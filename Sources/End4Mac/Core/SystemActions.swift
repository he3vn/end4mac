import AppKit
import CoreGraphics
import CoreWLAN
import Foundation
import Observation
import SwiftUI

// MARK: - Quick system state (Wi‑Fi, Bluetooth, brightness, Dark Mode, mic, IP)

/// Live system controls used by the bar's quick-action dots and the
/// Quick Toggles / Sound popups. Everything here reads or changes the real
/// state of this Mac (no placeholders, no per-second subprocesses).
@MainActor
@Observable
final class QuickSystem {
    static let shared = QuickSystem()

    var wifiPower: Bool = true
    var wifiSSID: String?
    var wifiAvailable: Bool = false

    var bluetoothPower: Bool = true
    var bluetoothAvailable: Bool = false

    var hasBrightness: Bool = false
    var brightness: Double = 0.5

    var darkMode: Bool = false

    var micVolume: Int = 0
    var micMuted: Bool = false

    var localIP: String = ""

    private var displayID: CGDirectDisplayID = 0
    private var brightnessGetter: (@convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32)?
    private var brightnessSetter: (@convention(c) (CGDirectDisplayID, Float) -> Int32)?
    private var brightnessWritable: (@convention(c) (CGDirectDisplayID) -> Bool)?
    private var getDarkMode: (@convention(c) () -> Bool)?
    private var setDarkMode: (@convention(c) (Bool) -> Void)?
    private var bluetoothGet: (@convention(c) () -> Int32)?
    private var bluetoothSet: (@convention(c) (Int32) -> Void)?
    private var refreshCounter = 0

    private init() {
        // SkyLight appearance (system-wide Dark Mode without Automation prompts).
        if let sl = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW) {
            if let g = dlsym(sl, "SLSGetAppearanceThemeLegacy") {
                getDarkMode = unsafeBitCast(g, to: (@convention(c) () -> Bool).self)
            }
            if let s = dlsym(sl, "SLSSetAppearanceThemeLegacy") {
                setDarkMode = unsafeBitCast(s, to: (@convention(c) (Bool) -> Void).self)
            }
        }

        // DisplayServices brightness for built-in displays.
        if let ds = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW) {
            if let g = dlsym(ds, "DisplayServicesGetBrightness") {
                brightnessGetter = unsafeBitCast(g, to: (@convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32).self)
            }
            if let s = dlsym(ds, "DisplayServicesSetBrightness") {
                brightnessSetter = unsafeBitCast(s, to: (@convention(c) (CGDirectDisplayID, Float) -> Int32).self)
            }
            if let w = dlsym(ds, "DisplayServicesCanChangeBrightness") {
                brightnessWritable = unsafeBitCast(w, to: (@convention(c) (CGDirectDisplayID) -> Bool).self)
            }
        }
        var displayCount: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &displayCount)
        if displayCount > 0 {
            var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
            CGGetOnlineDisplayList(displayCount, &displays, &displayCount)
            if let builtin = displays.first(where: { CGDisplayIsBuiltin($0) != 0 }) {
                displayID = builtin
                hasBrightness = true
            }
        }

        // IOBluetooth controller power.
        if let io = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", RTLD_NOW) {
            if let g = dlsym(io, "IOBluetoothPreferenceGetControllerPowerState") {
                bluetoothGet = unsafeBitCast(g, to: (@convention(c) () -> Int32).self)
                bluetoothAvailable = true
            }
            if let s = dlsym(io, "IOBluetoothPreferenceSetControllerPowerState") {
                bluetoothSet = unsafeBitCast(s, to: (@convention(c) (Int32) -> Void).self)
            }
        }

        refresh(full: true)
    }

    /// Reads current state from the system. `full` also refreshes display list
    /// and network/audio details; the cheap state is updated on every call.
    func refresh(full: Bool = false) {
        darkMode = getDarkMode?() ?? darkMode

        if let iface = CWWiFiClient.shared().interfaces()?.first {
            wifiAvailable = true
            wifiPower = iface.powerOn()
            wifiSSID = iface.ssid()
        } else {
            wifiAvailable = false
        }

        if let g = bluetoothGet {
            bluetoothPower = g() != 0
        }

        if hasBrightness, let get = brightnessGetter {
            var value: Float = 0
            if get(displayID, &value) == 0 {
                brightness = Double(max(0, min(1, value)))
            }
            if let writable = brightnessWritable {
                hasBrightness = writable(displayID)
            }
        }

        let input = AudioControl.readInput()
        micVolume = input.volume
        micMuted = input.muted

        refreshCounter += 1
        if full || refreshCounter % 3 == 0 {
            localIP = Self.primaryIPv4Address() ?? ""
        }
    }

    // MARK: - Actions

    func toggleWiFi() {
        guard let iface = CWWiFiClient.shared().interfaces()?.first else {
            openNetworkSettings()
            return
        }
        let target = !iface.powerOn()
        do {
            try iface.setPower(target)
        } catch {
            ShellState.shared.showToast(
                title: "Wi‑Fi didn't change",
                subtitle: "Allow Wi‑Fi access in System Settings",
                icon: "exclamationmark.triangle"
            )
            return
        }
        wifiPower = target
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.refresh()
        }
    }

    func toggleBluetooth() {
        let target: Int32 = bluetoothPower ? 0 : 1
        bluetoothSet?(target)
        bluetoothPower = target == 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            self.refresh()
            if self.bluetoothPower != (target == 1) {
                ShellState.shared.showToast(
                    title: "Bluetooth didn't change",
                    subtitle: "Allow Bluetooth access in System Settings",
                    icon: "exclamationmark.triangle"
                )
                self.openBluetoothSettings()
            }
        }
    }

    func setBrightness(_ value: Double) {
        let clamped = max(0, min(1, value))
        brightness = clamped
        brightnessSetter?(displayID, Float(clamped))
    }

    func toggleDarkMode() {
        let target = !darkMode
        setDarkMode?(target)
        darkMode = target
        ShellState.shared.showToast(
            title: target ? "Dark Mode on" : "Light Mode on",
            subtitle: target ? "Appearance switched to dark" : "Appearance switched to light",
            icon: target ? "moon.fill" : "sun.max.fill"
        )
    }

    func toggleMicMute() {
        AudioControl.toggleInputMute()
        refresh()
    }

    func setMicVolume(_ percent: Int) {
        AudioControl.setInputVolume(percent)
        micVolume = max(0, min(100, percent))
    }

    func copyLocalIP() {
        guard !localIP.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(localIP, forType: .string)
        ShellState.shared.showToast(title: "IP address copied", subtitle: localIP, icon: "doc.on.doc")
    }

    // MARK: - Tools

    func lockScreen() {
        typealias LockFunction = @convention(c) () -> Int32
        if let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_NOW) {
            if let symbol = dlsym(handle, "SACLockScreenImmediate") {
                let lock = unsafeBitCast(symbol, to: LockFunction.self)
                _ = lock()
                return
            }
            dlclose(handle)
        }
        // Fallback: Ctrl+Cmd+Q triggers macOS Lock Screen.
        runAppleScript("tell application \"System Events\" to keystroke \"q\" using {control down, command down}")
    }

    /// Interactive area screenshot straight to the clipboard.
    func takeScreenshot() {
        let executable = "/usr/sbin/screencapture"
        guard FileManager.default.isExecutableFile(atPath: executable) else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = ["-i", "-c"]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
                process.waitUntilExit()
                if process.terminationStatus == 0 {
                    Task { @MainActor in
                        ShellState.shared.showToast(
                            title: "Screenshot copied",
                            subtitle: "Selected area is on your clipboard",
                            icon: "camera.viewfinder"
                        )
                    }
                }
            } catch {
                // Nothing to do; screencapture is part of every macOS install.
            }
        }
    }

    func openMissionControl() {
        let candidates = [
            "/System/Applications/Mission Control.app",
            "/Applications/Mission Control.app"
        ]
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
            return
        }
    }

    func openNetworkSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func openSoundSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func openBluetoothSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Bluetooth-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func openBatterySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func openWeatherApp() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.weather") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func openCalendarApp() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    private func runAppleScript(_ source: String) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = ["-e", source]
        try? task.run()
    }

    /// IPv4 address of the interface carrying the default route (en0/en1…).
    private static func primaryIPv4Address() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }
        var candidates: [(name: String, ip: String)] = []
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = pointer.pointee
            guard let addr = interface.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let flags = Int32(interface.ifa_flags)
            guard (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 else { continue }
            let name = String(cString: interface.ifa_name)
            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: hostname)
                candidates.append((name, ip))
            }
        }
        if let en0 = candidates.first(where: { $0.name == "en0" }) {
            address = en0.ip
        } else {
            address = candidates.first?.ip
        }
        return address
    }
}

// MARK: - Keep Awake (caffeinate)

@MainActor
@Observable
final class KeepAwakeController {
    static let shared = KeepAwakeController()

    private(set) var isActive = false
    private(set) var endDate: Date?
    /// Minutes for the running session, nil means "until turned off".
    private(set) var activeMinutes: Int?

    private var process: Process?
    private var expiryTimer: Timer?

    static let presets: [(label: String, minutes: Int?)] = [
        ("15m", 15), ("1h", 60), ("4h", 240), ("∞", nil)
    ]

    private init() {}

    func toggle(minutes: Int?) {
        if isActive && activeMinutes == minutes {
            stop(silent: false)
        } else {
            start(minutes: minutes)
        }
    }

    func start(minutes: Int?) {
        stopProcess()
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        task.arguments = ["-dimsu"]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
        } catch {
            ShellState.shared.showToast(title: "Keep Awake unavailable", subtitle: "caffeinate could not start", icon: "exclamationmark.triangle")
            return
        }
        process = task
        isActive = true
        activeMinutes = minutes
        if let minutes {
            endDate = Date().addingTimeInterval(Double(minutes) * 60)
            expiryTimer?.invalidate()
            expiryTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let endDate = self.endDate else { return }
                    if Date() >= endDate {
                        self.stop(silent: false)
                    }
                }
            }
        } else {
            endDate = nil
            expiryTimer?.invalidate()
            expiryTimer = nil
        }
    }

    func stop(silent: Bool) {
        let wasActive = isActive
        stopProcess()
        isActive = false
        endDate = nil
        activeMinutes = nil
        expiryTimer?.invalidate()
        expiryTimer = nil
        if wasActive && !silent {
            ShellState.shared.showToast(title: "Keep Awake off", subtitle: "Your Mac can sleep normally again", icon: "cup.and.saucer")
        }
    }

    private func stopProcess() {
        if let process, process.isRunning {
            process.terminate()
        }
        process = nil
    }

    func remainingText(now: Date = Date()) -> String {
        guard let endDate else { return "On" }
        let remaining = max(0, Int(endDate.timeIntervalSince(now)))
        let h = remaining / 3600
        let m = (remaining % 3600) / 60
        let s = remaining % 60
        if h > 0 { return String(format: "%dh %02dm left", h, m) }
        if m > 0 { return String(format: "%dm %02ds left", m, s) }
        return String(format: "%ds left", s)
    }
}

// MARK: - Focus timer (Pomodoro)

@MainActor
@Observable
final class FocusTimerController {
    static let shared = FocusTimerController()

    let sessionLength: Int = 25 * 60
    private(set) var remaining: Int = 25 * 60
    private(set) var isRunning = false
    /// True after a session elapsed, until reset.
    private(set) var isFinished = false

    private var timer: Timer?

    private init() {}

    var minutesLeft: Int {
        max(1, Int(ceil(Double(remaining) / 60.0)))
    }

    var timeText: String {
        String(format: "%02d:%02d", remaining / 60, remaining % 60)
    }

    var progress: Double {
        1.0 - Double(remaining) / Double(sessionLength)
    }

    /// True when the user paused a session that still has time left.
    var isPausedWithProgress: Bool {
        !isRunning && !isFinished && remaining > 0 && remaining < sessionLength
    }

    func toggle() {
        if isRunning {
            pause()
        } else {
            if remaining <= 0 || isFinished {
                remaining = sessionLength
                isFinished = false
            }
            start()
        }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        isFinished = false
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
    }

    func pause() {
        isRunning = false
        timer?.invalidate()
        timer = nil
    }

    func reset() {
        pause()
        remaining = sessionLength
        isFinished = false
    }

    private func tick() {
        guard isRunning else { return }
        remaining -= 1
        if remaining <= 0 {
            remaining = 0
            isRunning = false
            isFinished = true
            timer?.invalidate()
            timer = nil
            NSSound(named: NSSound.Name("Glass"))?.play()
            ShellState.shared.showToast(
                title: "Focus session complete",
                subtitle: "25 minutes done — take a short break",
                icon: "timer"
            )
        }
    }
}
