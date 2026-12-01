import GliffMachines
import GliffMacros
import SwiftUI

/// Connection ▸ Run Macro (spec 7.5): the session's machine's enabled macros, every moment, in
/// list order, from the stored list. Disabled without a streaming session, while interrupted or
/// reconnecting, or with no enabled macro; an item is disabled while its macro runs. One not
/// approved asks first.
struct MacroMenu: View {
    let model: SessionModel?

    var body: some View {
        let macros = model?.macros.menuMacros ?? []
        Menu("Run Macro") {
            ForEach(macros) { macro in
                Button(macro.name) { model?.macros.run(id: macro.id) }
                    .disabled(model?.macros.canRun(macro) != true)
            }
        }
        .disabled(model?.streamsOverLiveLink != true || macros.isEmpty)
    }
}
