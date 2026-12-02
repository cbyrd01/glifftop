import Testing

@testable import GliffInput

/// The tap's swallow-and-repost state: a taken chord key's down, repeats and up are re-posted,
/// and so is every modifier change while its queue is open, so they reach the app in one order.
@Suite struct ChordTapStateTests {
    private let cmd: MacModifierFlags = [.command, .leftCommand]

    @Test func aTakenDownItsRepeatsAndItsUpAreReposted() {
        var state = ChordTapState()
        #expect(state.take(down(48, cmd), taking: true) == .repost)
        #expect(state.take(down(48, cmd, isRepeat: true), taking: true) == .repost)
        // The pointer moved over the chrome: the held key's repeats still follow it.
        #expect(state.take(down(48, cmd, isRepeat: true), taking: false) == .repost)
        #expect(state.take(up(48, cmd), taking: false) == .repost)
        // Its up already seen.
        #expect(state.take(up(48, cmd), taking: true) == .pass)
    }

    @Test func aChordNotTakingHerePasses() {
        var state = ChordTapState()
        #expect(state.take(down(48, cmd), taking: false) == .pass)
        #expect(state.take(up(48, cmd), taking: true) == .pass)
        #expect(!state.isQueueOpen)
    }

    @Test func anUpWhoseDownPassedPasses() {
        var state = ChordTapState()
        #expect(state.take(up(48, cmd), taking: true) == .pass)
    }

    @Test func repeatsOfAPassedDownPass() {
        var state = ChordTapState()
        #expect(state.take(down(48, []), taking: true) == .pass)
        #expect(state.take(down(48, cmd, isRepeat: true), taking: true) == .pass)
    }

    @Test func commandDownBeforeTheChordPasses() {
        var state = ChordTapState()
        #expect(state.take(flags(0x37, cmd), taking: true) == .pass)
        #expect(!state.isQueueOpen)
    }

    @Test func modifiersAreRepostedWhileTheChordKeyIsHeld() {
        var state = ChordTapState()
        _ = state.take(down(48, cmd), taking: true)
        // ⇧ for ⌘⇧Tab.
        #expect(state.take(flags(0x38, cmd.union([.shift, .leftShift])), taking: true) == .repost)
        // ⌘ up, Tab still held.
        #expect(state.take(flags(0x37, []), taking: true) == .repost)
        #expect(state.isQueueOpen)
        #expect(state.take(up(48, []), taking: true) == .repost)
        #expect(!state.isQueueOpen)
    }

    /// A passed ⌘ up could overtake the re-posted Tab up, which still has ⌘ in its flags: the
    /// queue stays open until ⌘ is up too.
    @Test func theTrailingCommandUpIsReposted() {
        var state = ChordTapState()
        _ = state.take(down(48, cmd), taking: true)
        #expect(state.take(up(48, cmd), taking: true) == .repost)
        #expect(state.isQueueOpen)
        #expect(state.take(flags(0x37, []), taking: true) == .repost)
        #expect(!state.isQueueOpen)
        #expect(state.take(flags(0x37, cmd), taking: true) == .pass)
    }

    @Test func otherKeysPassWhileTheQueueIsOpen() {
        var state = ChordTapState()
        _ = state.take(down(48, cmd), taking: true)
        #expect(state.take(down(18, cmd), taking: true) == .pass)
        #expect(state.take(up(18, cmd), taking: true) == .pass)
        #expect(state.isQueueOpen)
    }

    /// Its key-up went elsewhere: a new press is decided again.
    @Test func aFreshPressOfAHeldKeyIsDecidedAgain() {
        var state = ChordTapState()
        _ = state.take(down(48, cmd), taking: true)
        #expect(state.take(down(48, cmd), taking: false) == .pass)
        #expect(state.take(up(48, cmd), taking: true) == .pass)
    }

    @Test func resetForgetsEverything() {
        var state = ChordTapState()
        _ = state.take(down(48, cmd), taking: true)
        state.reset()
        #expect(!state.isQueueOpen)
        #expect(state.take(up(48, cmd), taking: true) == .pass)
        #expect(state.take(flags(0x37, []), taking: true) == .pass)
    }

    @Test func aTableNarrowsWhatIsTaken() {
        var state = ChordTapState(table: [.commandSpace])
        #expect(state.take(down(48, cmd), taking: true) == .pass)
        #expect(state.take(down(49, cmd), taking: true) == .repost)
    }

