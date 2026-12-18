import Foundation

// NOOP docs/PROTOCOL.md §2.2. Only these requests may reach the BLE writer.
enum V5Request: UInt8, CaseIterable {
    case hello = 145, battery = 26, range = 34, preview = 22

    func frame(sequence: UInt8) -> Data {
        let body: [UInt8] = [35, sequence, rawValue, self == .hello ? 1 : 0]
        return Data([0xaa,1,8,0,0,1,0xe6,0x71] + body + little(crc32(body)))
    }
}

private func little(_ n: UInt32) -> [UInt8] {
    [0,8,16,24].map { UInt8(truncatingIfNeeded: n >> $0) }
}

private func crc32(_ bytes: [UInt8]) -> UInt32 {
    var c = UInt32.max
    for byte in bytes {
        c ^= UInt32(byte)
        for _ in 0..<8 { c = (c >> 1) ^ (c & 1 == 1 ? 0xedb88320 : 0) }
    }
    return ~c
}

private func word(_ p: [UInt8], _ i: Int) -> Int {
    Int(p[i]) + 256 * Int(p[i+1])
}

struct V5Stream {
    private var bytes = [UInt8]()
    private(set) var rejected = 0

    mutating func receive(_ data: Data) -> [[UInt8]] {
        bytes.append(contentsOf: data)
        var result = [[UInt8]]()
        var i = 0
        while i + 8 <= bytes.count {
            guard bytes[i] == 0xaa, bytes[i+1] == 1 else { i += 1; continue }
            var crc = UInt16.max
            for b in bytes[i..<(i+6)] {
                crc ^= UInt16(b)
                for _ in 0..<8 { crc = (crc >> 1) ^ (crc & 1 == 1 ? 0xa001 : 0) }
            }
            let length = word(bytes,i+2)
            guard Int(crc) == word(bytes,i+6), (5...16384).contains(length) else {
                rejected += 1
                i += 1
                continue
            }
            let end = i + 8 + length
            guard end <= bytes.count else { break }
            let body = Array(bytes[(i+8)..<(end-4)])
            if little(crc32(body)).elementsEqual(bytes[(end-4)..<end]) {
                result.append(body)
            } else { rejected += 1 }
            i = end
        }
        bytes.removeFirst(i)
        return result
    }
}

struct IntervalWindow {
    struct Reading {
        let ms: Double
        let time: Date
        let count: Int
        let pairs: Int

        func stale(at now: Date) -> Bool {
            now.timeIntervalSince(time) >= 30
        }
    }

    private struct Entry {
        let time: Date
        let ms: Double
        let followsPrevious: Bool
    }

    private var entries = [Entry]()
    private var interrupted = true
    private(set) var latest: Reading?
    private(set) var missing = 0
    private(set) var invalidPackets = 0
    private(set) var rejected = 0
    private(set) var accepted = 0
    private(set) var gaps = 0
    var lastRR: Date? { entries.last?.time }

    // Only the RR field of 2A37 supplies samples. A missing field breaks
    // adjacency, but previously measured pairs remain useful.
    mutating func receive(_ measurement: Measurement?, at time: Date) {
        guard let measurement else {
            invalidPackets += 1
            interrupted = true
            return
        }
        add(measurement.intervals, at: time)
    }

    private func recent(at time: Date) -> ArraySlice<Entry> {
        entries.drop(while: { time.timeIntervalSince($0.time) >= 120 })
    }

    func coverage(at time: Date) -> (count: Int, pairs: Int, sum: Double) {
        let active = recent(at: time)
        var sum = 0.0
        var pairs = 0
        for (a, b) in zip(active, active.dropFirst()) where b.followsPrevious {
            let delta = b.ms - a.ms
            sum += delta * delta
            pairs += 1
        }
        return (active.count, pairs, sum)
    }

