public import Foundation
public import GliffMacros

/// Why the machine sheet can't save a machine's macros.
public enum MacroListProblem: Equatable, Sendable {
    /// More than `MacroLimits.macrosPerMachine`.
    case tooMany
    /// The scripts together pass `MacroLimits.machineScriptBytes`.
    case tooLarge
    /// This macro's script passes `MacroLimits.scriptBytes`.
    case scriptTooLarge(UUID)
}

extension MachineList {
    /// Whether `macros` fit a machine's limits: nil when they do.
    public static func validate(macros: [Macro]) -> MacroListProblem? {
        if macros.count > MacroLimits.macrosPerMachine { return .tooMany }
        if let big = macros.first(where: { $0.script.utf8.count > MacroLimits.scriptBytes }) {
            return .scriptTooLarge(big.id)
        }
        let bytes = macros.reduce(0) { $0 + $1.script.utf8.count }
        return bytes > MacroLimits.machineScriptBytes ? .tooLarge : nil
    }

    /// `machine`'s macros as saving it would keep them, before the limits: its own (unapproved
    /// when its destination changed: an approval names its host), then those of the machine
    /// its destination would replace whose ids it hasn't, unapproved (an approval names its
    /// machine).
    public func macrosAfterSave(_ machine: Machine) -> [Macro] {
        let destination = Self.trimmed(machine.destination)
        var macros = machine.macros
        let stored = machines.first { $0.id == machine.id }
        if let stored, stored.destination != destination {
            for index in macros.indices { macros[index].approval = nil }
        }
        var ids = Set(macros.map(\.id))
        for other in machines where other.destination == destination && other.id != machine.id {
            for var macro in other.macros where ids.insert(macro.id).inserted {
                macro.approval = nil
                macros.append(macro)
            }
        }
        return macros
    }

    /// Always Run: seals machine `machineID`'s macro for this Mac, from the machine as stored,
    /// only while it is still what the question showed: `shown`'s script byte for byte, its
    /// moment, and `destination`. Else it changed since the question, and nothing is kept; nor
    /// is anything when the script can't run or there is no key.
    public mutating func approve(
        _ shown: Macro, destination: String, of machineID: UUID, sealer: some MacroSealer
    ) {
        guard var machine = machines.first(where: { $0.id == machineID }),
            machine.destination == Self.trimmed(destination),
            let index = machine.macros.firstIndex(where: { $0.id == shown.id }),
            machine.macros[index].hasScript(shown.script), machine.macros[index].moment == shown.moment,
            let approval = MacroApproval.approval(
                for: machine.macros[index], machineID: machine.id, destination: machine.destination,
                sealer: sealer)
        else { return }
        machine.macros[index].approval = approval
        save(machine)
    }
}

extension Machine {
    /// Whether `macro`'s stored approval is this Mac's for this machine, its destination, the
    /// macro's moment and its script.
    public func isApproved(_ macro: Macro, sealer: some MacroSealer) -> Bool {
        MacroApproval.isApproved(macro, machineID: id, destination: destination, sealer: sealer)
    }
}
