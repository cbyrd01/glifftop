import Foundation
import GliffMachines
import GliffMacros
import GliffProtocol
import GliffSession
import GliffTransport
import Observation

/// One run in this connection, as Connection Info lists it: running until its result comes.
struct MacroRunRow: Identifiable {
    let id: UUID
    let name: String
    let moment: MacroMoment
    var result: MacroResult?
}

/// One window's macros (spec 3): a thin shell over `MacroSession`, which holds every rule. It
/// feeds it the window's events, shows its questions, starts and cancels its runs, settles the
/// session's `before` gate, and keeps a departing session until its `disconnect` macros end.
@Observable final class MacroController {
    /// The macros asked about, one sheet each, before the host is reached or at Run Macro.
    private(set) var pendingApprovals: [Macro] = []
    /// This connection's runs, oldest first.
    private(set) var runs: [MacroRunRow] = []
    /// A run of this connection failed since Connection Info last showed it.
    var hasUnseenFailure = false
    /// The host as typed, for the approval sheet: the connection's destination.
    var host: String { rules?.session.destination ?? "" }

    /// The connection's rules, for its machine; nil without a saved machine.
    private var rules: MacroRules?
    @ObservationIgnored private var gate: BeforeGate?
    /// The batches running, by id: each reports to the rules it was started under.
    @ObservationIgnored private var batches: [UUID: Task<Void, Never>] = [:]
    /// The sessions waiting for their `disconnect` batch, by that batch's id.
    @ObservationIgnored private var departures: [UUID: Session] = [:]

    /// A connect: its machine's macros, as stored now, see it (`MacroSession`). Returns the
    /// gate its transport waits at (`BeforeSessionTransport`), nil for a destination with no
    /// saved machine, or a new connection to a machine with no macros. A try or a switch of a
    /// connection with rules goes through them, macros or none, so the last try's runs end.
    func connecting(
        _ kind: MacroConnectKind, machine: Machine?, destination: SSHTarget, screen: ScreenChoice,
        access: MacroAccess
    ) -> BeforeGate? {
        gate?.settle(.failure(.cancelled))
        gate = nil
        guard let machine else {
            replaceRules(with: nil)
            return nil
        }
        if rules?.session.continues(kind, machineID: machine.id, destination: destination.value) != true {
            replaceRules(
                with: machine.macros.isEmpty
                    ? nil : MacroRules(machineID: machine.id, destination: destination))
        }
        guard let rules else { return nil }
        let gate = BeforeGate()
        self.gate = gate
        perform(rules.handle(.automaticRuns(AppSettings.runsMacrosAutomatically)), rules)
        perform(rules.handle(.connect(kind, list: machine.macros, screen: screen, access: access)), rules)
        return gate
    }

    /// The session reached HelloAck: the `ready` macros run, told its output.
    func reached(_ info: SessionInfo) {
        send { .reachedHelloAck(list: $0.list, output: info.output, headless: info.headless) }
    }

    func interrupted(_ interrupted: Bool) { send { _ in .interrupted(interrupted) } }

    /// The session ended, or a reconnect began.
    func linkLost() { send { _ in .linkLost } }

    /// Disconnect, closing the tab or window, or quitting, with `session` the window's. When
    /// `disconnect` macros run, the controller keeps the session (`isDeparting`) and says its Bye
    /// once they end or run out of time; the window mustn't.
    func ending(_ session: Session?) {
        guard let rules else { return }
        let actions = rules.handle(.end(list: rules.list))
        for case .run(let batch) in actions { departures[batch.id] = session }
        perform(actions, rules)
    }

    /// Connection ▸ Run Macro.
    func run(id: UUID) { send { .runMacro(id: id, list: $0.list) } }

    /// The approval sheet's answer for `macro`; Always Run also stores the approval.
    func answer(_ macro: Macro, _ answer: MacroAnswer, always: Bool = false) {
        guard let rules else { return }
        pendingApprovals.removeAll { $0.id == macro.id }
        if always, answer == .run {
            MachineStore.shared.approve(
                macro, destination: rules.session.destination, machineID: rules.session.machineID)
        }
        perform(rules.handle(.answered(id: macro.id, answer)), rules)
    }

    /// `event`, made from the current rules, handled by them; nothing without rules.
    private func send(_ event: (MacroRules) -> MacroEvent) {
        guard let rules else { return }
        perform(rules.handle(event(rules)), rules)
    }

    /// Whether `session` is waiting for its `disconnect` macros.
    func isDeparting(_ session: Session) -> Bool { departures.values.contains { $0 === session } }

    /// Starts afresh for another machine, or none: the old rules' runs, but a departing
    /// session's, end now.
    private func replaceRules(with new: MacroRules?) {
        for (id, task) in batches where departures[id] == nil { task.cancel() }
        (rules, pendingApprovals, runs, hasUnseenFailure) = (new, [], [], false)
    }

    private func perform(_ actions: [MacroAction], _ rules: MacroRules) {
        let current = rules === self.rules
        for action in actions {
            switch action {
            case .ask(let macros): if current { pendingApprovals = macros }
            case .closeQuestions: if current { pendingApprovals = [] }
            case .run(let batch): start(batch, rules, shown: current)
            case .cancel(let ids): for id in ids { batches[id]?.cancel() }
            case .startSession, .stopSession, .failStart:
                if current, let result = action.startResult { gate?.settle(result) }
            case .log(let entry):
                // A removed machine's log is gone, and stays gone.
                guard MachineStore.shared.machine(id: rules.session.machineID) != nil else { break }
                MacroEnvironment.logs.append(entry, machineID: rules.session.machineID)
            case .endDepartingSession(let id):
                guard let id, let session = departures.removeValue(forKey: id) else { break }
                Task { await session.disconnect() }
            case .deadline(let at):
                Task { [weak self] in
                    try? await Task.sleep(until: at)
                    self?.perform(rules.handle(.tick), rules)
                }
            }
        }
    }

    /// Runs `batch` one macro at a time, each result reported to `rules`; `shown`: its runs
    /// are this connection's rows.
    private func start(_ batch: MacroBatch, _ rules: MacroRules, shown: Bool) {
        if shown {
            runs += batch.requests.map {
                MacroRunRow(id: $0.runID, name: $0.macro.name, moment: $0.macro.moment)
            }
        }
        batches[batch.id] = Task { [weak self] in
            await rules.sequence.run(batch) { runID, run in
                guard let self else { return }
                if let index = self.runs.firstIndex(where: { $0.id == runID }) {
                    self.runs[index].result = run.result
                    if run.result.countsAsFailure { self.hasUnseenFailure = true }
                }
                self.perform(rules.handle(.finished(runID: runID, run)), rules)
            }
            self?.batches[batch.id] = nil
        }
    }
}

/// One machine's `MacroSession`, with what its runs need: kept by its batches, so a departing
/// session's results reach the rules they were started under.
final class MacroRules {
    var session: MacroSession
    let sequence: MacroSequence

    init(machineID: UUID, destination: SSHTarget) {
        session = MacroSession(
            machineID: machineID, destination: destination.value, sealer: MacroEnvironment.sealer)
        sequence = MacroSequence(runner: AppConnections.macroRunner(on: destination))
    }

    /// The machine's macros as stored now; none once it is removed.
    var list: [Macro] { MachineStore.shared.machine(id: session.machineID)?.macros ?? [] }

    func handle(_ event: MacroEvent) -> [MacroAction] { session.handle(event, now: .now) }
}
