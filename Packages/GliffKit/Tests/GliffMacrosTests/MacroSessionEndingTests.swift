import Foundation
import GliffTransport
import Testing

@testable import GliffMacros

/// One window's macro rules at a session's end (spec 3.2 and 3.3).
@Suite struct MacroSessionEndingTests {
    private var window = MacroSessionFixture()

    @Test mutating func disconnectRunsItsMacrosThenEndsTheSession() {
        let list = [window.macro("Bye", .disconnect), window.macro("Later", .disconnect)]
        _ = window.live(list)
        let ended = window.handle(.end(list: list))
        #expect(ended.ran == ["Bye", "Later"])
        #expect(ended.endsDeparting.isEmpty)
        #expect(ended.deadlines == [window.start.advanced(by: .seconds(5))])
        #expect(ended.requests.allSatisfy { $0.context.output == "HEADLESS-2" && !$0.context.reconnecting })
        let done = window.finish(ended, with: .exited(3))
        #expect(done.endsDeparting == ended.batches.map(\.id))
        #expect(done.logged["Bye"] == .exited(3))
    }

    @Test mutating func aSwitchRunsNoDisconnectMacros() {
        let list = [window.macro("Bye", .disconnect)]
        _ = window.live(list)
        #expect(window.connect(.screenSwitch, list).ran.isEmpty)
        #expect(window.reach(list).ran.isEmpty)
    }

    @Test mutating func noDisconnectMacrosAfterALostLinkOrBeforeHelloAck() {
        let list = [window.macro("Bye", .disconnect)]
        _ = window.finish(window.connect(.person, list))
        let early = window.handle(.end(list: list))
        #expect(early.ran.isEmpty)
        #expect(early.endsDeparting == [nil])
        _ = window.live(list)
        _ = window.handle(.linkLost)
        let lost = window.handle(.end(list: list))
        #expect(lost.ran.isEmpty)
        #expect(lost.endsDeparting == [nil])
    }

    @Test mutating func noDisconnectMacrosWhileInterruptedOrReconnecting() {
        let list = [window.macro("Bye", .disconnect)]
        _ = window.live(list)
        _ = window.handle(.interrupted(true))
        #expect(window.handle(.end(list: list)).ran.isEmpty)
        _ = window.live(list)
        _ = window.handle(.interrupted(true))
        _ = window.handle(.interrupted(false))
        #expect(window.handle(.end(list: list)).ran == ["Bye"])
        _ = window.live(list)
        _ = window.handle(.linkLost)
        _ = window.connect(.reconnectTry, list)
        #expect(window.handle(.end(list: list)).ran.isEmpty)
    }

    @Test mutating func disconnectCancelsReadyAndManualRuns() {
        let list = [
            window.macro("Layout", .ready), window.macro("Manual", .manual), window.macro("Bye", .disconnect),
        ]
        let ready = window.live(list)
        let manual = window.handle(.runMacro(id: list[1].id, list: list))
        let ended = window.handle(.end(list: list))
        #expect(Set(ended.cancelled) == Set((ready + manual).batches.map(\.id)))
        #expect(ended.ran == ["Bye"])
        let stopped = window.finish(ready + manual, with: .stopped)
        #expect(stopped.logged == ["Layout": .stopped, "Manual": .stopped])
        #expect(stopped.endsDeparting.isEmpty)
    }

    @Test mutating func endingClosesTheQuestions() {
        let list = [window.macro("Wake", .before, approved: false)]
        _ = window.connect(.person, list)
        let ended = window.handle(.end(list: list))
        #expect(ended.closesQuestions)
        #expect(window.handle(.answered(id: list[0].id, .run)).isEmpty)
    }

    @Test mutating func aNewConnectionCancelsTheWindowsRunsButNotDeparting() {
        let list = [window.macro("Layout", .ready), window.macro("Bye", .disconnect)]
        _ = window.live(list)
        let departing = window.handle(.end(list: list))
        let ready = window.live(list)
        let switched = window.connect(.screenSwitch, list)
        #expect(switched.cancelled == ready.batches.map(\.id))
        let reachedAgain = window.reach(list)
        let fresh = window.connect(.person, list)
        #expect(fresh.cancelled == reachedAgain.batches.map(\.id))
        #expect(window.finish(departing).endsDeparting == departing.batches.map(\.id))
    }

    @Test mutating func aScreenSwitchCancelsTheOldScreensReadyRunsOnly() {
        let list = [window.macro("Layout", .ready), window.macro("Manual", .manual)]
        let ready = window.live(list)
        _ = window.handle(.runMacro(id: list[1].id, list: list))
        #expect(window.connect(.screenSwitch, list).cancelled == ready.batches.map(\.id))
    }

    @Test mutating func theDisconnectDeadlineClosesRunsAndEndsTheSession() {
        let list = [window.macro("Bye", .disconnect)]
        _ = window.live(list)
        let ended = window.handle(.end(list: list))
        let batch = ended.batches.map(\.id)
        #expect(window.handle(.tick, after: 4.9).isEmpty)
        let due = window.handle(.tick, after: 5)
        #expect(due.cancelled == batch)
        #expect(due.endsDeparting == batch)
        #expect(window.handle(.tick, after: 6).isEmpty)
        let late = window.finish(ended, with: .stopped, after: 6)
        #expect(late.logged["Bye"] == .stopped)
        #expect(late.endsDeparting.isEmpty)
    }

    @Test mutating func aDepartingRunDoesntStopTheNextConnection() {
        let list = [window.macro("Bye", .disconnect), window.macro("Wake", .before, stops: true)]
        _ = window.live(list)
        let departing = window.handle(.end(list: list))
        let next = window.connect(.person, list)
        let failed = window.finish(departing, with: .exited(1))
        #expect(!failed.stopsSession)
        #expect(window.finish(next).startsSession)
    }
}
