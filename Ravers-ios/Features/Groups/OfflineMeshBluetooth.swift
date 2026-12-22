//
//  OfflineMeshBluetooth.swift
//  The mesh's Bluetooth LE radio, the same service Android uses (docs/offline-mesh-protocol.md section 2).
//  Every phone advertises and scans. One write or notification carries one packet. Both sides of a link can
//  send, so it's enough that either phone finds the other. Separate from SquadBluetooth (iPhone groups),
//  which keeps running as before.
//

@preconcurrency import CoreBluetooth
import Foundation

@MainActor
final class OfflineMeshBluetooth: NSObject, OfflineMeshRadio {
    static let service = CBUUID(string: "54706F32-30DF-476B-8766-B86B061FF57B")
    static let characteristic = CBUUID(string: "86ABEA39-66C7-4391-AFEB-AB3458FD878F")
    private static let maxCentralLinks = 4
    private static let maxQueuedBytes = 2_000_000

    weak var mesh: OfflineMesh?

    private final class Link {
        var queue: [Data] = []
        /// Pieces of photos and voice notes: they go when no message is waiting.
        var mediaQueue: [Data] = []
        var queued = 0
        var peripheral: CBPeripheral?
        var remote: CBCharacteristic?
        var central: CBCentral?
        /// Android's mesh id from its advert: only used to avoid a second link to the same phone.
        var peer: Data?
        var open = false
        /// Waiting for a phone to come back into range. iOS keeps this going while the app is paused.
        var waiting = false
    }

    private var centralManager: CBCentralManager?
    private var peripheralManager: CBPeripheralManager?
    private var local: CBMutableCharacteristic?
    private var links: [String: Link] = [:]
    private var tried: [UUID: Date] = [:]
    private var running = false
    private var inBackground = false
    private(set) var restored = false
    /// What iOS kept while the app was closed, used once Bluetooth is ready.
    private var keptPeripherals: [CBPeripheral] = []
    private var keptLocal: CBMutableCharacteristic?

    var access: OfflineRadioAccess {
        switch CBManager.authorization {
        case .denied, .restricted: .notAllowed
        default: centralManager?.state == .poweredOff ? .off : .ready
        }
    }

    private func makeManagers() {
        if centralManager == nil {
            centralManager = CBCentralManager(delegate: self, queue: nil, options: [CBCentralManagerOptionRestoreIdentifierKey: "in.ravers.offline.central"])
        }
        if peripheralManager == nil {
            peripheralManager = CBPeripheralManager(delegate: self, queue: nil, options: [CBPeripheralManagerOptionRestoreIdentifierKey: "in.ravers.offline.peripheral"])
        }
    }

    /// Shows iOS's Bluetooth question if it hasn't been answered.
    func ask() { makeManagers() }

    func background(_ on: Bool) {
        inBackground = on
        rescan()
    }

    // MARK: OfflineMeshRadio

    func start() {
        guard !running else { return }
        running = true
        // Created on first use, so nobody is asked for Bluetooth before it's needed.
        makeManagers()
        scan()
        publish()
    }

    func stop() {
        running = false
        if centralManager?.state == .poweredOn { centralManager?.stopScan() }
        if peripheralManager?.state == .poweredOn {
            peripheralManager?.stopAdvertising()
            peripheralManager?.removeAllServices()
        }
        local = nil
        for link in links.values { if let p = link.peripheral { centralManager?.cancelPeripheralConnection(p) } }
        links = [:]
        tried = [:]
    }

    func limit(_ link: String) -> Int {
        guard let l = links[link] else { return 0 }
        return l.peripheral?.maximumWriteValueLength(for: .withoutResponse) ?? l.central?.maximumUpdateValueLength ?? 0
    }

    func send(_ frames: [[UInt8]], on link: String, media: Bool) {
        guard let l = links[link], l.open else { return }
        let bytes = frames.reduce(0) { $0 + $1.count }
        guard l.queued + bytes <= Self.maxQueuedBytes else { return }
        if media { l.mediaQueue += frames.map { Data($0) } } else { l.queue += frames.map { Data($0) } }
        l.queued += bytes
        pump(l)
    }

    // MARK: Links

