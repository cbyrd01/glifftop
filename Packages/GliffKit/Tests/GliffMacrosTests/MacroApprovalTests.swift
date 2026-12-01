import Foundation
import Testing

@testable import GliffMacros

/// An approval covers exactly the machine, its destination, the moment and the script's bytes,
/// and checks only under the key it was made with.
@Suite struct MacroApprovalTests {
    /// A stand-in for the app's HMAC: the key, then the message. Another key gives other bytes.
    struct TestSealer: MacroSealer {
        let key: [UInt8]?
        var canRemember: Bool { key != nil }
        func seal(_ message: [UInt8]) -> Data? { key.map { Data($0 + message) } }
    }

    private let machineID = UUID(uuidString: "00112233-4455-6677-8899-AABBCCDDEEFF")!
    private let destination = "person@omarchy"
    private let sealer = TestSealer(key: Array("this Mac".utf8))

    private func macro(_ script: String = "echo hé\n", moment: MacroMoment = .ready) -> Macro {
        Macro(name: "Layout", moment: moment, script: script)
    }

    private func message(
        machineID: UUID? = nil, destination: String? = nil, moment: MacroMoment = .ready,
        script: String = "echo hé\n"
    ) -> [UInt8] {
        MacroApproval.message(
            machineID: machineID ?? self.machineID, destination: destination ?? self.destination,
            moment: moment, script: script)
    }

    private func isApproved(
        _ macro: Macro, machineID: UUID? = nil, destination: String? = nil, sealer: TestSealer? = nil
    ) -> Bool {
        MacroApproval.isApproved(
            macro, machineID: machineID ?? self.machineID, destination: destination ?? self.destination,
            sealer: sealer ?? self.sealer)
    }

    private func approved(_ macro: Macro, sealer: some MacroSealer) -> Macro {
        var approved = macro
        approved.approval = MacroApproval.approval(
            for: macro, machineID: machineID, destination: destination, sealer: sealer)
        return approved
    }

    @Test func messageMatchesItsTestVector() {
        let hex = message().map { String(format: "%02x", $0) }.joined()
        #expect(
            hex == "676c696666746f702d6d6163726f2d617070726f76616c2d31"
                + "00000010" + "00112233445566778899aabbccddeeff"
                + "0000000e" + "706572736f6e406f6d6172636879"
                + "00000005" + "7265616479"
                + "00000009" + "6563686f2068c3a90a")
    }

    @Test func eachCoveredFieldChangesTheMessage() {
        let base = message()
        #expect(message(machineID: UUID()) != base)
        #expect(message(destination: "person@192.0.2.10") != base)
        #expect(message(moment: .manual) != base)
        #expect(message(script: "echo he\n") != base)
        // Composed otherwise, the script is other bytes for `sh`.
        #expect(message(script: "echo he\u{301}\n") != base)
    }

    @Test func uncoveredFieldsDontChangeIt() {
        let made = approved(macro(), sealer: sealer)
        var edited = made
        edited.name = "Another"
        edited.timeLimit = 99
        edited.runs = .firstConnect
        edited.isEnabled = false
        #expect(
            isApproved(edited))
        var before = approved(macro(moment: .before), sealer: sealer)
        before.stopsSessionOnFailure = true
        #expect(
            isApproved(before))
    }

    @Test func eachCoveredChangeFailsTheApproval() {
        let made = approved(macro(), sealer: sealer)
        var edited = made
        edited.script = "echo hi\n"
        var moved = made
        moved.moment = .manual
        #expect(
            !isApproved(edited))
        #expect(
            !isApproved(moved))
        #expect(!isApproved(made, machineID: UUID()))
        #expect(!isApproved(made, destination: "omarchy"))
    }

    @Test func lengthPrefixesKeepFieldsApart() {
        #expect(message(destination: "ab", script: "c") != message(destination: "a", script: "bc"))
    }

    @Test func nilApprovalIsNotApproved() {
        #expect(
            !isApproved(macro())
        )
    }

    @Test func noKeyIsNotApproved() {
        let made = approved(macro(), sealer: sealer)
        let none = TestSealer(key: nil)
        #expect(!isApproved(made, sealer: none))
        #expect(!none.canRemember)
        #expect(sealer.canRemember)
        #expect(
            MacroApproval.approval(for: macro(), machineID: machineID, destination: destination, sealer: none)
                == nil)
    }

    @Test func anotherKeyFailsEveryApproval() {
        let other = TestSealer(key: Array("another Mac".utf8))
        for moment in MacroMoment.allCases {
            let made = approved(macro(moment: moment), sealer: sealer)
            #expect(
                isApproved(made)
            )
            #expect(
                !isApproved(made, sealer: other)
            )
        }
    }

    @Test func aScriptThatCantRunIsNeverApproved() {
        let broken = macro("echo \u{202E}\n")
        #expect(
            MacroApproval.approval(
                for: broken, machineID: machineID, destination: destination, sealer: sealer) == nil)
        var forged = broken
        forged.approval = sealer.seal(message(script: broken.script))
        #expect(
            !isApproved(forged))
    }

    @Test func aTruncatedApprovalIsNotApproved() {
        var made = approved(macro(), sealer: sealer)
        made.approval = made.approval?.dropLast()
        #expect(
            !isApproved(made))
    }
}
