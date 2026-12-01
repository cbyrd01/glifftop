import Testing

@testable import GliffInput

/// When the system shortcuts' tap acts, what Settings says of it, and where Integrated takes.
@Suite struct ChordTapArmingTests {
    private func facts(_ bits: Int) -> ChordTapArming.Facts {
        ChordTapArming.Facts(
            enabled: bits & 1 != 0, permitted: bits & 2 != 0, appActive: bits & 4 != 0,
            captured: bits & 8 != 0, away: bits & 16 != 0, secureInput: bits & 32 != 0)
    }

    @Test(arguments: 0..<64)
    func armsOnlyWithEveryFactRight(_ bits: Int) {
        #expect(ChordTapArming.armed(facts(bits)) == (bits == 0b00_1111))
    }

    /// Secure input ends without a notification: while it alone holds the tap off, the main
    /// thread keeps asking.
    @Test(arguments: 0..<64)
    func renewsWhileArmedOrOnlySecureInputHoldsItOff(_ bits: Int) {
        #expect(ChordTapArming.renews(facts(bits)) == (bits & 0b01_1111 == 0b00_1111))
    }

    @Test func statusFollowsSettingPermissionAndSecureInput() {
        for bits in 0..<64 where bits & 1 == 0 {
            #expect(ChordTapArming.status(facts(bits)) == .off)
        }
        // enabled, not permitted, secure input
        #expect(ChordTapArming.status(facts(0b10_0001)) == .needsAccessibility)
        // enabled, permitted, secure input
        #expect(ChordTapArming.status(facts(0b10_0011)) == .pausedSecureInput)
        // enabled, permitted, not active, not captured, away
        #expect(ChordTapArming.status(facts(0b01_0011)) == .active)
    }

    private func integrated(_ region: TapRegion?) -> ChordTapSnapshot {
        ChordTapSnapshot(armed: true, mode: .integrated, region: region)
    }

    private func rect(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> PictureRect {
        PictureRect(x: x, y: y, width: width, height: height)
    }

    @Test func captureTakesEverywhere() {
        #expect(ChordTapSnapshot(armed: true, mode: .confined, region: nil).takes(x: -5000, y: 9000))
    }

    @Test func integratedTakesOnlyOverThePicture() {
        let snapshot = integrated(TapRegion(picture: rect(100, 50, 800, 600)))
        #expect(snapshot.takes(x: 100, y: 50))
        #expect(snapshot.takes(x: 899, y: 649))
        #expect(!snapshot.takes(x: 99, y: 50))
        #expect(!snapshot.takes(x: 900, y: 300))
        #expect(!snapshot.takes(x: 500, y: 650))
        #expect(!integrated(nil).takes(x: 500, y: 300))
    }

    /// The Connection Info popover over the picture: there the app gives ⌘ chords to the Mac.
    @Test func anAttachedWindowOverThePictureIsNotTaken() {
        let snapshot = integrated(
            TapRegion(picture: rect(100, 50, 800, 600), excluded: [rect(600, 60, 200, 300)]))
        #expect(!snapshot.takes(x: 700, y: 100))
        #expect(snapshot.takes(x: 300, y: 300))
    }

    @Test func theMenuBarStripIsNotTaken() {
        let snapshot = integrated(TapRegion(picture: rect(0, 0, 1512, 982), excluded: [rect(0, 0, 1512, 37)]))
        #expect(!snapshot.takes(x: 10, y: 20))
        #expect(snapshot.takes(x: 10, y: 37))
    }

    @Test func disarmedTakesNothing() {
        #expect(!ChordTapSnapshot(armed: false, mode: .confined, region: nil).takes(x: 0, y: 0))
        #expect(!ChordTapSnapshot.disarmed.takes(x: 0, y: 0))
    }
}
