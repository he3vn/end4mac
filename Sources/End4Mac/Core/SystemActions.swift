import AppKit
import CoreGraphics
import CoreLocation
import CoreWLAN
import Foundation
import Observation
import Security
import SwiftUI

// MARK: - App-owned Wi-Fi password store (Keychain)

/// Stores Wi-Fi passwords the user enters once inside End4Mac's own Keychain
/// items (service `com.end4mac.shell.wifi`). Because End4Mac creates and owns
/// these items, reading them back to switch networks requires zero prompts —
/// no Mac password dialog and no retyping.
private enum WiFiPasswordStore {
    private static let service = "com.end4mac.shell.wifi"

    static func save(_ password: String, for ssid: String) {
        guard let data = password.data(using: .utf8), !password.isEmpty else { return }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: ssid
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    static func load(for ssid: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: ssid,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(for ssid: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: ssid
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// Lists SSIDs that have a saved password without reading secret data.
    static func savedSSIDs() -> Set<String> {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let items = result as? [[String: Any]] else { return [] }
        return Set(items.compactMap { $0[kSecAttrAccount as String] as? String })
    }
}

// MARK: - Quick system state (Wi‑Fi, Bluetooth, brightness, Dark Mode, mic, IP)

/// One physical display as macOS reports it (built-in panel or an external
/// monitor such as the HP 2311x). Kept separate so the Quick toggles popup can
/// label and control each screen on its own instead of lumping them together.
struct QuickDisplay: Identifiable, Equatable {
    let id: CGDirectDisplayID
    let name: String
    let resolution: String
    let isBuiltIn: Bool
    let isMain: Bool
    let canChangeBrightness: Bool
    var brightness: Double
}

/// A Wi‑Fi network found by the live scan, deduplicated per SSID (strongest BSSID).
struct NearbyWiFiNetwork: Identifiable, Equatable {
    let id: String
    let ssid: String
    let rssi: Int
    let isSecure: Bool
    let isConnected: Bool
    /// True when macOS already has this network saved (it has the password).
    let isSaved: Bool
}

/// Wrapper so a scanned CWNetwork (NSObject, not Sendable) can travel back
/// from the background scan to the main actor and be used to associate.
private struct ScannedWiFiBox: @unchecked Sendable {
    let network: CWNetwork
    let ssid: String
    let rssi: Int
    let secure: Bool
}

/// A Bluetooth device already paired with this Mac.
struct PairedBluetoothDevice: Identifiable, Equatable {
    let id: String
    let name: String
    let address: String
    let isConnected: Bool
}

/// macOS only gives a Wi‑Fi network's name (SSID) to apps allowed to use
/// Location Services (since macOS 14, CoreWLAN returns nil without it).
/// Kept alive for the whole app like StableBar's location manager: ask once,
/// and re-read the SSID as soon as the answer changes.
@MainActor
final class WiFiLocationAccess: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    var onChange: (() -> Void)?

    override init() {
        super.init()
        manager.delegate = self
    }

    var isAuthorized: Bool {
        let status = manager.authorizationStatus
        return status == .authorizedAlways || status == .authorized
    }

    func request() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.onChange?()
            _ = status
        }
    }
}

/// Live system controls used by the bar's quick-action dots and the
/// Quick Toggles / Sound popups. Everything here reads or changes the real
/// state of this Mac (no placeholders, no per-second subprocesses).
@MainActor
@Observable
final class QuickSystem {
    static let shared = QuickSystem()

    var wifiPower: Bool = true
    var wifiSSID: String?
    /// Whether Location Services lets CoreWLAN show network names.
    var locationAuthorized: Bool = false
    var wifiAvailable: Bool = false
    var nearbyWiFiNetworks: [NearbyWiFiNetwork] = []
    var isScanningWiFi: Bool = false
    var wifiScanFailed: Bool = false
    /// SSID currently being joined (shows an inline spinner) and the last error.
    var connectingWiFiSSID: String?
    var wifiConnectError: String?
    /// SSID whose join failed, so the password field shows under its row again.
    var wifiFailedSSID: String?
    private var scannedWiFiBySSID: [String: ScannedWiFiBox] = [:]
    private let locationAccess = WiFiLocationAccess()

    var bluetoothPower: Bool = true
    var bluetoothAvailable: Bool = false
    var pairedBluetoothDevices: [PairedBluetoothDevice] = []

    /// Every online display, main first, each with its own name/resolution/brightness.
    var displays: [QuickDisplay] = []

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
        // Displays are enumerated on every refresh: a mirrored pair still has
        // two distinct CGDirectDisplayIDs (e.g. HP 2311x + Built-in Display).
        refreshDisplays()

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