    /// Sends what the radio will take now; the rest go when it says it's ready.
    private func pump(_ l: Link) {
        while let next = l.queue.first ?? l.mediaQueue.first {
            if let p = l.peripheral, let c = l.remote {
                guard p.state == .connected, p.canSendWriteWithoutResponse else { return }
                p.writeValue(next, for: c, type: .withoutResponse)
            } else if let c = l.central, let local, let pm = peripheralManager {
                guard pm.updateValue(next, for: local, onSubscribedCentrals: [c]) else { return }
            } else { return }
            if l.queue.isEmpty { l.mediaQueue.removeFirst() } else { l.queue.removeFirst() }
            l.queued -= next.count
        }
    }

    private func opened(_ id: String) {
        guard running, let l = links[id], !l.open else { return }
        l.open = true
        l.waiting = false
        mesh?.connected(id)
    }

    private func gone(_ id: String) {
        guard let l = links.removeValue(forKey: id) else { return }
        if l.open { mesh?.disconnected(id) }
    }

    private static func id(_ p: CBPeripheral) -> String { "mesh:c:" + p.identifier.uuidString }
    private static func id(_ c: CBCentral) -> String { "mesh:p:" + c.identifier.uuidString }

    // MARK: Central side

    private func scan() {
        guard running, let m = centralManager, m.state == .poweredOn, !m.isScanning else { return }
        m.scanForPeripherals(withServices: [Self.service], options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    /// In the background iOS reports each phone once per scan, so a new scan is the only way to hear of it again.
    private func rescan() {
        guard running, let m = centralManager, m.state == .poweredOn else { return }
        if m.isScanning { m.stopScan() }
        scan()
    }

    /// In the background a lost phone is waited for: iOS wakes the app when it is back in range.
    private func lost(_ p: CBPeripheral) {
        gone(Self.id(p))
        guard running, inBackground else { return }
        if links.values.filter({ $0.waiting }).count < Self.maxCentralLinks {
            let link = Link()
            link.peripheral = p
            link.waiting = true
            links[Self.id(p)] = link
            p.delegate = self
            centralManager?.connect(p)
        }
        rescan()
    }

    /// Phones iOS was still connected to when it closed the app.
    private func adopt() {
        for p in keptPeripherals where links[Self.id(p)] == nil {
            let link = Link()
            link.peripheral = p
            link.waiting = p.state != .connected
            links[Self.id(p)] = link
            p.delegate = self
            if p.state == .connected { p.discoverServices([Self.service]) } else { centralManager?.connect(p) }
        }
        keptPeripherals = []
    }

    private func discovered(_ p: CBPeripheral, _ ad: [String: Any]) {
        let id = Self.id(p)
        let peer = (ad[CBAdvertisementDataServiceDataKey] as? [CBUUID: Data])?[Self.service]
        guard running, links[id] == nil, peer == nil || !links.values.contains(where: { $0.peer == peer }),
              links.values.filter({ $0.peripheral != nil && !$0.waiting }).count < Self.maxCentralLinks,
              (tried[p.identifier] ?? .distantPast) < Date.now.addingTimeInterval(-10) else { return }
        tried[p.identifier] = .now
        let link = Link()
        link.peripheral = p
        link.peer = peer
        links[id] = link
        p.delegate = self
        centralManager?.connect(p)
        // CoreBluetooth never gives up on a connection by itself.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard let self, let l = self.links[id], l === link, !l.open else { return }
            if self.inBackground { l.waiting = true; return }
            self.links[id] = nil
            self.centralManager?.cancelPeripheralConnection(p)
        }
    }

    // MARK: Peripheral side

    private func subscribed(_ central: CBCentral) {
        let id = Self.id(central)
        gone(id)
        let link = Link()
        link.central = central
        links[id] = link
        opened(id)
    }

    private func publish() {
        guard running, let pm = peripheralManager, pm.state == .poweredOn, local == nil else { return }
        let c = CBMutableCharacteristic(type: Self.characteristic, properties: [.read, .write, .writeWithoutResponse, .notify],
                                        value: nil, permissions: [.readable, .writeable])
        let s = CBMutableService(type: Self.service, primary: true)
        s.characteristics = [c]
        local = c
        pm.removeAllServices()
        pm.add(s)
    }

    /// A long write arrives as several requests with growing offsets: join them back into one packet.
    static func joined(_ parts: [(offset: Int, value: Data)]) -> [[UInt8]] {
        var out: [[UInt8]] = []
        for p in parts {
            if p.offset > 0, let last = out.last, last.count == p.offset { out[out.count - 1] += Array(p.value) }
            else if p.offset == 0 { out.append(Array(p.value)) }
        }
        return out
    }
}

// MARK: - CoreBluetooth delegates (main queue)

extension OfflineMeshBluetooth: CBCentralManagerDelegate, CBPeripheralDelegate, CBPeripheralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            if central.state == .poweredOn {
                if running { adopt() }
                scan()
            } else {
                for (id, l) in links where l.peripheral != nil { gone(id) }
            }
            mesh?.accessChanged()
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        MainActor.assumeIsolated {
            restored = true
            keptPeripherals = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, willRestoreState dict: [String: Any]) {
        MainActor.assumeIsolated {
            restored = true
            let services = dict[CBPeripheralManagerRestoredStateServicesKey] as? [CBMutableService] ?? []
            keptLocal = services.first { $0.uuid == Self.service }?.characteristics?
                .first { $0.uuid == Self.characteristic } as? CBMutableCharacteristic
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        MainActor.assumeIsolated { discovered(peripheral, advertisementData) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            guard links[Self.id(peripheral)] != nil else { return central.cancelPeripheralConnection(peripheral) }
            peripheral.discoverServices([Self.service])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { gone(Self.id(peripheral)); if inBackground { rescan() } }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { lost(peripheral) }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            guard let s = peripheral.services?.first(where: { $0.uuid == Self.service }) else {
                centralManager?.cancelPeripheralConnection(peripheral)
                return
            }
            peripheral.discoverCharacteristics([Self.characteristic], for: s)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            guard let link = links[Self.id(peripheral)],
                  let c = service.characteristics?.first(where: { $0.uuid == Self.characteristic }) else {
                centralManager?.cancelPeripheralConnection(peripheral)
                return
            }
            link.remote = c
            peripheral.setNotifyValue(true, for: c)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard characteristic.uuid == Self.characteristic else { return }
            if characteristic.isNotifying { opened(Self.id(peripheral)) } else { centralManager?.cancelPeripheralConnection(peripheral) }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard characteristic.uuid == Self.characteristic, let value = characteristic.value else { return }
            mesh?.received(Array(value), on: Self.id(peripheral))
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        // The other phone stopped its mesh (or restarted it): start again from a fresh connection.
        MainActor.assumeIsolated {
            if invalidatedServices.contains(where: { $0.uuid == Self.service }) { centralManager?.cancelPeripheralConnection(peripheral) }
        }
    }

    nonisolated func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        MainActor.assumeIsolated { if let l = links[Self.id(peripheral)] { pump(l) } }
    }

    nonisolated func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        MainActor.assumeIsolated {
            local = nil
            if peripheral.state == .poweredOn {
                guard running, let kept = keptLocal else { publish(); return }
                // Still published from before iOS closed the app, with the phones that were listening.
                keptLocal = nil
                local = kept
                if !peripheral.isAdvertising { peripheral.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [Self.service]]) }
                for central in kept.subscribedCentrals ?? [] { subscribed(central) }
            } else {
                for (id, l) in links where l.central != nil { gone(id) }
            }
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            guard running, error == nil else { local = nil; return }
            peripheral.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [Self.service]])
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        MainActor.assumeIsolated {
            guard running, characteristic.uuid == Self.characteristic else { return }
            subscribed(central)
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        MainActor.assumeIsolated { gone(Self.id(central)) }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        MainActor.assumeIsolated {
            request.value = Data()
            peripheral.respond(to: request, withResult: .success)
        }
    }

    nonisolated func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        MainActor.assumeIsolated {
            guard let first = requests.first else { return }
            let parts = requests.filter { $0.characteristic.uuid == Self.characteristic }.map { (offset: $0.offset, value: $0.value ?? Data()) }
            for packet in Self.joined(parts) { mesh?.received(packet, on: Self.id(first.central)) }
            peripheral.respond(to: first, withResult: .success)
        }
    }

    nonisolated func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        MainActor.assumeIsolated { for l in links.values where l.central != nil { pump(l) } }
    }
}
