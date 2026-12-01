import Foundation
import GliffMacros
import Testing

@testable import GliffMachines

/// The machine sheet's drag: the dragged macros, in their order, before a macro or at the end.
@Suite struct MacroOrderTests {
    private var machine = Machine(name: "Desk", destination: "omarchy")

    init() {
        machine.macros = ["A", "B", "C", "D"].map {
            Macro(
                name: $0, moment: .ready, runs: .everyConnect, script: "echo\n", stopsSessionOnFailure: false)
        }
    }

    private func id(_ name: String) -> UUID { machine.macros.first { $0.name == name }!.id }
    private var names: [String] { machine.macros.map(\.name) }

    @Test mutating func draggedMacrosGoBeforeTheTarget() {
        machine.moveMacros([id("D"), id("B")], before: id("A"))
        #expect(names == ["B", "D", "A", "C"])
    }

    @Test mutating func draggedMacrosGoToTheEnd() {
        machine.moveMacros([id("A")], before: nil)
        #expect(names == ["B", "C", "D", "A"])
    }

    /// A target among the dragged ones: they land where it was, before the next one left.
    @Test mutating func aTargetBeingDraggedKeepsItsPlace() {
        machine.moveMacros([id("B"), id("D")], before: id("B"))
        #expect(names == ["A", "B", "D", "C"])
    }

    @Test mutating func unknownIDsChangeNothing() {
        machine.moveMacros([UUID()], before: id("A"))
        #expect(names == ["A", "B", "C", "D"])
    }
}
