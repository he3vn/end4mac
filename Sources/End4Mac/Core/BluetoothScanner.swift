import CoreBluetooth
import Foundation
import Observation

/// A nearby Bluetooth LE peripheral discovered while the Bluetooth section of
/// Quick toggles is expanded. Paired devices (airpods, mice, keyboards) are
/// listed separately from `QuickSystem.pairedBluetoothDevices`.
struct NearbyBluetoothDevice: Identifiable, Equatable {
    let id: UUID
    let name: String
    let rssi: Int
}

/// Short live BLE scan (8 seconds) used by the expandable Bluetooth panel.
/// Mirrors macOS Control Center: devices appear as they are discovered and
/// the scan stops automatically so it does not drain the battery.
@MainActor
@Observable
final class BluetoothScanner: NSObject, CBCentralManagerDelegate {
    static let shared = BluetoothScanner()

    private(set) var isScanning = false
    private(set) var devices: [NearbyBluetoothDevice] = []
    private(set) var statusMessage: String?

    private var central: CBCentralManager?
    private var stopTask: Task<Void, Never>?
    private var wantsScan = false
    private var scanDuration: TimeInterval = 8

    private override init() {
        super.init()
    }

    /// Starts (or restarts) a scan when Bluetooth is on. Creates the central
    /// lazily so macOS asks for Bluetooth access only when the user opens the
    /// Bluetooth details for the first time.
    func start(duration: TimeInterval = 8) {
        guard QuickSystem.shared.bluetoothPower else {
            statusMessage = "Bluetooth is off"
            isScanning = false
            return
        }
        scanDuration = duration
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        }
        guard let central else { return }
        switch central.state {
        case .poweredOn:
            beginScan()
        case .unknown, .resetting:
            wantsScan = true
            statusMessage = nil
            isScanning = true
        case .unauthorized:
            wantsScan = false
            isScanning = false
            statusMessage = "Allow End4Mac in Privacy & Security → Bluetooth to see nearby devices"
        case .poweredOff:
            wantsScan = false
            isScanning = false
            statusMessage = "Bluetooth is off"
        case .unsupported:
            wantsScan = false
            isScanning = false
            statusMessage = "Bluetooth LE is unavailable on this Mac"
        @unknown default:
            break
        }
    }

    private func beginScan() {
        guard let central else { return }
        stopTask?.cancel()
        statusMessage = nil
        if !devices.isEmpty { devices = [] }
        isScanning = true
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        let seconds = scanDuration
        stopTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    func stop() {
        stopTask?.cancel()
        stopTask = nil
        wantsScan = false
        if central?.isScanning == true {
            central?.stopScan()
        }
        isScanning = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            BarPopupController.shared.refreshLayout()
        }
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        Task { @MainActor [weak self] in
            guard let self else { return }
            switch state {
            case .poweredOn:
                if self.wantsScan || self.isScanning {
                    self.wantsScan = false
                    self.beginScan()
                }
            case .unauthorized:
                self.isScanning = false
                self.statusMessage = "Allow End4Mac in Privacy & Security → Bluetooth to see nearby devices"
            case .poweredOff:
                self.isScanning = false
                self.statusMessage = "Bluetooth is off"
            default:
                break
            }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let id = peripheral.identifier
        let advertisedName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = (peripheral.name ?? advertisedName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rssi = RSSI.intValue
        guard rssi != 127, !name.isEmpty else { return }
        Task { @MainActor [weak self] in
            guard let self, self.isScanning else { return }
            if let index = self.devices.firstIndex(where: { $0.id == id }) {
                self.devices[index] = NearbyBluetoothDevice(id: id, name: name, rssi: rssi)
            } else {
                self.devices.append(NearbyBluetoothDevice(id: id, name: name, rssi: rssi))
                self.devices.sort { $0.rssi > $1.rssi }
            }
            BarPopupController.shared.refreshLayout()
        }
    }
}
