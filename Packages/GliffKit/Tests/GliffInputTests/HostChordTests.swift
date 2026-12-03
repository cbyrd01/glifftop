import Testing

@testable import GliffInput

/// The chords the Input menu sends to the host: each pressed modifiers first and released in
/// reverse, exactly as listed, whatever the person holds or whether input is captured.
@Suite struct HostChordTests {
    private static let option: MacModifierFlags = [.option, .leftOption]

    @Test func superTabIsPressedModifierFirstAndReleasedInReverse() {
        var controller = capturedController()
        #expect(
            controller.send(HostChord.menu[0]).messages == [
                key(125, true), key(15, true), key(15, false), key(125, false),
            ])
    }

    @Test func shiftSuperTabPressesShiftThenSuper() {
        var controller = capturedController()
        #expect(
            controller.send(HostChord.menu[1]).messages == [
                key(42, true), key(125, true), key(15, true), key(15, false), key(125, false), key(42, false),
            ])
    }

    @Test func superSpaceIsSuperThenSpace() {
        var controller = capturedController()
        #expect(
            controller.send(HostChord.menu[2]).messages == [
                key(125, true), key(57, true), key(57, false), key(125, false),
            ])
    }

    @Test func insertIsOneKey() {
        var controller = capturedController()
        #expect(controller.send(HostChord.menu[4]).messages == [key(110, true), key(110, false)])
    }

    @Test func printScreenIsOneKey() {
        var controller = capturedController()
        #expect(controller.send(HostChord.menu[3]).messages == [key(99, true), key(99, false)])
    }

    @Test func theMenuIsTheFiveChordsInOrder() {
        #expect(
            HostChord.menu.map(\.title) == [
                "Super+Tab", "Shift+Super+Tab", "Super+Space", "Print Screen", "Insert",
            ])
    }

    /// ⌥ held over the toolbar reached the host: it is let go before the chord, and its
    /// physical release later sends nothing.
    @Test func aHeldKeyIsReleasedFirstAndItsLaterReleaseSendsNothing() {
        var controller = capturedController()
        #expect(controller.key(flags(0x3A, Self.option)).messages == [key(56, true)])
        let sent = controller.send(HostChord.menu[2]).messages
        #expect(sent.first == key(56, false))
        #expect(Array(sent.dropFirst()) == [key(125, true), key(57, true), key(57, false), key(125, false)])
        #expect(controller.key(flags(0x3A)).messages.isEmpty)
    }

    /// Under Capture the toolbar is reachable only once input is released.
    @Test func aChordIsSentWhileInputIsReleased() {
        var controller = InputController(mode: .confined, keymap: "k1")
        for event: CaptureEvent in [.windowKey(true), .appActive(true), .picture(true), .release] {
            _ = controller.capture(event)
        }
        #expect(!controller.isCaptured)
        #expect(controller.send(HostChord.menu[0]).messages.count == 4)
    }

    @Test func twoChordsInARowLeaveNothingHeld() {
        var controller = capturedController()
        _ = controller.send(HostChord.menu[0])
        #expect(controller.send(HostChord.menu[2]).messages.first == key(125, true))
        #expect(controller.ledger.heldKeys.isEmpty)
    }

    /// A released window holds no host focus of its own: its nudge goes even so.
    @Test func aReleasedControllerStillNudges() {
        var controller = capturedController()
        _ = controller.capture(.release)
        #expect(controller.activate(at: (x: 100, y: 50)).messages.isEmpty)
        #expect(
            controller.chordNudge(at: (x: 100, y: 50)) == [
                .pointerMotion(x: 99, y: 50), .pointerMotion(x: 100, y: 50),
            ])
    }

    /// Captured, or held off only by the menu the chord is chosen from: the window's activation
    /// already gave its screen the host's focus, and a nudge could move it to another window.
    @Test func aCapturedControllerDoesntNudge() {
        var controller = capturedController()
        #expect(controller.chordNudge(at: (x: 100, y: 50)).isEmpty)
        _ = controller.capture(.menuOpen(true))
        #expect(controller.chordNudge(at: (x: 100, y: 50)).isEmpty)
    }

    /// Super+Tab can warp the host's pointer: the next motion goes even to the same place.
    @Test func aChordForgetsWhereTheRemotePointerWas() {
        var controller = capturedController()
        #expect(controller.pointer(.moved(x: 400, y: 300)).messages == [.pointerMotion(x: 400, y: 300)])
        _ = controller.send(HostChord.menu[0])
        #expect(controller.pointer(.moved(x: 400, y: 300)).messages == [.pointerMotion(x: 400, y: 300)])
    }

    /// A stalled link would deliver the chord late: nothing goes until it is live again.
    @Test func aChordWaitsForALiveLink() {
        var controller = capturedController()
        _ = controller.capture(.interrupted(true))
        #expect(!controller.hasLivePicture)
        #expect(controller.send(HostChord.menu[0]).messages.isEmpty)
        _ = controller.capture(.interrupted(false))
        #expect(controller.hasLivePicture)
    }

    /// No picture (connecting, reconnecting, switching screens): no chord.
    @Test func aChordNeedsAPicture() {
        var controller = capturedController()
        _ = controller.capture(.picture(false))
        #expect(!controller.hasLivePicture)
        #expect(controller.send(HostChord.menu[0]).messages.isEmpty)
    }
}
