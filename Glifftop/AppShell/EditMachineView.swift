import GliffMachines
import GliffSession
import GliffTransport
import SwiftUI

/// A machine in the sheet: an existing one (Edit…, Connection ▸ Edit Machine…) or a new one
/// (New Machine…, the + button).
struct MachineEdit: Identifiable {
    let id = UUID()
    var machine: Machine
    let isNew: Bool
}

/// The machine sheet: its name, host, options and macros. Save keeps it; a new one can Connect
/// too.
struct EditMachineView: View {
    let model: SessionModel
    @State var machine: Machine
    let isNew: Bool
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Field?
    /// The host Save refused, and why: shown while the field holds that host.
    @State private var refused: (host: String, message: String)?
    /// The sheet's own list of the host's monitors: the session's (View ▸ Screen) is left alone.
    @State private var screenList = ScreenList()
    /// A port typed in the options and not added yet: Return adds it rather than saving, and
    /// Save keeps it, or waits while it is no port.
    @State private var pendingPort = ""
    /// Why Save kept nothing: the macros pass a machine's limits.
    @State private var macroProblem: String?

    private enum Field { case name, host }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isNew ? "New Machine" : "Edit Machine")
                .font(.title2)
            Form {
                TextField("Name", text: $machine.name, prompt: Text(machine.destination))
                    .focused($focus, equals: .name)
                // As the connect field: a host, not a login.
                TextField("Host", text: $machine.destination, prompt: Text("ssh host"))
                    .textContentType(.URL)
                    .autocorrectionDisabled()
                    .writingToolsBehavior(.disabled)
                    .focused($focus, equals: .host)
                    // The running session's machine keeps its host: its reconnects and its
                    // record follow it.
                    .disabled(isSessionMachine)
                    .help(isSessionMachine ? hostLockedHelp : "")
                    .onChange(of: machine.destination) {
                        screenList.forget(unless: machine.destination)
                        // A monitor is another host's once the host changes.
                        if case .named = machine.options.screen { machine.options.screen = .focused }
                    }
                if let refused, refused.host == machine.destination {
                    Text(refused.message)
                        .foregroundStyle(.red)
                        .font(.callout)
                } else if let other {
                    Text("“\(other.name)” has this host: saving replaces it.")
                        .foregroundStyle(.secondary)
                        .font(.callout)
                }
                MachineOptionsForm(
                    options: $machine.options, screenList: screenList, host: machine.destination,
                    getScreens: { screenList.list(host: committed().destination) }, showsPorts: true)
                MacroListSection(machine: $machine)
            }
            .onPreferenceChange(PendingEntryKey.self) { pendingPort = $0 }
            HStack {
                if let macroProblem {
                    Text(macroProblem)
                        .foregroundStyle(.red)
                        .font(.callout)
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                if isNew {
                    Button("Connect") { if let saved = save() { connect(saved) } }
                        .disabled(!canSave)
                }
                Button("Save") { _ = save() }
                    .defaultAction(when: pendingPort.isEmpty)
                    .disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 520)
        .onAppear { screenList.asker = model.signIn.queue }
        .onDisappear { screenList.stop() }
        // Over this sheet: the window's own sheet can't show while this one does.
        .signInSheet(model.signIn)
    }

    /// Whether it's the machine of a window's session, running or ended: a window finds its
    /// machine by host, so the host can't change until each such session is closed.
    private var isSessionMachine: Bool {
        !isNew && OpenSessions.shared.models.contains { $0.machine?.id == machine.id }
    }

    private var hostLockedHelp: String {
        guard model.machine?.id == machine.id else {
            return "Close its other sessions to change the host"
        }
        return model.canDisconnect ? "Disconnect to change the host" : "Close the session to change the host"
    }

    /// Another machine with the host typed: saving this one replaces it.
    private var other: Machine? {
        guard let found = model.machines.list.machine(for: machine.destination), found.id != machine.id
        else { return nil }
        return found
    }

    /// The machine as its fields show it, text still being composed included.
    private func committed() -> Machine {
        if let text = TextComposition.commit() {
            switch focus {
            case .name: machine.name = text
            case .host: machine.destination = text
            case nil: break
            }
        }
        return machine
    }

    /// Whether Save can keep the port still typed, if any.
    private var canSave: Bool { machine.options.keeping(typed: pendingPort) != nil }

    /// Keeps the machine, with a port still typed, if its host is a valid ssh destination (an
    /// empty name becomes the host), and closes the sheet; else says why.
    private func save() -> Machine? {
        macroProblem = nil
        var saved = committed()
        guard let options = saved.options.keeping(typed: pendingPort) else { return nil }
        saved.options = options
        do throws(SSHTargetError) {
            saved.destination = try SSHTarget(saved.destination).value
        } catch {
            refused = (saved.destination, error.message)
            return nil
        }
        saved.name = saved.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if saved.name.isEmpty { saved.name = saved.destination }
        let macros = model.machines.list.macrosAfterSave(saved)
        if let problem = MachineList.validate(macros: macros) {
            let joined = macros.count > saved.macros.count
            macroProblem =
                problem.message + (joined ? " That counts the macros of the machine with this host." : "")
            return nil
        }
        model.machines.saveEdit(saved)
        OpenSessions.shared.machineSaved(saved)
        dismiss()
        return saved
    }

    private func connect(_ saved: Machine) {
        try? model.connect(
            to: saved.destination, options: model.tabOptions(saved.options, for: saved.destination))
    }
}
