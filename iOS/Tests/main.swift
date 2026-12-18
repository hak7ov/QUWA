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
precondition(window.rmssd == 500)
window.add([900], at: now.addingTimeInterval(6))
precondition(window.rmssd == nil)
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
