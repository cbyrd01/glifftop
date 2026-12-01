import Foundation
import GliffTransport
import Testing

@testable import GliffMacros

/// One window's macro rules up to the session's end (spec 3.1, 3.2 and 3.4).
@Suite struct MacroSessionTests {
    private var window = MacroSessionFixture()

    @Test mutating func aPersonsConnectAsksThenRuns() {
        let wake = window.macro("Wake", .before, approved: false)
        let layout = window.macro("Layout", .ready, approved: false)
        let bye = window.macro("Bye", .disconnect, approved: false)
        let manual = window.macro("Manual", .manual, approved: false)
        let list = [wake, layout, bye, manual]
        let asked = window.connect(.person, list)
        #expect(asked.asked == ["Wake", "Layout", "Bye"])
        #expect(!asked.startsSession)
        #expect(window.handle(.answered(id: layout.id, .run)).isEmpty)
        #expect(window.handle(.answered(id: bye.id, .dontRun)).isEmpty)
        let before = window.handle(.answered(id: wake.id, .run))
        #expect(before.ran == ["Wake"])
        #expect(window.finish(before).startsSession)
        #expect(window.reach(list).ran == ["Layout"])
    }

    @Test mutating func anApprovedConnectAsksNothing() {
        let list = [window.macro("Wake", .before), window.macro("Layout", .ready)]
        let actions = window.connect(.person, list)
        #expect(actions.asked.isEmpty)
        #expect(actions.ran == ["Wake"])
        #expect(window.finish(actions).startsSession)
    }

    @Test mutating func aConnectWithNoBeforeMacroStartsAtOnce() {
        #expect(window.connect(.person, [window.macro("Layout", .ready)]).startsSession)
    }

    @Test(arguments: [MacroConnectKind.reconnectTry, .screenSwitch])
    mutating func aTryNeverAsks(kind: MacroConnectKind) {
        let list = [window.macro("Wake", .before, approved: false), window.macro("Ok", .before)]
        _ = window.live([window.macro("Ok", .before)])
        let actions = window.connect(kind, list)
        #expect(actions.asked.isEmpty)
        #expect(actions.logged["Wake"] == .notApproved)
        #expect(actions.ran == ["Ok"])
    }

    @Test mutating func runAndDontRunHoldAcrossTriesAndSwitches() {
        let run = window.macro("Run", .ready, approved: false)
        let skip = window.macro("Skip", .ready, approved: false)
        let list = [run, skip]
        _ = window.connect(.person, list)
        _ = window.handle(.answered(id: run.id, .run))
        _ = window.handle(.answered(id: skip.id, .dontRun))
        for kind in [MacroConnectKind.reconnectTry, .screenSwitch] {
            let reached = window.reach(list)
            #expect(reached.ran == ["Run"])
            #expect(reached.logged["Skip"] == .notApproved)
            #expect(window.connect(kind, list).asked.isEmpty)
        }
        #expect(window.connect(.tryAgain, list).asked == ["Run", "Skip"])
    }

    @Test mutating func firstConnectRunsOncePerConnection() {
        let once = window.macro("Once", .ready, runs: .firstConnect)
        let wake = window.macro("Wake", .before, runs: .firstConnect)
        let list = [wake, once]
        #expect(window.connect(.person, list).ran == ["Wake"])
        #expect(window.reach(list).ran == ["Once"])
        for kind in [MacroConnectKind.reconnectTry, .screenSwitch] {
            #expect(window.connect(kind, list).ran.isEmpty)
            #expect(window.reach(list).ran.isEmpty)
        }
        #expect(window.connect(.tryAgain, list).ran == ["Wake"])
    }

    @Test mutating func everyConnectRunsAfterEachTryAndSwitch() {
        let every = window.macro("Every", .ready)
        _ = window.live([every])
        let tried = window.connect(.reconnectTry, [every])
        #expect(tried.startsSession)
        let afterTry = window.reach([every]).requests
        #expect(afterTry.map(\.macro.name) == ["Every"])
        #expect(afterTry.first?.context.reconnecting == true)
        _ = window.connect(.screenSwitch, [every])
        let afterSwitch = window.reach([every]).requests
        #expect(afterSwitch.map(\.macro.name) == ["Every"])
        #expect(afterSwitch.first?.context.reconnecting == false)
        #expect(afterSwitch.first?.context.output == "HEADLESS-2")
    }

    @Test mutating func stopOnFailureStopsAPersonsConnect() {
        let list = [window.macro("Wake", .before, stops: true), window.macro("Next", .before)]
        let before = window.connect(.person, list)
        let first = before.requests[0]
        let failed = window.handle(
            .finished(runID: first.runID, MacroRun(result: .exited(1), duration: .zero)))
        #expect(failed.stopsSession)
        #expect(!failed.startsSession)
        #expect(failed.cancelled == before.batches.map(\.id))
        #expect(failed.logged["Wake"] == .exited(1))
    }

    @Test mutating func stopOnFailureOnATryIsLoggedAndTheTryGoesOn() {
        let list = [window.macro("Wake", .before, stops: true)]
        _ = window.live(list)
        let after = window.finish(window.connect(.reconnectTry, list), with: .timedOut(seconds: 10))
        #expect(!after.stopsSession)
        #expect(after.startsSession)
        #expect(after.logged["Wake"] == .timedOut(seconds: 10))
    }

    @Test mutating func dontRunAndCancelNeverStopTheSession() {
        let skipped = window.macro("Skipped", .before, approved: false, stops: true)
        let stopped = window.macro("Stopped", .before, stops: true)
        _ = window.connect(.person, [skipped, stopped])
        let before = window.handle(.answered(id: skipped.id, .dontRun))
        #expect(before.logged["Skipped"] == .notApproved)
        let after = window.finish(before, with: .stopped)
        #expect(!after.stopsSession)
        #expect(after.startsSession)
    }

