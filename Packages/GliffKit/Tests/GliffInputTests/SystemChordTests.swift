import Testing

@testable import GliffInput

/// The chords the optional tap takes from the Mac for the host, and those it never takes.
@Suite struct SystemChordTests {
    private let cmd: MacModifierFlags = [.command, .leftCommand]

    @Test(arguments: [
        MacModifierFlags([.command, .leftCommand]), [.command, .leftCommand, .shift, .leftShift],
        [.command, .leftCommand, .control, .leftControl], [.command, .leftCommand, .option, .leftOption],
        [.command, .rightCommand, .shift, .control, .option, .leftShift, .leftControl, .leftOption],
        [.command, .leftCommand, .capsLock, .function],
    ])
    func commandTabAndSpaceAreTaken(_ flags: MacModifierFlags) {
        #expect(SystemChord.takes(down(48, flags)))
        #expect(SystemChord.takes(down(49, flags)))
    }

    @Test func withoutCommandNothingIsTaken() {
        #expect(!SystemChord.takes(down(48)))
        #expect(!SystemChord.takes(down(48, [.option, .leftOption])))
        #expect(!SystemChord.takes(down(48, [.control, .leftControl])))
        #expect(!SystemChord.takes(down(49, [.shift, .leftShift])))
        #expect(!SystemChord.takes(down(49, [.control, .leftControl])))
        // Only the device-dependent bit, as no real ⌘ press sends.
        #expect(!SystemChord.takes(down(48, [.leftCommand])))
    }

    @Test func otherKeysWithCommandAreNotTaken() {
        #expect(!SystemChord.takes(down(18, cmd)))  // ⌘1
        #expect(!SystemChord.takes(down(13, cmd)))  // ⌘W
    }

    @Test func onlyAFreshKeyDownIsTaken() {
        #expect(!SystemChord.takes(down(48, cmd, isRepeat: true)))
        #expect(!SystemChord.takes(up(48, cmd)))
        #expect(!SystemChord.takes(flags(0x37, cmd)))
    }

    private static let neverTakenPresses: [(UInt16, MacModifierFlags)] = [
        (53, [.shift, .leftShift]),  // ⇧Esc
        (33, [.command, .shift, .leftCommand, .leftShift]),  // ⇧⌘[
        (30, [.command, .shift, .leftCommand, .leftShift]),  // ⇧⌘]
        (53, [.command, .option, .leftCommand, .leftOption]),  // ⌘⌥Esc
        (12, [.control, .command, .leftControl, .leftCommand]),  // ⌃⌘Q
        (12, [.command, .leftCommand]),  // ⌘Q
    ]

    @Test(arguments: neverTakenPresses)
    func theNeverTakenChordsAreNotTaken(_ code: UInt16, _ flags: MacModifierFlags) {
        #expect(!SystemChord.takes(down(code, flags)))
    }

    @Test func neverTakenWinsOverAnyTable() {
        let table = [
            SystemChord(keyCode: 53, requires: .command), SystemChord(keyCode: 12, requires: .command),
        ]
        #expect(!SystemChord.takes(down(53, [.command, .option, .leftCommand, .leftOption]), from: table))
        #expect(!SystemChord.takes(down(12, cmd), from: table))
        #expect(SystemChord.takes(down(53, cmd), from: table))
    }

    @Test func aChordMatchesItsRepeatsButIsTakenOnlyFresh() {
        #expect(SystemChord.commandTab.matches(down(48, cmd, isRepeat: true)))
        #expect(!SystemChord.commandTab.matches(up(48, cmd)))
        #expect(!SystemChord.commandTab.matches(down(49, cmd)))
    }

    @Test func noChordKeyIsAnISOSwappedKey() {
        #expect(
            (SystemChord.taken + SystemChord.neverTaken).allSatisfy { ![0x0A, 0x32].contains($0.keyCode) })
    }
}
