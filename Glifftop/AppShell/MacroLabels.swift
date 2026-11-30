import GliffMachines
import GliffMacros

/// The words the machine sheet, the editor and the session window use for a macro's moment
/// and how often it runs.
extension MacroMoment {
    var label: String {
        switch self {
        case .before: "Before the session"
        case .ready: "Once the screen exists"
        case .manual: "Only from Run Macro"
        case .disconnect: "When I disconnect"
        }
    }
}

extension MacroRuns {
    var label: String {
        switch self {
        case .everyConnect: "Every connect"
        case .firstConnect: "First connect only"
        }
    }
}

extension Macro {
    /// When it runs, in a list's words: "Once the screen exists, every connect".
    var summary: String {
        moment.readsRuns ? "\(moment.label), \(runs.label.lowercased())" : moment.label
    }
}

extension MacroListProblem {
    /// Why the machine sheet kept nothing.
    var message: String {
        switch self {
        case .tooMany: "A machine keeps at most \(MacroLimits.macrosPerMachine) macros."
        case .tooLarge: "Its scripts together are over \(MacroLimits.machineScriptBytes / 1024) KB."
        case .scriptTooLarge: "A script is over \(MacroLimits.scriptBytes / 1024) KB."
        }
    }
}