    mutating func add(_ ticks: [Int], at time: Date) {
        guard !ticks.isEmpty else {
            missing += 1
            interrupted = true
            return
        }
        if let lastRR, time.timeIntervalSince(lastRR) > 5 { interrupted = true }
        entries = Array(recent(at: time))
        var newPair = false
        for tick in ticks {
            let ms = Double(tick) * 1000 / 1024
            guard (300...2000).contains(ms) else {
                rejected += 1
                interrupted = true
                continue
            }
            if interrupted && accepted > 0 { gaps += 1 }
            let connected = !interrupted && !entries.isEmpty
            entries.append(Entry(time: time, ms: ms, followsPrevious: connected))
            accepted += 1
            newPair = newPair || connected
            interrupted = false
        }
        entries = Array(entries.suffix(60))
        let stats = coverage(at: time)
        guard newPair, stats.count >= 30, stats.pairs >= 15 else { return }
        latest = Reading(ms: sqrt(stats.sum / Double(stats.pairs)), time: time,
                         count: stats.count, pairs: stats.pairs)
    }
}

func standardBattery(_ id: String, _ b: [UInt8]) -> Int? {
    let i: Int
    if id == "2A19", b.count == 1 { i = 0 }
    else if id == "2BED", b.count >= 4, b[0] & 2 != 0 { i = b[0] & 1 == 0 ? 3 : 5 }
    else { return nil }
    guard i < b.count, b[i] <= 100 else { return nil }
    return Int(b[i])
}

// Goose ba9ae02 protocol.rs and export.rs: HR marker is a candidate only.
struct Sample: Identifiable {
    let id: String
    let time: Date
    let kind: Int
    let candidate: Int?
    let sensor: String?
    init?(_ p: [UInt8]) {
        guard p.count >= 13, [40,43,47,51,52].contains(p[0]) else { return nil }
        let k = Int(p[1])
        kind = k
        let stamp = word(p,7) + 65536 * word(p,9)
        time = Date(timeIntervalSince1970: Double(stamp))
        id = p.prefix(13).map { String($0) }.joined(separator: ".")
        if let offset = [7:27,9:17,12:17,18:14,24:17][k], p.count > offset,
           (25...240).contains(p[offset]) { candidate = Int(p[offset]) }
        else { candidate = nil }
        if k == 17, p.count >= 26, word(p,24) > 0, 26 + word(p,24)*2 <= p.count {
            let n = word(p,24)
            let raw = (0..<n).map { Int16(truncatingIfNeeded: word(p,26+2*$0)) }
            sensor = "R17 · \(n) Rohwerte · \(raw.min() ?? 0)…\(raw.max() ?? 0)"
        } else if k == 10, p.count >= 1288 {
            let axes = [85,285,485,688,888,1088].map { String(Int16(truncatingIfNeeded: word(p,$0))) }
            sensor = "K10 · Beschl./Gyro XYZ · erster Rohwert " + axes.joined(separator: " ")
        } else { sensor = nil }
    }
}

struct Reply {
    let code: UInt8
    let body: [UInt8]
    init?(_ p: [UInt8], request: V5Request, sequence: UInt8) {
        guard p.count >= 5, p[0] == 36 || p[0] == 38,
              p[2] == request.rawValue, p[3] == sequence else { return nil }
        code = p[4]
        body = Array(p.dropFirst(5))
    }
    var batteryTenths: Int? {
        guard code == 1, body.count >= 2, word(body,0) <= 1000 else { return nil }
        return word(body,0)
    }
    var pages: String? {
        guard code == 1, body.count >= 25 else { return nil }
        func page(_ i: Int) -> Int { word(body,i) + 65536 * word(body,i+2) }
        return "Älteste \(page(13)) · Aktuell \(page(9)) · Ende \(page(21))"
    }
}

struct NightWindow {
    let count: Int
    let median: Double?
    init(_ samples: [Sample], from start: Date, to end: Date) {
        let values = samples.filter { $0.time >= start && $0.time < end }.compactMap { $0.candidate }.sorted()
        let n = values.count
        count = n
        median = n == 0 ? nil : Double(values[(n-1)/2] + values[n/2]) / 2
    }
}
