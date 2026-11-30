import Foundation
import GliffMachines
import GliffMacros
import SwiftUI

/// The machine sheet's Macros, in run order: each with its checkbox (`isEnabled`), when it
/// runs, "Asks first" or "Can't run", Edit… and a remove button; drag to reorder. + adds one
/// from a template, opening the editor on the copy. Show Log and Clear Log act on the machine's
/// log at once; the macros' changes are the sheet's, kept by its Save.
struct MacroListSection: View {
    @Binding var machine: Machine
    /// The macro in the editor: a copy, which Done gives back.
    @State private var editing: Macro?
    /// Show Log found no log yet.
    @State private var noLog = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section("Macros") {
            ForEach(machine.macros) { macro in
                MacroRow(
                    macro: macro, isEnabled: enabled(macro.id),
                    asksFirst: !machine.isApproved(macro, sealer: MacroEnvironment.sealer),
                    edit: { editing = macro },
                    remove: { machine.macros.removeAll { $0.id == macro.id } })
            }
            .reorderable()
            HStack {
                Menu("Add Macro", systemImage: "plus") {
                    ForEach(MacroTemplates.all, id: \.name) { template in
                        Button(template.name) { editing = template.macro() }
                            .help(template.help)
                    }
                }
                .fixedSize()
                .disabled(machine.macros.count >= MacroLimits.macrosPerMachine)
                Spacer()
                if noLog {
                    Text("No runs yet")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Button("Show Log", action: showLog)
                Button("Clear Log") {
                    MacroEnvironment.logs.clear(machineID: machine.id)
                    noLog = false
                }
            }
        }
        .reorderContainer(for: Macro.self) { difference in
            let target: UUID? =
                switch difference.destination.position {
                case .before(let id): id
                case .end: nil
                }
            machine.moveMacros(difference.sources, before: target)
        }
        .sheet(item: $editing) { edit in
            MacroEditorView(macro: edit, host: machine.destination, screen: machine.options.screen) {
                keep($0)
            }
        }
    }

    private func enabled(_ id: UUID) -> Binding<Bool> {
        Binding(
            get: { machine.macros.first { $0.id == id }?.isEnabled ?? false },
            set: { value in
                guard let index = machine.macros.firstIndex(where: { $0.id == id }) else { return }
                machine.macros[index].isEnabled = value
            })
    }

    /// The editor's Done: the macro replaces the one it was copied from, or is added last.
    private func keep(_ macro: Macro) {
        if let index = machine.macros.firstIndex(where: { $0.id == macro.id }) {
            machine.macros[index] = macro
        } else {
            machine.macros.append(macro)
        }
    }

    private func showLog() {
        let id = machine.id
        Task {
            let url = await MacroEnvironment.logs.url(machineID: id)
            noLog = url == nil
            if let url { openURL(url) }
        }
    }
}

/// One macro in the list.
private struct MacroRow: View {
    let macro: Macro
    let isEnabled: Binding<Bool>
    let asksFirst: Bool
    let edit: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack {
            Toggle(macro.name, isOn: isEnabled)
                .disabled(!macro.canRun)
            Spacer()
            Text(macro.summary)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if !macro.canRun {
                Text("Can't run")
                    .foregroundStyle(.red)
            } else if asksFirst {
                Text("Asks first")
                    .foregroundStyle(.secondary)
            }
            Button("Edit…", action: edit)
            Button("Remove", systemImage: "minus.circle", action: remove)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Remove")
        }
        .contentShape(.rect)
        .onTapGesture(count: 2, perform: edit)
    }
}
