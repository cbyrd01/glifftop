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

extension MacroMoment {
    /// The moment in a sentence: "It runs once the screen exists".
    var phrase: String {
        switch self {
        case .before: "before the session starts"
        case .ready: "once the screen exists"
        case .manual: "only from Run Macro"
        case .disconnect: "when you disconnect"
        }
    }
}

extension MacroRuns {
    /// How often, in a sentence.
    var phrase: String {
        switch self {
        case .everyConnect: "each time you connect"
        case .firstConnect: "once when you connect, not again on a reconnect"
        }
    }
}

extension Macro {
    /// When it runs, in a sentence: "once the screen exists, each time you connect".
    var sentence: String { moment.readsRuns ? "\(moment.phrase), \(runs.phrase)" : moment.phrase }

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
