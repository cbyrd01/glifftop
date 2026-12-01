import Foundation
import GliffTransport
import Testing

@testable import GliffMacros

/// `MacroSession` at its edges: late events, a sign-in that fails, a context that can't be made,
/// repeated ids and a second end.
@Suite struct MacroSessionEdgeTests {
    var fixture = MacroSessionFixture()

    /// View ▸ Screen after the session ended starts the connection again, as Try Again does: a
    /// `before` macro that stopped it stops this one too.
    @Test func aSwitchAfterTheEndStartsTheConnection() {
        #expect(MacroConnectKind.screenSwitch(sessionEnded: false, reconnecting: false) == .screenSwitch)
        #expect(MacroConnectKind.screenSwitch(sessionEnded: true, reconnecting: false) == .tryAgain)
    }

    /// A switch during a reconnect's wait (the session ended, its end not shown) stays in the
    /// connection, as the reconnect does.
    @Test func aSwitchWhileReconnectingStaysInTheConnection() {
        #expect(MacroConnectKind.screenSwitch(sessionEnded: true, reconnecting: true) == .screenSwitch)
    }

    /// A Focused Monitor mirror restarted in place on another screen carries on the same
    /// connect: its `before` macros, already run, don't run again, and its `ready` ones run
    /// once the restart's session reaches HelloAck.
    @Test mutating func aRestartInPlaceRunsNoBeforeMacroAgain() {
        let list = [fixture.macro("Wake", .before, stops: true), fixture.macro("Layout", .ready)]
        #expect(fixture.finish(fixture.connect(.person, list)).startsSession)
        let restart = fixture.connect(.restart, list)
        #expect(restart.batches.isEmpty && restart.startsSession)
        #expect(fixture.reach(list).ran == ["Layout"])
        #expect(
            fixture.session.continues(
                .restart, machineID: fixture.machineID, destination: fixture.destination))
    }

    /// A try or a switch to the same machine and destination goes on with these rules; a new
    /// connection, another machine or another destination starts new ones.
    @Test func whichConnectsGoOnWithTheseRules() {
        let session = fixture.session
        let (id, destination) = (fixture.machineID, fixture.destination)
        #expect(session.continues(.reconnectTry, machineID: id, destination: destination))
        #expect(session.continues(.screenSwitch, machineID: id, destination: destination))
        #expect(!session.continues(.person, machineID: id, destination: destination))
        #expect(!session.continues(.tryAgain, machineID: id, destination: destination))
        #expect(!session.continues(.reconnectTry, machineID: UUID(), destination: destination))
        #expect(!session.continues(.screenSwitch, machineID: id, destination: "person@192.0.2.10"))
    }

    @Test mutating func aHelloAckAfterTheEndDoesNothing() {
        let list = [fixture.macro("Layout", .ready)]
        _ = fixture.finish(fixture.connect(.person, list))
        #expect(fixture.handle(.end(list: list)).endsDeparting == [nil])
        #expect(fixture.reach(list).isEmpty)
        #expect(fixture.handle(.runMacro(id: list[0].id, list: list)).isEmpty)
        #expect(fixture.handle(.end(list: [fixture.macro("Bye", .disconnect)])).batches.isEmpty)
    }

    @Test mutating func aHelloAckAfterALostLinkDoesNothing() {
        let list = [fixture.macro("Layout", .ready)]
        _ = fixture.finish(fixture.connect(.person, list))
        _ = fixture.handle(.linkLost)
        #expect(fixture.reach(list).isEmpty)
    }

    @Test mutating func runMacrosRunDoesntApproveTheDisconnectMoment() {
        let bye = fixture.macro("Bye", .disconnect, approved: false)
        #expect(fixture.connect(.person, [bye]).asked == ["Bye"])
        #expect(fixture.handle(.answered(id: bye.id, .dontRun)).startsSession)
        _ = fixture.reach([bye])
        #expect(fixture.handle(.runMacro(id: bye.id, list: [bye])).asked == ["Bye"])
        _ = fixture.finish(fixture.handle(.answered(id: bye.id, .run)))
        let ending = fixture.handle(.end(list: [bye]))
        #expect(ending.batches.isEmpty)
        #expect(ending.logged["Bye"] == .notApproved)
    }

    @Test mutating func runMacrosRunDoesntApproveTheReadyMoment() {
        let layout = fixture.macro("Layout", .ready, approved: false)
        _ = fixture.connect(.person, [layout])
        _ = fixture.handle(.answered(id: layout.id, .dontRun))
        _ = fixture.reach([layout])
        _ = fixture.handle(.runMacro(id: layout.id, list: [layout]))
        let manual = fixture.handle(.answered(id: layout.id, .run))
        #expect(manual.ran == ["Layout"])
        _ = fixture.finish(manual)
        _ = fixture.connect(.screenSwitch, [layout])
        #expect(fixture.reach([layout]).ran.isEmpty)
        #expect(fixture.handle(.runMacro(id: layout.id, list: [layout])).ran == ["Layout"])
    }

    @Test(arguments: [false, true])
    mutating func aBeforeRunThatCouldntSignInPassesItsFailureOn(stops: Bool) {
        let list = [fixture.macro("Wake", .before, stops: stops), fixture.macro("Mount", .before)]
        let requests = fixture.connect(.person, list).requests
        let failure = TransportError.exited(status: 255, failure: .permissionDenied)
        let run = MacroRun(result: .notStarted(.noConnection), duration: .zero, channelError: failure)
        let actions = fixture.handle(.finished(runID: requests[0].runID, run))
        #expect(actions.failsStart == [failure])
        #expect(actions.cancelled.count == 1)
        #expect(!actions.startsSession && !actions.stopsSession)
        let rest = MacroRun(result: .stopped, duration: .zero)
        #expect(fixture.handle(.finished(runID: requests[1].runID, rest)).count == 1)
    }

    @Test mutating func aFullConnectionIsNotASignInFailure() {
        let list = [fixture.macro("Wake", .before)]
        let request = fixture.connect(.person, list).requests[0]
        let failure = TransportError.exited(status: 1, failure: .noRoomOnConnection)
        let run = MacroRun(result: .notStarted(.connectionFull), duration: .zero, channelError: failure)
        let actions = fixture.handle(.finished(runID: request.runID, run))
        #expect(actions.failsStart.isEmpty && actions.startsSession)
    }

    /// Another window's master lost as the channel opened: the session's own connect opens a
    /// new one, as it would with no macro.
    @Test mutating func aLostSharedConnectionIsNotASignInFailure() {
        let list = [fixture.macro("Wake", .before)]
        let request = fixture.connect(.person, list).requests[0]
        let failure = TransportError.exited(status: 255, failure: .sharedConnectionLost)
        let run = MacroRun(result: .notStarted(.noConnection), duration: .zero, channelError: failure)
        let actions = fixture.handle(.finished(runID: request.runID, run))
        #expect(actions.failsStart.isEmpty && actions.startsSession)
    }

    @Test(arguments: [false, true])
    mutating func aBeforeMacroWithABadMonitorNameIsLogged(stops: Bool) {
        let list = [fixture.macro("Wake", .before, stops: stops)]
        let actions = fixture.handle(
            .connect(.person, list: list, screen: .named("not a name!"), access: MacroAccess(fresh: true)))
        #expect(actions.batches.isEmpty)
        #expect(actions.logged["Wake"] == .badMonitorName)
        #expect(actions.stopsSession == stops)
        #expect(actions.startsSession == !stops)
    }

    /// Run Macro is the person's: it asks again and may sign in, with the window's asker.
    @Test mutating func runMacroMayOpenAConnectionWithTheWindowsAsker() {
        final class Asker: SignInAsker {
            func ask(_ question: SignInQuestion) async -> SignInAnswer { .cancel }
        }
        let asker = Asker()
        let layout = fixture.macro("Layout", .manual)
        _ = fixture.finish(fixture.connect(.person, [layout], access: MacroAccess(fresh: true, asker: asker)))
        _ = fixture.reach([layout])
        let access = fixture.handle(.runMacro(id: layout.id, list: [layout])).batches[0].requests[0].access
        #expect(access.fresh && access.opening)
        #expect(access.asker as? Asker === asker)
    }

    @Test mutating func runMacroWaitsForACancelledRunToEnd() {
        let layout = fixture.macro("Layout", .ready, runs: .firstConnect)
        let ready = fixture.live([layout])
        _ = fixture.connect(.screenSwitch, [layout])
        _ = fixture.reach([layout])
        #expect(fixture.handle(.runMacro(id: layout.id, list: [layout])).isEmpty)
        _ = fixture.finish(ready, with: .stopped)
        #expect(fixture.handle(.runMacro(id: layout.id, list: [layout])).ran == ["Layout"])
    }

    @Test mutating func aFirstConnectMacroThatNeverStartedRunsAtTheNextTry() {
        let layout = fixture.macro("Layout", .ready, runs: .firstConnect)
        _ = fixture.finish(fixture.live([layout]), with: .notStarted(.noConnection))
        _ = fixture.connect(.reconnectTry, [layout])
        #expect(fixture.reach([layout]).ran == ["Layout"])
    }

    /// Stopped before its text was sent (its turn never came, or a cancel as the channel opened).
    @Test mutating func aFirstConnectMacroStoppedBeforeItsTextWasSentRunsAtTheNextTry() {
        let layout = fixture.macro("Layout", .ready, runs: .firstConnect)
        let request = fixture.live([layout]).batches[0].requests[0]
        let unsent = MacroRun(result: .stopped, duration: .zero, mayHaveRun: false)
        _ = fixture.handle(.finished(runID: request.runID, unsent))
        _ = fixture.connect(.reconnectTry, [layout])
        #expect(fixture.reach([layout]).ran == ["Layout"])
    }

    @Test mutating func aFirstConnectMacroThatRanDoesntRunAgain() {
        let layout = fixture.macro("Layout", .ready, runs: .firstConnect)
        _ = fixture.finish(fixture.live([layout]), with: .exited(1))
        _ = fixture.connect(.reconnectTry, [layout])
        #expect(fixture.reach([layout]).ran.isEmpty)
    }

    @Test mutating func repeatedIDsAreAskedAboutOnce() {
        let first = fixture.macro("Wake", .before, approved: false)
        var second = first
        second.name = "Wake again"
        #expect(fixture.connect(.person, [first, second]).asked == ["Wake"])
        #expect(fixture.handle(.answered(id: first.id, .run)).ran == ["Wake"])
    }

    @Test mutating func aSecondEndLeavesTheDepartingBatchAlone() {
        let list = [fixture.macro("Bye", .disconnect)]
        _ = fixture.live(list)
        let ending = fixture.handle(.end(list: list))
        #expect(ending.ran == ["Bye"])
        #expect(fixture.handle(.end(list: list), after: 1).endsDeparting.isEmpty)
        #expect(fixture.finish(ending).endsDeparting == [ending.batches[0].id])
    }
}

extension [MacroAction] {
    var failsStart: [TransportError] {
        compactMap { if case .failStart(let error) = $0 { error } else { nil } }
    }
}
