import Testing

@testable import GliffInput

/// A tap exists only while armed: revoking Accessibility from an app whose event tap exists can
/// stop the Mac's keyboard input until logout, so none is kept while disarmed.
@Suite struct ChordTapPresenceTests {
    @Test func armingCreatesATap() {
        var presence = ChordTapPresence()
        #expect(presence.change(armed: true) == .create)
        presence.created(true)
        #expect(presence.exists)
        #expect(presence.change(armed: true) == nil)
    }

    @Test func disarmingRemovesIt() {
        var presence = ChordTapPresence()
        _ = presence.change(armed: true)
        presence.created(true)
        #expect(presence.change(armed: false) == .remove)
        #expect(!presence.exists)
        #expect(presence.change(armed: false) == nil)
    }

    @Test func reArmingCreatesAFreshTap() {
        var presence = ChordTapPresence()
        _ = presence.change(armed: true)
        presence.created(true)
        _ = presence.change(armed: false)
        #expect(presence.change(armed: true) == .create)
    }

    /// Whatever came before, a disarm leaves no tap.
    @Test(arguments: [[true], [true, true], [true, false, true], [false], [true, true, false, true]])
    func aDisarmAlwaysEndsWithNoTap(history: [Bool]) {
        var presence = ChordTapPresence()
        for armed in history {
            if presence.change(armed: armed) == .create { presence.created(true) }
        }
        _ = presence.change(armed: false)
        #expect(!presence.exists)
    }

    /// macOS refused the tap: not asked again on every refresh, only once the permission is
    /// read again.
    @Test func aRefusedTapWaitsForThePermissionToBeReadAgain() {
        var presence = ChordTapPresence()
        #expect(presence.change(armed: true) == .create)
        presence.created(false)
        #expect(presence.refused)
        #expect(!presence.exists)
        #expect(!presence.mayCreate)
        #expect(presence.change(armed: true) == nil)
        presence.permissionRead()
        #expect(presence.mayCreate)
        #expect(presence.change(armed: true) == .create)
    }

    /// Reading the permission again allows one more try, but Settings keeps saying the tap was
    /// refused until a tap is made.
    @Test func aRefusalStaysUntilATapIsMade() {
        var presence = ChordTapPresence()
        _ = presence.change(armed: true)
        presence.created(false)
        presence.permissionRead()
        #expect(presence.refused)
        #expect(presence.change(armed: true) == .create)
        presence.created(false)
        #expect(presence.refused)
        #expect(presence.change(armed: true) == nil)
        presence.permissionRead()
        _ = presence.change(armed: true)
        presence.created(true)
        #expect(!presence.refused)
    }
}