    /// ⌘⇧Tab, ⌘ let go first: ⇧'s release must not overtake the late Tab up, whose flags hold ⇧.
    @Test func theQueueStaysOpenWhileAnyModifierIsDown() {
        var state = ChordTapState()
        let shift: MacModifierFlags = [.shift, .leftShift]
        #expect(state.take(flags(0x37, cmd), taking: true) == .pass)
        #expect(state.take(flags(0x38, cmd.union(shift)), taking: true) == .pass)
        #expect(state.take(down(48, cmd.union(shift)), taking: true) == .repost)
        #expect(state.take(flags(0x37, shift), taking: true) == .repost)
        #expect(state.take(up(48, shift), taking: true) == .repost)
        #expect(state.isQueueOpen)
        #expect(state.take(flags(0x38, []), taking: true) == .repost)
        #expect(!state.isQueueOpen)
    }

    /// ⌘ still held after a taken chord, the next one goes to the Mac (over the chrome): its
    /// switcher ends on ⌘'s release, which must reach it.
    @Test func aChordPassedToTheMacClosesTheQueue() {
        var state = ChordTapState()
        _ = state.take(flags(0x37, cmd), taking: true)
        #expect(state.take(down(48, cmd), taking: true) == .repost)
        #expect(state.take(up(48, cmd), taking: true) == .repost)
        #expect(state.take(down(48, cmd), taking: false) == .pass)
        #expect(!state.isQueueOpen)
        #expect(state.take(up(48, cmd), taking: true) == .pass)
        #expect(state.take(flags(0x37, []), taking: true) == .pass)
    }

    /// Once a chord went to the Mac, its switcher is open until ⌘ is up: chords stay the Mac's
    /// until then, wherever the pointer goes.
    @Test func aCommandHoldTheMacHasStaysTheMacs() {
        var state = ChordTapState()
        _ = state.take(flags(0x37, cmd), taking: true)
        #expect(state.take(down(48, cmd), taking: false) == .pass)
        #expect(state.take(up(48, cmd), taking: true) == .pass)
        #expect(state.take(down(48, cmd), taking: true) == .pass)
        #expect(state.take(up(48, cmd), taking: true) == .pass)
        #expect(state.take(flags(0x37, []), taking: true) == .pass)
        #expect(state.take(flags(0x37, cmd), taking: true) == .pass)
        #expect(state.take(down(48, cmd), taking: true) == .repost)
    }

    /// Tab taken, then Space over the chrome goes to the Mac: Tab's up passes with ⌘'s, in the
    /// order typed, so a late Tab up can't press Super again after ⌘'s release.
    @Test func aChordPassedToTheMacLetsGoOfTheTakenKeys() {
        var state = ChordTapState()
        #expect(state.take(down(48, cmd), taking: true) == .repost)
        #expect(state.take(down(49, cmd), taking: false) == .pass)
        #expect(state.take(up(48, cmd), taking: true) == .pass)
        #expect(state.take(flags(0x37, []), taking: true) == .pass)
    }

    @Test func aCommandHoldTheMacHasOutlastsAReset() {
        var state = ChordTapState()
        #expect(state.take(down(48, cmd), taking: false) == .pass)
        state.reset()
        #expect(state.take(down(48, cmd), taking: true) == .pass)
        #expect(state.take(flags(0x37, []), taking: true) == .pass)
        #expect(state.take(down(48, cmd), taking: true) == .repost)
    }

    /// ⌘'s release went by unseen (the tap disabled): a fresh press of either ⌘ ends the hold.
    /// The other ⌘ pressed while the Mac's switcher is open: not a fresh press, still the Mac's.
    @Test func theOtherCommandPressedKeepsTheMacsHold() {
        var state = ChordTapState()
        let both: MacModifierFlags = [.command, .leftCommand, .rightCommand]
        #expect(state.take(down(48, cmd), taking: false) == .pass)
        #expect(state.take(flags(0x36, both), taking: true) == .pass)
        #expect(state.take(down(48, both), taking: true) == .pass)
    }

    /// Left ⌘, right ⌘, and a ⌘ press posted by software, which can carry the shared bit alone.
    private static let commandPresses: [(UInt16, MacModifierFlags)] = [
        (0x37, .leftCommand), (0x36, .rightCommand), (0x37, []),
    ]

    @Test(arguments: commandPresses)
    func aFreshCommandPressEndsTheMacsHold(_ code: UInt16, _ side: MacModifierFlags) {
        var state = ChordTapState()
        #expect(state.take(down(48, cmd), taking: false) == .pass)
        state.reset()
        #expect(state.take(flags(code, side.union(.command)), taking: true) == .pass)
        #expect(state.take(down(48, side.union(.command)), taking: true) == .repost)
    }
}
