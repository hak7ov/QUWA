import Foundation
for (bytes, rate) in [([UInt8(0),72],72), ([1,44,1],300), ([6,81],81)] {
    precondition(Measurement(Data(bytes))?.bpm == rate)
}
let full = Measurement(Data([0x19,90,0,1,0,0,4,0,2]))
precondition(full?.intervals == [1024,512])
let invalid: [[UInt8]] = [[],[0],[1,1],[0,0],[4,88],[8,60,0],[16,80],[16,80,0],[0,90,1,2],[0x80,90]]
for bytes in invalid { precondition(Measurement(Data(bytes)) == nil) }
print("QUWA measurement tests passed")

let hello = Data([0xaa,1,8,0,0,1,0xe6,0x71,35,1,145,1,0x36,0x3e,0x5c,0x8d])
precondition(V5Request.hello.frame(sequence: 1) == hello)
precondition(Set(V5Request.allCases.map { $0.rawValue }) == [145,26,34,22])
for op in V5Request.allCases {
    let packet = op.frame(sequence: 9)
    for i in 0..<packet.count {
        var stream = V5Stream()
        precondition(stream.receive(packet.prefix(i)).isEmpty)
        let frames = stream.receive(packet.dropFirst(i) + packet)
        precondition(frames == Array(repeating: [35,9,op.rawValue,op == .hello ? 1 : 0], count: 2))
    }
}
for i in hello.indices {
    var stream = V5Stream()
    var bad = hello
    bad[i] ^= 1
    precondition(stream.receive(bad + hello) == [[35,1,145,1]])
}
precondition(standardBattery("2BED",[3,0,0,0,0,74]) == 74)
precondition(standardBattery("2A19",[101]) == nil)
precondition(standardBattery("2A19",[0]) == 0)
precondition(standardBattery("2BED",[3,0,0,90]) == nil)
let answer: [UInt8] = [38,8,26,4,1,244,1]
precondition(Reply(answer,request:.battery,sequence:4)?.batteryTenths == 500)
precondition(Reply(answer,request:.battery,sequence:3) == nil)
precondition(Reply(answer,request:.range,sequence:4) == nil)
var window = IntervalWindow()
let now = Date()
window.add((0..<30).map { $0 % 2 == 0 ? 1024 : 512 }, at: now)
precondition(window.latest?.ms == 500 && window.latest?.pairs == 29)
let pulseOnly = Measurement(Data([0,72]))
for second in 1...6 {
    window.receive(pulseOnly, at: now.addingTimeInterval(Double(second)))
}
precondition(window.coverage(at: now.addingTimeInterval(6)).count == 30)
precondition(window.missing == 6 && window.latest?.time == now)
window.receive(nil, at: now.addingTimeInterval(7))
window.add([900], at: now.addingTimeInterval(8))
precondition(window.latest?.time == now && window.invalidPackets == 1)
window.add([900,0,500,500], at: now.addingTimeInterval(9))
precondition(window.gaps == 2 && window.rejected == 1)
precondition(window.latest?.pairs == 31)
precondition(abs(window.latest!.ms - sqrt(29.0 * 250000 / 31)) < 0.00001)
precondition(!window.latest!.stale(at: now.addingTimeInterval(38)))
precondition(window.latest!.stale(at: now.addingTimeInterval(39)))
precondition(window.coverage(at: now.addingTimeInterval(130)).count == 0)
window.add([900], at: now.addingTimeInterval(131))
precondition(window.latest?.time == now.addingTimeInterval(9))

var rolling = IntervalWindow()
for i in 0..<90 {
    rolling.receive(Measurement(Data([16,75,0,4])), at: now.addingTimeInterval(Double(i)))
    if i == 28 { precondition(rolling.latest == nil) }
    if i == 29 { precondition(rolling.latest?.ms == 0) }
}
precondition(rolling.latest?.count == 60 && rolling.latest?.pairs == 59)
rolling.add([512], at: now.addingTimeInterval(95))
precondition(rolling.coverage(at: now.addingTimeInterval(95)).pairs == 58)
precondition(rolling.latest?.time == now.addingTimeInterval(89))
var sparse = IntervalWindow()
for _ in 0..<60 {
    sparse.receive(pulseOnly, at: now)
    sparse.receive(Measurement(Data([16,60,0,3])), at: now)
}
precondition(sparse.accepted == 60 && sparse.latest == nil)
print("QUWA RR continuity tests passed")
var packet = [UInt8](repeating:0,count:28)
packet[0] = 47
packet[1] = 7
packet[27] = 64
let sample = Sample(packet)!
precondition(NightWindow([sample],from:.distantPast,to:.distantFuture).median == 64)
packet[1] = 17
packet[24] = 2
precondition(Sample(packet)?.sensor == nil)
packet[24] = 1
precondition(Sample(packet)?.sensor != nil)
for n in 0..<28 {
    _ = Sample(Array(packet.prefix(n)))
}
print("QUWA V5 tests passed")
