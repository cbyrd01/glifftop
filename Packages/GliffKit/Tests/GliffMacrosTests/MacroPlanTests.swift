import Foundation
import Testing

@testable import GliffMacros

/// Which macros a moment runs (spec 3.4).
@Suite struct MacroPlanTests {
    private let fixture = MacroSessionFixture()

    private func macro(_ name: String, _ moment: MacroMoment, runs: MacroRuns = .everyConnect) -> Macro {
        fixture.macro(name, moment, runs: runs, approved: false)
    }

    @Test func aMomentsEnabledMacrosInListOrder() {
        var off = macro("Off", .ready)
        off.isEnabled = false
        let list = [macro("B", .ready), macro("Before", .before), off, macro("A", .ready)]
        #expect(MacroPlan.macros(for: .ready, in: list, ranOnce: []).map(\.name) == ["B", "A"])
    }

    @Test func aBrokenScriptIsNeverPlanned() {
        var broken = macro("Broken", .ready)
        broken.script = "echo \u{1B}[31m\n"
        #expect(broken.isEnabled)
        #expect(MacroPlan.macros(for: .ready, in: [broken], ranOnce: []).isEmpty)
    }

    @Test(arguments: [MacroMoment.before, .ready])
    func firstConnectOnlyRunsOncePerConnection(moment: MacroMoment) {
        let once = macro("Once", moment, runs: .firstConnect)
        #expect(MacroPlan.macros(for: moment, in: [once], ranOnce: []).count == 1)
        #expect(MacroPlan.macros(for: moment, in: [once], ranOnce: [once.id]).isEmpty)
        let every = macro("Every", moment)
        #expect(MacroPlan.macros(for: moment, in: [every], ranOnce: [every.id]).count == 1)
    }

    @Test(arguments: MacroMoment.allCases)
    func automaticRunsOffLeavesOnlyManual(moment: MacroMoment) {
        let planned = MacroPlan.macros(for: moment, in: [macro("M", moment)], ranOnce: [], automatic: false)
        #expect(planned.count == (moment == .manual ? 1 : 0))
    }
}
