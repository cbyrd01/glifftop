import Testing

@testable import GliffInput

/// What the host sees when the tap's re-posts arrive late: the worst order the tap can deliver
/// is every passed event overtaking every re-post still in flight. Each sequence must press
/// Super once and leave nothing held.
@Suite struct ChordTapLedgerTests {
    private static let cmd: MacModifierFlags = [.command, .leftCommand]

    /// Drives a `ChordTapState` and a captured `InputController`: a pass reaches the
    /// controller at once, a re-post waits until `land()`.
    private struct TapDelivery {
        var state = ChordTapState()
        var controller = capturedController()
        var inFlight: [MacKeyEvent] = []
        var messages: [InputMessage] = []

        mutating func press(_ events: MacKeyEvent...) {
            for event in events {
                switch state.take(event, taking: true) {
                case .pass: messages += controller.key(event).messages
                case .repost: inFlight.append(event)
                }
            }
        }

        /// Events the Mac has (a chord over the chrome): the state sees them, not taken; they
        /// never reach the app.
        mutating func toTheMac(_ events: MacKeyEvent...) {
            for event in events { #expect(state.take(event, taking: false) == .pass) }
        }

        mutating func land() {
            for event in inFlight { messages += controller.key(event).messages }
            inFlight = []
        }

        /// The tap disarmed by ⇧Esc's release.
        mutating func disarm() {
            state.reset()
            messages += controller.capture(.release).messages
        }

        /// No key pressed twice without its release between, none released unpressed, none
        /// still held.
        func expectBalanced(sourceLocation: SourceLocation = #_sourceLocation) {
            var held: Set<UInt32> = []
            for case .key(let code, let pressed) in messages {
                if pressed {
                    #expect(
                        held.insert(code).inserted, "pressed twice: \(code)", sourceLocation: sourceLocation)
                } else {
                    #expect(
                        held.remove(code) != nil, "released unpressed: \(code)",
                        sourceLocation: sourceLocation)
                }
            }
            #expect(held.isEmpty, sourceLocation: sourceLocation)
            #expect(controller.ledger.heldKeys.isEmpty, sourceLocation: sourceLocation)
        }
    }

    @Test func commandHeldTabTwiceSendsOneSuper() {
        var delivery = TapDelivery()
        delivery.press(
            flags(0x37, Self.cmd), down(48, Self.cmd), up(48, Self.cmd), down(48, Self.cmd), up(48, Self.cmd),
            flags(0x37, []))
        delivery.land()
        #expect(
            delivery.messages == [
                key(125, true), key(15, true), key(15, false), key(15, true), key(15, false), key(125, false),
            ])
        delivery.expectBalanced()
    }

    @Test func commandLetGoBeforeTabSendsOneSuper() {
        var delivery = TapDelivery()
        delivery.press(flags(0x37, Self.cmd), down(48, Self.cmd), flags(0x37, []), up(48, []))
        delivery.land()
        #expect(delivery.messages == [key(125, true), key(15, true), key(125, false), key(15, false)])
        delivery.expectBalanced()
    }

    @Test(arguments: [true, false])
    func aDisarmMidChordLeavesNothingHeld(_ landedFirst: Bool) {
        var delivery = TapDelivery()
        delivery.press(flags(0x37, Self.cmd), down(48, Self.cmd))
        if landedFirst { delivery.land() }
        delivery.disarm()
        delivery.land()
        delivery.press(up(48, Self.cmd), flags(0x37, []))
        delivery.land()
        // Otherwise the late Tab down reaches a released controller: nothing sent.
        let expected =
            landedFirst
            ? [key(125, true), key(15, true), key(15, false), key(125, false)]
            : [key(125, true), key(125, false)]
        #expect(delivery.messages == expected)
        delivery.expectBalanced()
    }

    @Test func commandSpaceSendsSuperSpace() {
        var delivery = TapDelivery()
        delivery.press(flags(0x37, Self.cmd), down(49, Self.cmd), up(49, Self.cmd), flags(0x37, []))
        delivery.land()
        #expect(delivery.messages == [key(125, true), key(57, true), key(57, false), key(125, false)])
        delivery.expectBalanced()
    }

    @Test func commandShiftTabLettingGoOfCommandFirstLeavesNothingHeld() {
        var delivery = TapDelivery()
        let shift: MacModifierFlags = [.shift, .leftShift]
        delivery.press(
            flags(0x37, Self.cmd), flags(0x38, Self.cmd.union(shift)), down(48, Self.cmd.union(shift)),
            flags(0x37, shift), up(48, shift), flags(0x38, []))
        delivery.land()
        #expect(
            delivery.messages == [
                key(125, true), key(42, true), key(15, true), key(125, false), key(15, false), key(42, false),
            ])
        delivery.expectBalanced()
    }

    /// Tab taken over the picture, then Space over the chrome goes to the Mac: Tab's up and ⌘'s
    /// reach the app in order, and Super is pressed once.
    @Test func aChordToTheMacMidChordSendsOneSuper() {
        var delivery = TapDelivery()
        delivery.press(flags(0x37, Self.cmd), down(48, Self.cmd))
        delivery.land()
        delivery.toTheMac(down(49, Self.cmd), up(49, Self.cmd))
        delivery.press(up(48, Self.cmd), flags(0x37, []))
        delivery.land()
        #expect(delivery.messages == [key(125, true), key(15, true), key(15, false), key(125, false)])
        delivery.expectBalanced()
    }
}
