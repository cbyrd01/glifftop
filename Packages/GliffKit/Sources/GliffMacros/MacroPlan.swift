public import Foundation

/// Which macros a moment runs (spec 3.2 and 3.4): the list's enabled macros of that moment whose
/// script can run, in list order. A "first connect only" `before` or `ready` macro runs once
/// per connection (`ranOnce` holds those run so far); with automatic runs off, only `manual`
/// macros run. Of macros that share an id, only the first is taken, as `Machine.fitting` does.
public enum MacroPlan {
    public static func macros(
        for moment: MacroMoment, in list: [Macro], ranOnce: Set<UUID>, automatic: Bool = true
    ) -> [Macro] {
        guard automatic || moment == .manual else { return [] }
        var seen: Set<UUID> = []
        return list.filter { macro in
            seen.insert(macro.id).inserted && macro.moment == moment
                && !(runsOnce(macro) && ranOnce.contains(macro.id)) && macro.isEnabled
                && macro.canRun
        }
    }

    /// Whether `macro` runs only once per connection.
    static func runsOnce(_ macro: Macro) -> Bool {
        (macro.moment == .before || macro.moment == .ready) && macro.runs == .firstConnect
    }
}
