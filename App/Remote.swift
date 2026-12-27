import Foundation
import Combine
@preconcurrency import CoreBluetooth

struct Camera: Identifiable {
    let device: CBPeripheral
    let name: String
    let likely: Bool
    var id: UUID { device.identifier }
}

struct LinkError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

@MainActor
final class Remote: NSObject, ObservableObject, @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    private let serviceID = CBUUID(string: "8000FF00-FF00-FFFF-FFFF-FFFFFFFFFFFF")
    private let commandID = CBUUID(string: "FF01")
    private let statusID = CBUUID(string: "FF02")
    private var central: CBCentralManager!
    private var device: CBPeripheral?
    private var command: CBCharacteristic?
    private var status: CBCharacteristic?
    private var pending: CheckedContinuation<Void, Error>?
    private var timeout: Task<Void, Never>?
    private var setupTimeout: Task<Void, Never>?
    private var wantsScan = false
    private var shutterOpen = false
    @Published private(set) var cameras: [Camera] = []
    @Published private(set) var name = ""
    @Published private(set) var message = "Turn on pairing and scan nearby."
    @Published private(set) var ready = false
    @Published private(set) var connecting = false
    @Published private(set) var scanning = false
    @Published private(set) var focus: Bool?
    @Published private(set) var shutterSignals = 0
    @Published private(set) var reporting = false
    @Published private(set) var wifiID: Int32?
    private var frameTask: Task<Void, Never>?
    let feed = LiveFeed()
    var wifi: Bool { wifiID != nil }

    func startWiFi(host: String, user: String, password: String, fingerprint: String) {
        guard !connecting, !ready else { return }
        stopScan()
        connecting = true
        message = "Checking camera and waiting for the first image…"
        let id = PawOpen(host, user, password, fingerprint)
        wifiID = id
        frameTask = Task { [weak self] in
            var lastFrame = ContinuousClock.now
            while !Task.isCancelled {
                let result = await LiveFeed.next(id)
                guard let self, wifiID == id else { return }
                if result.code < 0 {
                    disconnect(LiveFeed.failure(result.code))
                    return
                }
                if let image = result.image {
                    lastFrame = .now
                    feed.image = image
                    if !ready {
                        name = "Sony Wi-Fi"
                        connecting = false
                        ready = true
                        message = "Live view connected. Check framing and test focus."
                    }
                } else {
                    let elapsed = lastFrame.duration(to: .now)
                    if elapsed > .seconds(2), feed.image != nil { feed.image = nil }
                    if elapsed > .seconds(ready ? 12 : 26) {
                        disconnect("No recent live view. Check Remote Shooting and reconnect.")
                        return
                    }
                }
                do { try await Task.sleep(for: .milliseconds(65)) } catch { return }
            }
        }
    }

    func scan() {
        guard device == nil, !wifi else { return }
        wantsScan = true
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main)
        } else { centralManagerDidUpdateState(central) }
    }

    func stopScan() {
        wantsScan = false
        if scanning { central.stopScan() }
        scanning = false
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard !wifi else { return }
        switch central.state {
        case .poweredOn:
            guard wantsScan else { return }
            cameras.removeAll()
            scanning = true
            message = "Looking for nearby cameras…"
            for p in central.retrieveConnectedPeripherals(withServices: [serviceID]) {
                add(p, p.name ?? "Connected camera", true)
            }
            // Some bodies don't advertise the service until connected.
            central.scanForPeripherals(withServices: nil)
        case .unknown, .resetting: message = "Starting Bluetooth…"
        case .unauthorized: disconnect("Allow Bluetooth for PosePaw in iPhone Settings.")
        case .unsupported: disconnect("This device doesn't support Bluetooth LE.")
        default: disconnect("Turn on Bluetooth, then scan again.")
        }
    }

    private func add(_ p: CBPeripheral, _ label: String, _ likely: Bool) {
        if cameras.contains(where: { $0.id == p.identifier }) { return }
        cameras.append(Camera(device: p, name: label, likely: likely))
        cameras.sort { $0.likely == $1.likely ? $0.name < $1.name : $0.likely }
    }

    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData ad: [String: Any], rssi RSSI: NSNumber) {
        guard scanning, (ad[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue != false else { return }
        let label = (ad[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? ""
        let sony = (ad[CBAdvertisementDataManufacturerDataKey] as? Data)?.starts(with: [0x2d, 0x01]) == true
        let known = (ad[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.contains(serviceID) == true
        let likely = sony || known || ["ILCE", "SONY", "ZV-", "DSC-", "ILME"].contains { label.uppercased().contains($0) }
        guard !label.isEmpty || likely else { return }
        add(p, label.isEmpty ? "Sony · " + p.identifier.uuidString.prefix(5) : label, likely)
    }

    func connect(_ camera: Camera) {
        guard device == nil, !wifi, central.state == .poweredOn else { return }
        stopScan()
        name = camera.name
        connecting = true
        message = "Connecting to " + name + "… Confirm any pairing prompts."
        device = camera.device
        camera.device.delegate = self
        central.connect(camera.device)
        setupTimeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            self?.disconnect("Pairing timed out. Open Pairing on the camera and try again.")
        }
    }

    func disconnect(_ reason: String = "Disconnected. Scan to reconnect.") {
        frameTask?.cancel()
        frameTask = nil
        if let wifiID { PawClose(wifiID) }
        wifiID = nil
        feed.image = nil
        stopScan()
        setupTimeout?.cancel()
        let old = device
        device = nil
        old?.delegate = nil
        if let old, central.state == .poweredOn { central.cancelPeripheralConnection(old) }
        command = nil
        status = nil
        ready = false
        connecting = false
        reporting = false
        focus = nil
        shutterOpen = false
        name = ""
        message = reason
        cameras.removeAll()
        finish(LinkError(message: reason))
    }

    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        guard p === device else { return }
        p.discoverServices([serviceID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        if p === device { disconnect(error?.localizedDescription ?? "Connection failed. Try pairing again.") }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        if p === device { disconnect("Camera disconnected. Check shutter and focus, then reconnect.") }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard p === device else { return }
        guard error == nil, let service = p.services?.first(where: { $0.uuid == serviceID }) else {
            disconnect("No Sony remote service. Check Bluetooth Rmt Ctrl and select your camera.")
            return
        }
        p.discoverCharacteristics([commandID, statusID], for: service)
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard p === device else { return }
        guard error == nil, let key = service.characteristics?.first(where: { $0.uuid == commandID }),
              key.properties.contains(.write) || key.properties.contains(.writeWithoutResponse) else {
            disconnect("No writable remote control. Check camera compatibility.")
            return
        }
        command = key
        status = service.characteristics?.first { $0.uuid == statusID }
        message = "Confirm pairing on the camera and iPhone."
        if let status, !status.properties.intersection([.notify, .indicate]).isEmpty {
            p.setNotifyValue(true, for: status)
        } else { verify(p) }
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        guard p === device, c === status else { return }
        reporting = error == nil && c.isNotifying
        if connecting { verify(p) }
    }

    private func verify(_ p: CBPeripheral) {
        Task {
            guard p === device else { return }
            do {
                // A release-only write can trigger iOS bonding without firing a shot.
                try await send(.shutterUp)
                guard p === device else { return }
                try await send(.focusUp)
                guard p === device else { return }
                setupTimeout?.cancel()
                connecting = false
                ready = true
                message = "Connected. Test focus before shooting."
            } catch {
                if p === device { disconnect("Check pairing and Bluetooth Rmt Ctrl. " + error.localizedDescription) }
            }
        }
    }

    func send(_ key: RemoteKey, afOn: Bool = false) async throws {
        if let id = wifiID {
            guard ready, !afOn else { throw LinkError(message: "Wi-Fi uses half-press focus.") }
            let ok = await Task.detached(priority: .userInitiated) { PawKey(id, Int32(key.rawValue)) }.value
            guard ok == 1, id == wifiID else {
                throw LinkError(message: "Camera rejected a Wi-Fi command. Check shutter and camera settings.")
            }
            return
        }
        guard let p = device, p.state == .connected, let command, pending == nil else {
            throw LinkError(message: "Remote unavailable. Check the camera and reconnect.")
        }
        if command.properties.contains(.write) {
            try await withCheckedThrowingContinuation { (reply: CheckedContinuation<Void, Error>) in
                pending = reply
                let seconds = connecting ? 45 : 3
                timeout = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
                    // Drop the link so a late reply cannot acknowledge the next command.
                    self?.disconnect("No camera reply. Check the shutter and reconnect.")
                }
                p.writeValue(key.packet(afOn: afOn), for: command, type: .withResponse)
            }
        } else {
            guard p.canSendWriteWithoutResponse else {
                throw LinkError(message: "Camera busy. Check the shutter and reconnect.")
            }
            p.writeValue(key.packet(afOn: afOn), for: command, type: .withoutResponse)
        }
    }

    private func finish(_ error: Error?) {
        timeout?.cancel()
        let reply = pending
        pending = nil
        if let error { reply?.resume(throwing: error) } else { reply?.resume() }
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        if p === device && c === command { finish(error) }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard p === device, c === status, error == nil, let data = c.value, data.count >= 3 else { return }
        let bytes = Array(data)
        let active = bytes[2] & 0x20 != 0
        if bytes[1] == 0x3f { focus = active }
        if bytes[1] == 0xa0 {
            if active && !shutterOpen { shutterSignals += 1 }
            shutterOpen = active
        }
    }
}
