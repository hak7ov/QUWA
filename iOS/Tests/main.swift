import Foundation
for (bytes, rate) in [([UInt8(0),72],72), ([1,44,1],300), ([6,81],81)] {
    precondition(Measurement(Data(bytes))?.bpm == rate)
}
let full = Measurement(Data([0x19,90,0,1,0,0,4,0,2]))
precondition(full?.intervals == [1024,512])
let invalid: [[UInt8]] = [[],[0],[1,1],[0,0],[4,88],[8,60,0],[16,80],[16,80,0],[0,90,1,2],[0x80,90]]
for bytes in invalid { precondition(Measurement(Data(bytes)) == nil) }
print("QUWA measurement tests passed")
