import Foundation
import CoreMIDI

struct BarError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct FLPosition: Equatable {
    let bpm, start, length, position: Double
    let beatsPerBar: Int
    let song, playing: Bool
    init?(_ packet: [UInt8]) {
        guard packet.count < 160, packet.prefix(2).elementsEqual([240,125]), packet.last == 247,
              let text = String(bytes: packet.dropFirst(2).dropLast(),encoding:.ascii),
              text.hasPrefix("BL1,") else { return nil }
        let parts = text.split(separator:",", omittingEmptySubsequences:false)
        let n = parts.dropFirst().compactMap { Int($0) }
        guard parts.count == 9, n.count == 8, (10000...999999).contains(n[0]), (1...96000).contains(n[1]),
              n[2]>0, n[2]<=32*n[1], n[2]%n[1]==0, n[3]>=0, n[4]>=n[3], n[4]<=10000000000,
              n[5]>=0, n[5]<=10000000000, [0,1].contains(n[6]), [0,1].contains(n[7]) else {return nil}
        bpm = Double(n[0])/1000
        let ppq = Double(n[1])
        start = Double(n[3])/ppq; length = Double(n[4]-n[3])/ppq
        position = Double(n[5])/ppq; beatsPerBar = n[2]/n[1]
        song = n[6] == 1; playing = n[7] == 1
    }
}
final class FLWire {
    var client = MIDIClientRef(), source = MIDIEndpointRef(), dest = MIDIEndpointRef()
    private var frame = [UInt8]()
    var report: ((FLPosition) -> Void)?
    func connect() -> Bool {
        guard MIDIClientCreateWithBlock("Barline" as CFString, &client, { _ in }) == noErr else { return false }
        guard MIDISourceCreate(client, "Barline" as CFString, &source) == noErr else {return false}
        let status = MIDIDestinationCreateWithBlock(client,"Barline" as CFString,&dest) { [weak self] list, _ in
            guard let self = self else { return }
            for p in list.unsafeSequence() {
                for byte in p.bytes() {
                    if byte >= 248 { continue }
                    if byte == 240 { self.frame = [240]; continue }
                    if self.frame.isEmpty { continue }
                    if self.frame.count > 160 { self.frame.removeAll(); continue }
                    self.frame.append(byte)
                    if byte == 247 {
                        if let value = FLPosition(self.frame) {
                            DispatchQueue.main.async { [weak self] in self?.report?(value) }
                        }
                        self.frame.removeAll()
                    }
                }
            }
        }
        if status != noErr {return false}
        // Stable IDs allow FL to remember the user's MIDI mapping on a later launch.
        MIDIObjectSetIntegerProperty(source, kMIDIPropertyUniqueID, 0x424c5301)
        MIDIObjectSetIntegerProperty(dest, kMIDIPropertyUniqueID, 0x424c4401)
        return true
    }
    deinit { if client != 0 { MIDIClientDispose(client) } }
}
