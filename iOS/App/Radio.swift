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

    @Published var rr = IntervalWindow()
    @Published var battery = "Nicht empfangen"
    @Published var tentativeBattery = "–"
    @Published var channels = Set<String>()
    @Published var helloOK = false
    @Published var commandStatus = "Warte auf FD4B"
    @Published var pages = "–"
    @Published var history = [Sample]()
    @Published var sensor = "Keine unterstützte Serie"
    @Published var counts = [String:Int]()
    @Published var corrupt = 0
    @Published var busy = false
    @Published var previewStarted = false
    private var streams = [String:V5Stream]()
    private var writer: CBCharacteristic?
    private var request: V5Request?
    private var sequence: UInt8 = 0
    private var timer: DispatchWorkItem?
    private var seen = Set<String>()
    private let notifyIDs = ["FD4B0003","FD4B0004","FD4B0005","FD4B0007"]

    private func channel(_ c: CBCharacteristic) -> String? {
        let id = String(c.uuid.uuidString.prefix(8))
        guard c.service?.uuid == strap,
              c.uuid.uuidString == id + "-CCE1-4033-93CE-002D5875F58A" else { return nil }
        return id
    }

    private func clearSession() {
        timer?.cancel()
        writer = nil
        streams = [:]
        channels = []
        helloOK = false
        request = nil
        sequence = 0
        busy = false
        previewStarted = false
        commandStatus = "Warte auf FD4B"
        battery = "Nicht empfangen"
        tentativeBattery = "–"
        rr = IntervalWindow()
        pages = "–"
        sensor = "Keine unterstützte Serie"
        counts = [:]
        corrupt = 0
        history = []
        seen = []
    }

    var canQuery: Bool {
        online && !busy && writer != nil && channels.contains("FD4B0003")
    }

    func send(_ op: V5Request) {
        guard canQuery, let p = selected, let c = writer, c.properties.contains(.write),
              op == .hello ? !helloOK : helloOK else { return }
        if op == .preview {
            guard !previewStarted, channels.contains("FD4B0005") else { return }
            previewStarted = true
        }
        sequence = op == .hello ? 1 : sequence &+ 1
        request = op
        busy = true
        commandStatus = "Anfrage \(op.rawValue) · warte auf Antwort"
        log(commandStatus)
        p.writeValue(op.frame(sequence: sequence), for: c, type: .withResponse)
        let timeout = DispatchWorkItem { [weak self] in
            self?.finish("Keine passende Antwort · \(op.rawValue)")
        }
        timer = timeout
        DispatchQueue.main.asyncAfter(deadline: .now()+12, execute: timeout)
    }

    private func finish(_ message: String) {
        timer?.cancel()
        request = nil
        busy = false
        commandStatus = message
        log(message)
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
        guard selected === p, c === writer, let error else { return }
        finish(error.localizedDescription)
    }

    private func consume(_ body: [UInt8], on id: String) {
        guard let type = body.first else { return }
        counts["\(id) · Typ \(type)", default: 0] += 1
        if let op = request, let reply = Reply(body, request: op, sequence: sequence) {
            if reply.code == 2 { return }
            guard reply.code == 1 else {
                finish("Befehl \(op.rawValue) · Ergebnis \(reply.code)")
                return
            }
            switch op {
            case .hello: helloOK = true
            case .battery:
                tentativeBattery = reply.batteryTenths.map { "\(Double($0)/10) %" } ?? "Format unbekannt"
            case .range: pages = reply.pages ?? "Format unbekannt"
            case .preview: break
            }
            finish("Antwort \(op.rawValue) · Status 1")
        }
        guard let sample = Sample(body) else { return }
        if let value = sample.sensor { sensor = value }
        guard type == 47 || type == 52, history.count < 1500,
              seen.insert(sample.id).inserted else { return }
        history.append(sample)
    }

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
        clearSession()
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
            if let key = channel(c) {
                if key == "FD4B0002", !flags.contains(.write) { commandStatus = "Kein bestätigtes Schreiben über FD4B0002" }
                if key == "FD4B0002", flags.contains(.write) {
                    writer = c
                    commandStatus = "FD4B · manuelle Abfragen"
                }
                if notifyIDs.contains(key), flags.contains(.notify) {
                    p.setNotifyValue(true, for: c)
                }
            }
            if service.uuid.uuidString == "180F", ["2A19","2BED"].contains(id) {
                if flags.contains(.read) { p.readValue(for: c) }
                if flags.contains(.notify) || flags.contains(.indicate) { p.setNotifyValue(true, for: c) }
            }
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
        guard selected === p else { return }
        if let key = channel(c) {
            if c.isNotifying { channels.insert(key) } else { channels.remove(key) }
            log(key + (error?.localizedDescription ?? (c.isNotifying ? " aktiv" : " aus")))
        }
        guard c.uuid == hr else { return }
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
            if c.uuid == hr { rr.receive(nil, at: Date()); pulse = nil; feed = error.localizedDescription }
            return
        }
        guard let data = c.value else { return }
        if diagnosis {
            let hex = data.prefix(32).map { String(format:"%02X", $0) }.joined(separator:" ")
            log("\(c.uuid) · \(AnalysisProfile.standard.summary(data)) · \(hex)")
        }
        if let key = channel(c) {
            let packets = streams[key, default: V5Stream()].receive(data)
            corrupt = streams.values.reduce(0) { $0 + $1.rejected }
            for packet in packets { consume(packet, on: key) }
        } else if c.service?.uuid.uuidString == "180F", let level = standardBattery(c.uuid.uuidString, Array(data)) {
            battery = "\(level) % · \(c.uuid.uuidString)"
        } else if c.uuid == hr {
            pulse = Measurement(data)
            let received = Date()
            rr.receive(pulse, at: received)
            last = received
            feed = pulse == nil ? "Kontakt oder Datenformat prüfen" : "Live · Bluetooth 2A37"
        } else if let key = fields[c.uuid.uuidString], let value = String(data:data, encoding:.utf8) {
            info[key] = value.trimmingCharacters(in: .controlCharacters)
        }
    }
}
