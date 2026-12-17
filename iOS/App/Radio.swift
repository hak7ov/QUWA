import CoreBluetooth
import Foundation
import Combine

private let strap = CBUUID(string: "FD4B0001-CCE1-4033-93CE-002D5875F58A")
private let hr = CBUUID(string: "2A37")
private let fields = ["2A24":"Modell", "2A26":"Firmware", "2A27":"Hardware", "2A28":"Software", "2A29":"Hersteller"]

final class Radio: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var status = "Bluetooth wird geprüft"
    @Published var devices = [CBPeripheral]()
    @Published var selected: CBPeripheral?
    @Published var online = false
    @Published var scanning = false
    @Published var ready = false
    @Published var info = [String:String]()
    @Published var gatt = [String]()
    @Published var events = [String]()
    @Published var pulse: Measurement?
    @Published var last: Date?
    @Published var feed = "Keine Messung"
    @Published var diagnosis = false {
        didSet { if !diagnosis { events.removeAll() } }
    }
    private var central: CBCentralManager!
    private var candidates = Set<UUID>()
    private var deadline: DispatchWorkItem?
    private var pending = 0
    private var foundHR = false
    private var incomplete = false

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }
    func log(_ message: String) {
        guard diagnosis else { return }
        events = Array((["\(Date().formatted(date: .omitted, time: .standard))  \(message)"] + events).prefix(60))
    }
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        ready = central.state == .poweredOn
        if !ready {
            reset()
            devices = []
        }
        switch central.state {
        case .poweredOn: status = "Bereit zur Suche"
        case .unauthorized: status = "Bluetooth in den Einstellungen für QUWA erlauben"
        case .poweredOff: status = "Bluetooth einschalten"
        case .unsupported: status = "Bluetooth LE nicht verfügbar"
        default: status = "Bluetooth wird vorbereitet"
        }
    }
    func scan() {
        guard ready, selected == nil else { return }
        devices = []
        candidates = []
        scanning = true
        status = "Suche nach WHOOP …"
        central.scanForPeripherals(withServices: nil)
        let task = DispatchWorkItem { [weak self] in self?.stop() }
        deadline = task
        DispatchQueue.main.asyncAfter(deadline: .now()+15, execute: task)
    }
    func stop() {
        deadline?.cancel()
        central.stopScan()
        scanning = false
        status = devices.isEmpty ? "Kein WHOOP gefunden. Kopplungsmodus prüfen." : "Gerät auswählen"
    }
    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData ad: [String:Any], rssi RSSI: NSNumber) {
        let ids = (ad[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []) +
                  (ad[CBAdvertisementDataOverflowServiceUUIDsKey] as? [CBUUID] ?? [])
        let name = ad[CBAdvertisementDataLocalNameKey] as? String ?? p.name ?? ""
        guard scanning, ids.contains(strap) || name.uppercased().contains("WHOOP"),
              candidates.insert(p.identifier).inserted else { return }
        devices.append(p)
    }
    func connect(_ p: CBPeripheral) {
        guard ready, selected == nil else { return }
        stop()
        events = []
        selected = p
        status = "Verbinde …"
        central.connect(p)
        let task = DispatchWorkItem { [weak self] in
            guard let self, self.selected === p, !self.online else { return }
            self.disconnect()
            self.status = "Zeitüberschreitung"
        }
        deadline = task
        DispatchQueue.main.asyncAfter(deadline: .now()+20, execute: task)
    }
    func disconnect() {
        if let p = selected { central.cancelPeripheralConnection(p) }
        reset()
        status = "Getrennt"
    }
    private func reset() {
        deadline?.cancel()
        selected?.delegate = nil
        selected = nil
        scanning = false
        online = false
        info = [:]
        gatt = []
        pulse = nil
        last = nil
        foundHR = false
        incomplete = false
        pending = 0
        feed = "Keine Messung"
    }
    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        guard selected === p else { return }
        reset()
        status = error?.localizedDescription ?? "Verbindung fehlgeschlagen"
    }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard selected === p else { return }
        reset()
        status = error?.localizedDescription ?? "Verbindung beendet"
    }
    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        guard selected === p else { return }
        deadline?.cancel()
        online = true
        status = "Verbunden"
        feed = "Prüfe Dienste …"
        p.delegate = self
        p.discoverServices(nil)
    }
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard selected === p else { return }
        guard error == nil, let services = p.services, !services.isEmpty else {
            feed = error?.localizedDescription ?? "Keine Dienste gefunden"
            return
        }
        info["Familie"] = services.contains { $0.uuid == strap } ? "WHOOP 5.0 / MG (FD4B)" : "Unbestätigt"
        pending = services.count
        for service in services {
            gatt.append("Dienst " + service.uuid.uuidString)
            p.discoverCharacteristics(nil, for: service)
        }
    }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard selected === p else { return }
        defer {
            pending -= 1
            if pending == 0 && !foundHR {
                feed = incomplete ? "Dienste nur teilweise lesbar" : "Kein Live-Puls. HR Broadcast am WHOOP prüfen und neu verbinden."
            }
        }
        if let error { incomplete = true; log(error.localizedDescription); return }
        for c in service.characteristics ?? [] {
            let id = c.uuid.uuidString
            let flags = c.properties
            let labels: [(CBCharacteristicProperties,String)] = [(.read,"R"),(.notify,"N"),(.indicate,"I"),(.write,"W"),(.writeWithoutResponse,"W0")]
            let rights = labels.filter { flags.contains($0.0) }.map { $0.1 }.joined(separator:" ")
            gatt.append("\(service.uuid.uuidString) / \(id)  \(rights)")
            if service.uuid.uuidString == "180A", fields[id] != nil, flags.contains(.read) {
                p.readValue(for: c)
            }
            if service.uuid.uuidString == "180D", c.uuid == hr,
               flags.contains(.notify) || flags.contains(.indicate) {
                foundHR = true
                feed = "Warte auf Pulssignal"
                p.setNotifyValue(true, for: c)
            }
        }
    }
    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
        guard selected === p, c.uuid == hr else { return }
        if !c.isNotifying || error != nil {
            pulse = nil
            feed = error?.localizedDescription ?? "Pulssignal beendet"
        }
        log(feed)
    }
    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard selected === p else { return }
        if let error {
            log("\(c.uuid) \(error.localizedDescription)")
            if c.uuid == hr { pulse = nil; feed = error.localizedDescription }
            return
        }
        guard let data = c.value else { return }
        if diagnosis {
            let hex = data.prefix(32).map { String(format:"%02X", $0) }.joined(separator:" ")
            log("\(c.uuid) · \(AnalysisProfile.standard.summary(data)) · \(hex)")
        }
        if c.uuid == hr {
            pulse = Measurement(data)
            last = Date()
            feed = pulse == nil ? "Kontakt oder Datenformat prüfen" : "Live · Bluetooth 2A37"
        } else if let key = fields[c.uuid.uuidString], let value = String(data:data, encoding:.utf8) {
            info[key] = value.trimmingCharacters(in: .controlCharacters)
        }
    }
}
