import Foundation
import CoreMIDI

final class MIDIManager: ObservableObject {

    struct Source: Identifiable, Hashable {
        let id: MIDIUniqueID
        let name: String
        let ref: MIDIEndpointRef
    }
    struct Trigger: Equatable {
        let status: UInt8   // 0x90 = note, 0xB0 = control change
        let data1: UInt8    // note number or controller number
        var label: String { status == 0x90 ? "note \(data1)" : "CC \(data1)" }
    }
    enum LearnTarget { case next, prev }

    @Published var sources: [Source] = []
    @Published var selectedID: MIDIUniqueID?
    @Published var lastMessage = "—"
    @Published var learning: LearnTarget?
    @Published var nextTrig: Trigger?
    @Published var prevTrig: Trigger?
    @Published var available = false

    var onNext: (() -> Void)?
    var onPrev: (() -> Void)?

    private var client = MIDIClientRef()
    private var inPort = MIDIPortRef()
    private var connectedRef: MIDIEndpointRef?

    init() {
        let cs = MIDIClientCreateWithBlock("LyricSyncClient" as CFString, &client) { [weak self] _ in
            DispatchQueue.main.async { self?.refresh() }
        }
        MIDIInputPortCreateWithBlock(client, "LyricSyncIn" as CFString, &inPort) { [weak self] pkts, _ in
            self?.read(pkts)
        }
        available = (cs == noErr)
        refresh()
    }

    func refresh() {
        var list: [Source] = []
        for i in 0..<MIDIGetNumberOfSources() {
            let ref = MIDIGetSource(i)
            list.append(Source(id: uniqueID(ref), name: name(ref), ref: ref))
        }
        sources = list
        if let sel = selectedID, !list.contains(where: { $0.id == sel }) { selectedID = nil; connectedRef = nil }
        if selectedID == nil, let first = list.first { connect(first.id) }
    }

    func connect(_ id: MIDIUniqueID) {
        if let old = connectedRef { MIDIPortDisconnectSource(inPort, old) }
        guard let s = sources.first(where: { $0.id == id }) else { return }
        MIDIPortConnectSource(inPort, s.ref, nil)
        connectedRef = s.ref
        selectedID = id
    }

    func startLearn(_ t: LearnTarget) { learning = t }

    private func read(_ pkts: UnsafePointer<MIDIPacketList>) {
        var packet = pkts.pointee.packet
        for _ in 0..<pkts.pointee.numPackets {
            let len = Int(packet.length)
            withUnsafeBytes(of: packet.data) { raw in
                var i = 0
                while i + 1 < len {
                    let status = raw[i]
                    let hi = status & 0xF0
                    if hi == 0x90, i + 2 < len + 1, i + 2 <= len, raw[i+2] > 0 {
                        handle(Trigger(status: 0x90, data1: raw[i+1])); i += 3
                    } else if hi == 0x80 {
                        i += 3
                    } else if hi == 0xB0, i + 2 <= len {
                        if raw[i+2] >= 64 { handle(Trigger(status: 0xB0, data1: raw[i+1])) }
                        i += 3
                    } else {
                        i += 1
                    }
                }
            }
            packet = MIDIPacketNext(&packet).pointee
        }
    }

    private func handle(_ trig: Trigger) {
        DispatchQueue.main.async {
            self.lastMessage = trig.label
            if let t = self.learning {
                if t == .next { self.nextTrig = trig } else { self.prevTrig = trig }
                self.learning = nil
                return
            }
            if let n = self.nextTrig, n == trig { self.onNext?() }
            if let p = self.prevTrig, p == trig { self.onPrev?() }
        }
    }

    private func uniqueID(_ ref: MIDIEndpointRef) -> MIDIUniqueID {
        var id: MIDIUniqueID = 0
        MIDIObjectGetIntegerProperty(ref, kMIDIPropertyUniqueID, &id)
        return id
    }
    private func name(_ ref: MIDIEndpointRef) -> String {
        var cf: Unmanaged<CFString>?
        let s = MIDIObjectGetStringProperty(ref, kMIDIPropertyDisplayName, &cf)
        if s == noErr, let cf { return cf.takeRetainedValue() as String }
        return "MIDI input"
    }
}
