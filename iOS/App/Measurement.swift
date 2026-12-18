import Foundation

struct Measurement {
    let bpm: Int
    let intervals: [Int] // Bluetooth units of 1/1024 s
    init?(_ data: Data) {
        let b = Array(data)
        guard let flags = b.first, flags & 0xE0 == 0,
              flags & 6 != 4 else { return nil } // supported contact sensor reports no contact
        let wide = flags & 1 != 0
        var i = wide ? 3 : 2
        guard b.count >= i else { return nil }
        let rate = Int(b[1]) + (wide ? Int(b[2]) * 256 : 0)
        guard rate > 0 else { return nil }
        if flags & 8 != 0 { i += 2 }
        let hasIntervals = flags & 16 != 0
        guard i <= b.count, (b.count - i) % 2 == 0, hasIntervals == (i < b.count) else { return nil }
        bpm = rate
        intervals = stride(from: i, to: b.count, by: 2).map { Int(b[$0]) + 256 * Int(b[$0+1]) }
    }
}

enum AnalysisProfile: String {
    case standard, mgReplay
    // Analysis only. No profile-dependent Bluetooth commands.
    func summary(_ data: Data) -> String {
        switch self {
        case .standard: return "\(data.count) Byte"
        case .mgReplay: return "MG-Auswertung ausstehend"
        }
    }
}
