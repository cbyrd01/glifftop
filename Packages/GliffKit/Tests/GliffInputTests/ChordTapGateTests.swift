import Testing

@testable import GliffInput

/// What the tap's thread asks: a marked event, a disarmed gate or a stale lease passes.
@Suite struct ChordTapGateTests {
    private let cmd: MacModifierFlags = [.command, .leftCommand]
    private let armed = ChordTapSnapshot(armed: true, mode: .confined, region: nil)

    private func tabDown(x: Double = 0, y: Double = 0, marked: Bool = false) -> TapKeyEvent {
        TapKeyEvent(key: down(48, cmd), x: x, y: y, marked: marked)
    }

    private var tabUp: TapKeyEvent { TapKeyEvent(key: up(48, cmd), x: 0, y: 0) }

    /// ⌘ let go.
    private var commandUp: TapKeyEvent { TapKeyEvent(key: flags(0x37, []), x: 0, y: 0) }

    @Test func anArmedGateRepostsTheChord() {
        let gate = ChordTapGate()
        gate.publish(armed, at: .zero)
        #expect(gate.decide(tabDown(), at: .milliseconds(10)) == .repost)
    }

    @Test func aStaleLeasePassesEverything() {
        let gate = ChordTapGate()
        gate.publish(armed, at: .zero)
        #expect(gate.decide(tabDown(), at: .milliseconds(10)) == .repost)
        #expect(gate.decide(tabUp, at: .milliseconds(160)) == .pass)
        #expect(gate.decide(tabDown(), at: .milliseconds(160)) == .pass)
        // Renewed: this up's down passed, so it passes too.
        gate.publish(armed, at: .milliseconds(170))
        #expect(gate.decide(tabUp, at: .milliseconds(180)) == .pass)
    }

    /// Over a short lapse a taken key still held stays taken: its up is re-posted.
    @Test func aHeldKeyOutlivesALapse() {
        let gate = ChordTapGate()
        gate.publish(armed, at: .zero)
        #expect(gate.decide(tabDown(), at: .milliseconds(10)) == .repost)
        #expect(gate.decide(TapKeyEvent(key: down(18), x: 0, y: 0), at: .milliseconds(160)) == .pass)
        gate.publish(armed, at: .milliseconds(170))
        #expect(gate.decide(tabUp, at: .milliseconds(180)) == .repost)
    }

    /// A chord that went to the Mac while the lease was stale opened its switcher: chords stay
    /// the Mac's until ⌘ is up, the lease renewed or not.
    @Test func aChordPassedWhileStaleKeepsCommandTheMacs() {
        let gate = ChordTapGate()
        gate.publish(armed, at: .zero)
        #expect(gate.decide(tabDown(), at: .milliseconds(160)) == .pass)
        gate.publish(armed, at: .milliseconds(170))
        #expect(gate.decide(tabDown(), at: .milliseconds(180)) == .pass)
        #expect(gate.decide(commandUp, at: .milliseconds(181)) == .pass)
        #expect(gate.decide(tabDown(), at: .milliseconds(182)) == .repost)
    }

    /// Re-enabled after a timeout with the Mac's switcher open: still the Mac's until ⌘ is up.
    @Test func reenablingKeepsACommandHoldTheMacHas() {
        let gate = ChordTapGate()
        let region = TapRegion(picture: PictureRect(x: 0, y: 0, width: 100, height: 100))
        gate.publish(ChordTapSnapshot(armed: true, mode: .integrated, region: region), at: .zero)
        #expect(gate.decide(tabDown(x: 200, y: 200), at: .milliseconds(1)) == .pass)
        #expect(gate.reenables(at: .milliseconds(2)))
        #expect(gate.decide(tabDown(x: 50, y: 50), at: .milliseconds(3)) == .pass)
    }

    @Test func aMarkedEventAlwaysPasses() {
        let gate = ChordTapGate()
        gate.publish(armed, at: .zero)
        #expect(gate.decide(tabDown(marked: true), at: .milliseconds(1)) == .pass)
        #expect(gate.decide(tabUp, at: .milliseconds(2)) == .pass)
    }

    @Test func disarmingClearsTheChordState() {
        let gate = ChordTapGate()
        gate.publish(armed, at: .zero)
        #expect(gate.decide(tabDown(), at: .milliseconds(1)) == .repost)
        gate.publish(.disarmed, at: .milliseconds(2))
        gate.publish(armed, at: .milliseconds(3))
        #expect(gate.decide(tabUp, at: .milliseconds(4)) == .pass)
    }

    @Test func integratedOffThePicturePasses() {
        let gate = ChordTapGate()
        let region = TapRegion(picture: PictureRect(x: 0, y: 0, width: 100, height: 100))
        gate.publish(ChordTapSnapshot(armed: true, mode: .integrated, region: region), at: .zero)
        #expect(gate.decide(tabDown(x: 200, y: 200), at: .milliseconds(1)) == .pass)
        // ⌘ let go: the Mac's switcher ends, and the next chord is decided where it happens.
        #expect(gate.decide(commandUp, at: .milliseconds(2)) == .pass)
        #expect(gate.decide(tabDown(x: 50, y: 50), at: .milliseconds(3)) == .repost)
    }

    @Test func reenablesOnlyWhenArmedAndFresh() {
        let gate = ChordTapGate()
        #expect(!gate.reenables(at: .zero))
        gate.publish(armed, at: .zero)
        #expect(gate.reenables(at: .milliseconds(100)))
        #expect(!gate.reenables(at: .milliseconds(150)))
        gate.publish(.disarmed, at: .milliseconds(160))
        #expect(!gate.reenables(at: .milliseconds(170)))
    }

    /// The tap is enabled under the gate's lock, so a disarm can't fall between the check and
    /// the enable.
    @Test func reenablingEnablesOnlyWhenLive() {
        let gate = ChordTapGate()
        var enabled = 0
        gate.reenables(at: .zero) { enabled += 1 }
        gate.publish(armed, at: .zero)
        gate.reenables(at: .milliseconds(100)) { enabled += 1 }
        gate.reenables(at: .milliseconds(150)) { enabled += 1 }
        #expect(enabled == 1)
    }

    /// While macOS had the tap disabled, keys went by unseen: a held chord key's up among them.
    @Test func reenablingForgetsTheChordState() {
        let gate = ChordTapGate()
        gate.publish(armed, at: .zero)
        #expect(gate.decide(tabDown(), at: .milliseconds(1)) == .repost)
        #expect(gate.reenables(at: .milliseconds(2)))
        #expect(gate.decide(commandUp, at: .milliseconds(3)) == .pass)
        #expect(gate.decide(tabUp, at: .milliseconds(4)) == .pass)
    }
}