    @Test mutating func eachMomentReadsTheCurrentList() {
        let wake = window.macro("Wake", .before)
        _ = window.finish(window.connect(.person, [wake]))
        let added = window.macro("Added", .ready)
        #expect(window.reach([wake, added]).ran == ["Added"])
    }

    @Test mutating func anEditedMacroAfterConnectIsSkipped() {
        var layout = window.macro("Layout", .ready, approved: false)
        _ = window.connect(.person, [layout])
        _ = window.handle(.answered(id: layout.id, .run))
        layout.script = "echo changed\n"
        let reached = window.reach([layout])
        #expect(reached.ran.isEmpty)
        #expect(reached.logged["Layout"] == .notApproved)
    }

    @Test mutating func aBrokenScriptNeverRuns() {
        var broken = window.macro("Broken", .ready)
        broken.script = "echo \u{0}\n"
        broken = window.approved(broken)
        #expect(window.connect(.person, [broken]).asked.isEmpty)
        let reached = window.reach([broken])
        #expect(reached.ran.isEmpty)
        #expect(window.handle(.runMacro(id: broken.id, list: [broken])).isEmpty)
    }

    @Test mutating func runMacroAsksWhenUnapproved() {
        let manual = window.macro("Manual", .manual, approved: false)
        _ = window.live([manual])
        #expect(window.handle(.runMacro(id: manual.id, list: [manual])).asked == ["Manual"])
        let ran = window.handle(.answered(id: manual.id, .run))
        #expect(ran.ran == ["Manual"])
        #expect(ran.requests.first?.access.opening == true)
        _ = window.finish(ran)
        #expect(window.handle(.runMacro(id: manual.id, list: [manual])).ran == ["Manual"])
        let approved = window.macro("Approved", .manual)
        #expect(window.handle(.runMacro(id: approved.id, list: [approved])).ran == ["Approved"])
    }

    /// Run Macro lists every moment's enabled macros and runs each as `manual`, a `disconnect`
    /// one with 30 s (spec 7.5).
    @Test mutating func runMacroRunsAnyMomentsMacroAsManual() {
        let bye = window.macro("Bye", .disconnect)
        var wake = window.macro("Wake", .before)
        wake.timeLimit = 20
        wake = window.approved(wake)
        var off = window.macro("Off", .ready)
        off.isEnabled = false
        let list = [bye, wake, off]
        _ = window.live(list)
        let byeRun = window.handle(.runMacro(id: bye.id, list: list)).requests
        #expect(byeRun.map(\.context.moment) == [.manual])
        #expect(byeRun.map(\.macro.timeLimit) == [30])
        let wakeRun = window.handle(.runMacro(id: wake.id, list: list)).requests
        #expect(wakeRun.map(\.context.moment) == [.manual])
        #expect(wakeRun.map(\.macro.timeLimit) == [20])
        #expect(window.handle(.runMacro(id: off.id, list: list)).isEmpty)
    }

    /// A macro already running isn't started again.
    @Test mutating func runMacroWhileItRunsDoesNothing() {
        let manual = window.macro("Manual", .manual)
        _ = window.live([manual])
        let first = window.handle(.runMacro(id: manual.id, list: [manual]))
        #expect(window.handle(.runMacro(id: manual.id, list: [manual])).isEmpty)
        _ = window.finish(first)
        #expect(window.handle(.runMacro(id: manual.id, list: [manual])).ran == ["Manual"])
    }

    @Test mutating func runMacroAfterDontRunAsksAgain() {
        let manual = window.macro("Manual", .manual, approved: false)
        _ = window.live([manual])
        _ = window.handle(.runMacro(id: manual.id, list: [manual]))
        #expect(window.handle(.answered(id: manual.id, .dontRun)).isEmpty)
        #expect(window.handle(.runMacro(id: manual.id, list: [manual])).asked == ["Manual"])
    }

    @Test mutating func runMacroWaitsForTheSession() {
        let manual = window.macro("Manual", .manual)
        #expect(window.handle(.runMacro(id: manual.id, list: [manual])).isEmpty)
        _ = window.connect(.person, [manual])
        #expect(window.handle(.runMacro(id: manual.id, list: [manual])).isEmpty)
    }

    @Test mutating func automaticRunsOffRunsOnlyRunMacro() {
        let list = [
            window.macro("Wake", .before), window.macro("Layout", .ready),
            window.macro("Bye", .disconnect), window.macro("Manual", .manual),
        ]
        _ = window.handle(.automaticRuns(false))
        let connected = window.connect(.person, list)
        #expect(connected.ran.isEmpty)
        #expect(connected.asked.isEmpty)
        #expect(connected.startsSession)
        #expect(window.reach(list).ran.isEmpty)
        #expect(window.handle(.runMacro(id: list[3].id, list: list)).ran == ["Manual"])
        let ended = window.handle(.end(list: list))
        #expect(ended.ran.isEmpty)
        #expect(ended.endsDeparting == [nil])
    }

    @Test mutating func readyAndDisconnectNeverOpenAConnection() {
        let list = [window.macro("Layout", .ready), window.macro("Bye", .disconnect)]
        let ready = window.live(list).requests
        let bye = window.handle(.end(list: list)).requests
        for request in ready + bye {
            #expect(!request.access.opening)
            #expect(request.access.asker == nil)
        }
        #expect((ready + bye).count == 2)
    }

    @Test mutating func aBeforeMacroHasTheConnectsAccess() {
        let actions = window.connect(
            .person, [window.macro("Wake", .before)], access: MacroAccess(fresh: true))
        #expect(actions.requests.first?.access.fresh == true)
        #expect(actions.requests.first?.context.output == nil)
    }
}