        // Ask for Location Services so CoreWLAN can tell us the current SSID.
        locationAccess.onChange = { [weak self] in
            self?.refresh(full: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                BarPopupController.shared.refreshLayout()
            }
        }
        locationAccess.request()

        refresh(full: true)
    }

    /// Reads current state from the system. `full` also refreshes display list
    /// and network/audio details; the cheap state is updated on every call.
    func refresh(full: Bool = false) {
        darkMode = getDarkMode?() ?? darkMode

        locationAuthorized = locationAccess.isAuthorized
        if let iface = CWWiFiClient.shared().interfaces()?.first {
            wifiAvailable = true
            wifiPower = iface.powerOn()
            if wifiPower {
                if let name = iface.ssid(), !name.isEmpty {
                    wifiSSID = name
                } else if let last = wifiSSID, !last.isEmpty, !isStillJoined(last) {
                    wifiSSID = nil
                }
            } else {
                wifiSSID = nil
            }
        } else {
            wifiAvailable = false
        }

        if let g = bluetoothGet {
            bluetoothPower = g() != 0
        }

        refreshDisplays()

        let input = AudioControl.readInput()
        micVolume = input.volume
        micMuted = input.muted

        refreshCounter += 1
        if full || refreshCounter % 3 == 0 {
            localIP = Self.primaryIPv4Address() ?? ""
            refreshBluetoothDevices()
            if !wifiPower { nearbyWiFiNetworks = [] }
        }
    }

    /// Whether the interface still has a link (an IP on the Wi-Fi interface),
    /// used as a fallback when the SSID is momentarily hidden.
    private func isStillJoined(_ ssid: String) -> Bool {
        guard let iface = CWWiFiClient.shared().interfaces()?.first else { return false }
        // rssiValue is 0 while the interface isn't associated on a network.
        return iface.rssiValue() != 0 || !(Self.primaryIPv4Address() ?? "").isEmpty
    }

    // MARK: - Displays

    /// Re-reads every online display and its own brightness. The built-in
    /// panel and an external monitor are kept as separate entries even while
    /// mirrored, so nothing is labelled with the wrong screen's name.
    private func refreshDisplays() {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        guard count > 0 else {
            displays = []
            hasBrightness = false
            return
        }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &ids, &count)
        var screensByID: [CGDirectDisplayID: NSScreen] = [:]
        for screen in NSScreen.screens {
            if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                screensByID[number.uint32Value] = screen
            }
        }

        var updated: [QuickDisplay] = ids.prefix(Int(count)).map { id in
            let builtIn = CGDisplayIsBuiltin(id) != 0
            var value = 0.0
            var writable = false
            if let get = brightnessGetter {
                var raw: Float = 0
                if get(id, &raw) == 0 {
                    value = Double(max(0, min(1, raw)))
                    writable = true
                }
            }
            if let canChange = brightnessWritable, canChange(id) == false {
                writable = false
            }
            let name: String
            if builtIn {
                name = "Built-in Display"
            } else if let screen = screensByID[id] {
                name = screen.localizedName
            } else if let screen = NSScreen.screens.first(where: { screen in
                abs(screen.frame.width - CGFloat(CGDisplayPixelsWide(id))) < 2
                    && abs(screen.frame.height - CGFloat(CGDisplayPixelsHigh(id))) < 2
            }) {
                name = screen.localizedName
            } else {
                name = "Display \(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))"
            }
            let resolution = "\(CGDisplayPixelsWide(id)) × \(CGDisplayPixelsHigh(id))"
            return QuickDisplay(
                id: id,
                name: name,
                resolution: resolution,
                isBuiltIn: builtIn,
                isMain: CGDisplayIsMain(id) != 0,
                canChangeBrightness: writable,
                brightness: value
            )
        }
        // Main display first, then other external screens, built-in panel last.
        updated.sort { a, b in
            if a.isMain != b.isMain { return a.isMain }
            if a.isBuiltIn != b.isBuiltIn { return !a.isBuiltIn }
            return a.id < b.id
        }
        displays = updated

        if let controllable = updated.first(where: { $0.canChangeBrightness }) {
            displayID = controllable.id
            hasBrightness = true
            brightness = controllable.brightness
        } else {
            hasBrightness = false
        }
    }

    /// Sets the brightness of one specific display (not whichever screen is main).
    func setBrightness(_ value: Double, for displayID: CGDirectDisplayID) {
        guard let index = displays.firstIndex(where: { $0.id == displayID }),
              displays[index].canChangeBrightness else { return }
        let clamped = max(0, min(1, value))
        displays[index].brightness = clamped
        brightnessSetter?(displayID, Float(clamped))
        if displayID == self.displayID {
            brightness = clamped
        }
    }

    /// Brightness value for a given display, clamped for slider bindings.
    func brightnessBindingValue(for displayID: CGDirectDisplayID) -> Double {
        displays.first(where: { $0.id == displayID })?.brightness ?? 0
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
        if !target {
            nearbyWiFiNetworks = []
            scannedWiFiBySSID = [:]
            isScanningWiFi = false
            wifiFailedSSID = nil
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.refresh()
        }
    }

    /// Scans for nearby Wi‑Fi networks off the main thread and publishes the
    /// strongest BSSID per SSID, sorted by signal strength. Safe to call
    /// repeatedly (e.g. when the Wi‑Fi section is expanded or Refresh is hit).
    func scanWiFi() {
        // One scan at a time: the popup warms the list on open and the
        // expanded section asks again, which used to start two parallel scans.
        guard !isScanningWiFi else { return }
        guard CWWiFiClient.shared().interfaces()?.first?.powerOn() == true else {
            nearbyWiFiNetworks = []
            isScanningWiFi = false
            return
        }
        isScanningWiFi = true
        wifiScanFailed = false
        Task { [weak self] in
            typealias ScanResult = (networks: [NearbyWiFiNetwork], scanned: [String: ScannedWiFiBox], failed: Bool)
            let result = await Task.detached(priority: .userInitiated) { () -> ScanResult in
                guard let iface = CWWiFiClient.shared().interfaces()?.first, iface.powerOn() else {
                    return ([], [:], false)
                }
                // Networks macOS already knows (saved in Keychain): these can
                // be joined without asking the user for the password again.
                var saved: Set<String> = []
                if let profiles = iface.configuration()?.networkProfiles {
                    for case let profile as CWNetworkProfile in profiles {
                        if let name = profile.ssid, !name.isEmpty { saved.insert(name) }
                    }
                }
                var best: [String: ScannedWiFiBox] = [:]
                do {
                    let found = try iface.scanForNetworks(withSSID: nil)
                    for network in found {
                        guard let ssid = network.ssid, !ssid.isEmpty else { continue }
                        let rssi = network.rssiValue
                        let secure = !network.supportsSecurity(.none)
                        if let existing = best[ssid], existing.rssi >= rssi { continue }
                        best[ssid] = ScannedWiFiBox(network: network, ssid: ssid, rssi: rssi, secure: secure)
                    }
                } catch {
                    return ([], [:], true)
                }
                let list = best.values.map { box in
                    NearbyWiFiNetwork(
                        id: box.ssid,
                        ssid: box.ssid,
                        rssi: box.rssi,
                        isSecure: box.secure,
                        isConnected: false,
                        isSaved: saved.contains(box.ssid)
                    )
                }
                .sorted { $0.rssi > $1.rssi }
                return (list, best, false)
            }.value
            guard let self else { return }
            self.scannedWiFiBySSID = result.scanned
            self.nearbyWiFiNetworks = result.networks
            self.wifiScanFailed = result.failed
            self.isScanningWiFi = false
            self.refresh()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                BarPopupController.shared.refreshLayout()
            }
        }
    }

    /// Joins a scanned network. For open networks, joins directly. For secured
    /// networks, automatically reuses the password saved in End4Mac's own
    /// Keychain item (zero prompts). Only if no password is saved yet — or the
    /// saved one stops working — does it open the inline password field.
    func connectWiFi(ssid: String, password: String?) {
        guard let box = scannedWiFiBySSID[ssid] else {
            wifiConnectError = "Scan again and pick \(ssid) from the list"
            return
        }
        guard connectingWiFiSSID == nil else { return }

        let entered = (password ?? "").trimmingCharacters(in: .newlines)
        let saved = box.secure && entered.isEmpty ? WiFiPasswordStore.load(for: ssid) : nil
        let effectivePassword: String? = box.secure
            ? (!entered.isEmpty ? entered : saved)
            : nil
        let usedSavedPassword = box.secure && entered.isEmpty && saved != nil

        if box.secure, (effectivePassword ?? "").isEmpty {
            wifiConnectError = nil
            wifiFailedSSID = ssid
            return
        }
        connectingWiFiSSID = ssid
        wifiConnectError = nil
        wifiFailedSSID = nil
        Task { [weak self] in
            let message = await Task.detached(priority: .userInitiated) { () -> String? in
                guard let iface = CWWiFiClient.shared().interfaces()?.first else {
                    return "Wi‑Fi interface is unavailable"
                }
                do {
                    try iface.associate(to: box.network, password: effectivePassword)
                    return nil
                } catch {
                    if usedSavedPassword {
                        return "Saved password didn't work. Paste the new one."
                    }
                    if effectivePassword != nil {
                        return "That password didn't work. Try again."
                    }
                    return error.localizedDescription
                }
            }.value
            guard let self else { return }
            self.connectingWiFiSSID = nil
            if let message {
                if usedSavedPassword {
                    WiFiPasswordStore.delete(for: ssid)
                }
                self.wifiConnectError = message
                self.wifiFailedSSID = ssid
                ShellState.shared.showToast(
                    title: "Couldn't join \(ssid)",
                    subtitle: message,
                    icon: "wifi.exclamationmark"
                )
            } else {
                if box.secure, let effectivePassword, !effectivePassword.isEmpty {
                    WiFiPasswordStore.save(effectivePassword, for: ssid)
                }
                self.wifiSSID = ssid
                self.wifiConnectError = nil
                ShellState.shared.showToast(
                    title: "Joined \(ssid)",
                    subtitle: self.localIP.isEmpty ? "Connected" : self.localIP,
                    icon: "wifi"
                )
                self.refresh(full: true)
                self.scanWiFi()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                BarPopupController.shared.refreshLayout()
            }
        }
    }

    func hasSavedWiFiPassword(for ssid: String) -> Bool {
        WiFiPasswordStore.load(for: ssid) != nil
    }

    func copySavedWiFiPassword(for ssid: String) -> Bool {
        guard let password = WiFiPasswordStore.load(for: ssid), !password.isEmpty else { return false }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(password, forType: .string)
        ShellState.shared.showToast(title: "Copied password", subtitle: ssid, icon: "doc.on.doc")
        return true
    }

    func forgetSavedWiFiPassword(for ssid: String) {
        WiFiPasswordStore.delete(for: ssid)
        ShellState.shared.showToast(title: "Forgot saved password", subtitle: ssid, icon: "key.slash")
    }

    /// Reads the Mac's paired Bluetooth devices via IOBluetooth's
    /// `+[IOBluetoothDevice pairedDevices]` (loaded dynamically so the app
    /// links without the deprecated framework).
    func refreshBluetoothDevices() {
        guard bluetoothPower, bluetoothAvailable else {
            pairedBluetoothDevices = []
            return
        }
        guard let deviceClass = NSClassFromString("IOBluetoothDevice") as? NSObject.Type else {
            pairedBluetoothDevices = []
            return
        }
        let pairedSelector = NSSelectorFromString("pairedDevices")
        guard deviceClass.responds(to: pairedSelector),
              let raw = deviceClass.perform(pairedSelector)?.takeUnretainedValue() as? [NSObject] else {
            pairedBluetoothDevices = []
            return
        }
        let nameSelector = NSSelectorFromString("name")
        let addressSelector = NSSelectorFromString("addressString")
        let connectedSelector = NSSelectorFromString("isConnected")
        var found: [PairedBluetoothDevice] = []
        for device in raw {
            let rawName = device.responds(to: nameSelector)
                ? (device.perform(nameSelector)?.takeUnretainedValue() as? String)
                : nil
            let rawAddress = device.responds(to: addressSelector)
                ? (device.perform(addressSelector)?.takeUnretainedValue() as? String)
                : nil
            let connected = device.responds(to: connectedSelector)
                ? ((device.perform(connectedSelector)?.takeUnretainedValue() as? NSNumber)?.boolValue ?? false)
                : false
            let address = rawAddress?.isEmpty == false ? rawAddress! : UUID().uuidString
            let name = rawName?.isEmpty == false ? rawName! : "Bluetooth device"
            found.append(PairedBluetoothDevice(id: address, name: name, address: address, isConnected: connected))
        }
        pairedBluetoothDevices = found.sorted { a, b in
            if a.isConnected != b.isConnected { return a.isConnected }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    func toggleBluetooth() {
        let target: Int32 = bluetoothPower ? 0 : 1
        bluetoothSet?(target)
        bluetoothPower = target == 1
        if target == 0 { pairedBluetoothDevices = [] }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.refresh(full: true)
        }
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

    func sleepSystem() {
        runAppleScript("tell application \"System Events\" to sleep")
    }

    func restartSystem() {
        runAppleScript("tell application \"System Events\" to restart")
    }

    func shutDownSystem() {
        runAppleScript("tell application \"System Events\" to shut down")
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
        // Wi‑Fi pane first (macOS 13+), then the general Network pane.
        let candidates = [
            "x-apple.systempreferences:com.apple.wifi-settings-extension",
            "x-apple.systempreferences:com.apple.Network-Settings.extension"
        ]
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) { return }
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
