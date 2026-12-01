import Foundation
import GliffTransport
import Testing

@testable import GliffMacros

/// What the session window shows from the rules: which macro stopped the session, whether a
/// question comes from Run Macro, which macros Run Macro can run, and which failures badge.
@Suite struct MacroSessionWindowTests {
    private var window = MacroSessionFixture()

    @Test mutating func aFailedBeforeRunStopsTheSessionNamingIt() {
        let list = [window.macro("Wake", .before, stops: true)]
        let stopped = window.finish(window.connect(.person, list), with: .exited(1))
        #expect(stopped.stoppedBy == [MacroFailure(name: "Wake", result: .exited(1))])
    }

    @Test mutating func aBadMonitorNameStopsTheSessionNamingItsMacro() {
        let list = [window.macro("Plain", .before), window.macro("Wake", .before, stops: true)]
        let actions = window.handle(
            .connect(.person, list: list, screen: .named("not a name!"), access: MacroAccess(fresh: true)))
        #expect(actions.stoppedBy == [MacroFailure(name: "Wake", result: .badMonitorName)])
    }

    @Test mutating func onlyRunMacrosQuestionsAreAtRunMacro() {
        let manual = window.macro("Manual", .manual, approved: false)
        #expect(
            window.connect(.person, [window.macro("Wake", .before, approved: false), manual]).asked == [
                "Wake"
            ])
        #expect(!window.session.asksAtRunMacro)
        _ = window.handle(
            .connect(.person, list: [manual], screen: .virtual, access: MacroAccess(fresh: true)))
        _ = window.reach([manual])
        #expect(window.handle(.runMacro(id: manual.id, list: [manual])).asked == ["Manual"])
        #expect(window.session.asksAtRunMacro)
    }

    @Test mutating func runMacroCanRunOnlyWhatItWould() {
        let manual = window.macro("Manual", .manual)
        var disabled = window.macro("Off", .manual)
        disabled.isEnabled = false
        let unasked = window.macro("Unasked", .manual, approved: false)
        #expect(!window.session.canRun(manual))
        _ = window.live([manual, disabled, unasked])
        #expect(window.session.canRun(manual) && window.session.canRun(unasked))
        #expect(!window.session.canRun(disabled))
        let running = window.handle(.runMacro(id: manual.id, list: [manual]))
        #expect(!window.session.canRun(manual))
        _ = window.finish(running)
        #expect(window.session.canRun(manual))
        _ = window.handle(.runMacro(id: unasked.id, list: [unasked]))
        #expect(!window.session.canRun(manual))
        _ = window.handle(.answered(id: unasked.id, .dontRun))
        _ = window.handle(.interrupted(true))
        #expect(!window.session.canRun(manual))
    }

    @Test(arguments: MacroMoment.allCases)
    func onlyReadyAndManualFailuresBadge(_ moment: MacroMoment) {
        #expect(moment.badgesFailure == (moment == .ready || moment == .manual))
    }
}

extension [MacroAction] {
    /// Each `stopSession`'s failure.
    var stoppedBy: [MacroFailure] {
        compactMap { if case .stopSession(let failure) = $0 { failure } else { nil } }
    }
}
