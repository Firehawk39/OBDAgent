import Foundation
#if canImport(CoreBluetooth)
import CoreBluetooth

public struct BLEAdapterProfile {
    public let serviceUUID: CBUUID
    public let readUUID: CBUUID
    public let writeUUID: CBUUID

    public static let knownProfiles: [BLEAdapterProfile] = [
        BLEAdapterProfile(
            serviceUUID: CBUUID(string: "0000fff0-0000-1000-8000-00805f9b34fb"),
            readUUID: CBUUID(string: "0000fff1-0000-1000-8000-00805f9b34fb"),
            writeUUID: CBUUID(string: "0000fff2-0000-1000-8000-00805f9b34fb")
        ),
        BLEAdapterProfile(
            serviceUUID: CBUUID(string: "0000fee0-0000-1000-8000-00805f9b34fb"),
            readUUID: CBUUID(string: "0000fee1-0000-1000-8000-00805f9b34fb"),
            writeUUID: CBUUID(string: "0000fee2-0000-1000-8000-00805f9b34fb")
        ),
        BLEAdapterProfile(
            serviceUUID: CBUUID(string: "FFE0"),
            readUUID: CBUUID(string: "FFE1"),
            writeUUID: CBUUID(string: "FFE1")
        ),
        BLEAdapterProfile(
            serviceUUID: CBUUID(string: "18F0"),
            readUUID: CBUUID(string: "2AF0"),
            writeUUID: CBUUID(string: "2AF1")
        ),
        BLEAdapterProfile(
            serviceUUID: CBUUID(string: "e47c8027-cca1-4e3b-981f-bdc47abeb5b5"),
            readUUID: CBUUID(string: "1cce1ea8-bd34-4813-a00a-c76e028fadcb"),
            writeUUID: CBUUID(string: "cacc07ff-ffff-4c48-8fae-a9ef71b75e26")
        )
    ]
}

public final class BLETransport: NSObject, OBDTransport {
    private let bleQueue = DispatchQueue(label: "com.carobd.ble")
    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var readChar: CBCharacteristic?
    private var writeChar: CBCharacteristic?

    private let targetNameSubstring: String?
    private var connectContinuation: CheckedContinuation<Void, Error>?
    private var responseContinuation: CheckedContinuation<String, Error>?
    private var timeoutWorkItem: DispatchWorkItem?
    private var receiveBuffer = ""

    public private(set) var isConnected: Bool = false

    public init(targetNameSubstring: String? = nil) {
        self.targetNameSubstring = targetNameSubstring
        super.init()
        self.central = CBCentralManager(delegate: self, queue: bleQueue)
    }

    public func connect() async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            bleQueue.async {
                self.connectContinuation = cont
                if self.central.state == .poweredOn {
                    self.startScan()
                }
            }
        }
    }

    public func disconnect() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            bleQueue.async {
                self.timeoutWorkItem?.cancel()
                self.timeoutWorkItem = nil
                self.finishResponse(with: .failure(OBDTransportError.notConnected))
                if let p = self.peripheral {
                    self.central.cancelPeripheralConnection(p)
                }
                self.peripheral = nil
                self.readChar = nil
                self.writeChar = nil
                self.isConnected = false
                cont.resume()
            }
        }
    }

    public func sendAndReceive(_ command: String, timeout: TimeInterval = 5.0) async throws -> String {
        let payload = command.trimmingCharacters(in: .whitespacesAndNewlines) + "\r"
        guard let data = payload.data(using: .ascii) else {
            throw OBDTransportError.writeFailed("ASCII encoding failed")
        }

        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
            bleQueue.async {
                guard self.isConnected, let p = self.peripheral, let w = self.writeChar else {
                    cont.resume(throwing: OBDTransportError.notConnected)
                    return
                }

                self.receiveBuffer = ""
                self.responseContinuation = cont

                let timer = DispatchWorkItem { [weak self] in
                    self?.finishResponse(with: .failure(OBDTransportError.timeout))
                }
                self.timeoutWorkItem = timer
                self.bleQueue.asyncAfter(deadline: .now() + timeout, execute: timer)

                let writeType: CBCharacteristicWriteType = w.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
                let mtu = max(20, p.maximumWriteValueLength(for: writeType))
                var offset = 0
                while offset < data.count {
                    let end = min(offset + mtu, data.count)
                    p.writeValue(data.subdata(in: offset..<end), for: w, type: writeType)
                    offset = end
                }
            }
        }
    }

    private func startScan() {
        let services = BLEAdapterProfile.knownProfiles.map(\.serviceUUID)
        central.scanForPeripherals(withServices: services, options: nil)
    }

    private func finishConnect(with result: Result<Void, Error>) {
        guard let cont = connectContinuation else { return }
        connectContinuation = nil
        switch result {
        case .success: cont.resume()
        case .failure(let err): cont.resume(throwing: err)
        }
    }

    private func finishResponse(with result: Result<String, Error>) {
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        guard let cont = responseContinuation else { return }
        responseContinuation = nil
        switch result {
        case .success(let text): cont.resume(returning: text)
        case .failure(let err): cont.resume(throwing: err)
        }
    }
}

extension BLETransport: CBCentralManagerDelegate, CBPeripheralDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn, connectContinuation != nil {
            startScan()
        } else if central.state == .unauthorized || central.state == .poweredOff || central.state == .unsupported {
            finishConnect(with: .failure(OBDTransportError.connectionFailed("Bluetooth state: \(central.state.rawValue)")))
        }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        if let filter = targetNameSubstring, !(peripheral.name ?? "").localizedCaseInsensitiveContains(filter) {
            return
        }
        central.stopScan()
        self.peripheral = peripheral
        peripheral.delegate = self
        central.connect(peripheral, options: nil)
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices(BLEAdapterProfile.knownProfiles.map(\.serviceUUID))
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        finishConnect(with: .failure(OBDTransportError.connectionFailed(error?.localizedDescription ?? "Failed to connect")))
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        isConnected = false
        finishResponse(with: .failure(OBDTransportError.notConnected))
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = peripheral.services else { return }
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let chars = service.characteristics else { return }
        for char in chars {
            if char.properties.contains(.notify) || char.properties.contains(.indicate) {
                readChar = char
                peripheral.setNotifyValue(true, for: char)
            }
            if char.properties.contains(.write) || char.properties.contains(.writeWithoutResponse) {
                writeChar = char
            }
        }
        if readChar != nil && writeChar != nil && !isConnected {
            isConnected = true
            finishConnect(with: .success(()))
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value, let chunk = String(data: data, encoding: .ascii) else { return }
        receiveBuffer.append(chunk)
        if receiveBuffer.contains(">") {
            let full = receiveBuffer
            receiveBuffer = ""
            finishResponse(with: .success(full))
        }
    }
}
#endif
