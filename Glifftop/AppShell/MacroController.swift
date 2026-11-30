import Foundation
import GliffMachines
import GliffMacros
import GliffProtocol
import GliffSession
import GliffTransport
import Observation

/// One run in this connection, as Connection Info lists it: waiting for its turn, running from
/// `started`, then ended with its result after its time.
struct MacroRunRow: Identifiable {
    let id: UUID
    let macroID: UUID
    let name: String
    let moment: MacroMoment
    var started: Date?
    var ended: (result: MacroResult, time: String)?
}

/// One window's macros (spec 3): a thin shell over `MacroSession`, which holds every rule. It
/// feeds it the window's events, shows its questions, starts and cancels its runs, settles the
/// session's `before` gate, and keeps a departing session until its `disconnect` macros end.
@Observable final class MacroController {
    /// The macros asked about, one sheet each, before the host is reached or at Run Macro.
    private(set) var pendingApprovals: [Macro] = []
    /// This connection's runs, oldest first.
    private(set) var runs: [MacroRunRow] = []
    /// A `ready` or `manual` run of this connection failed since Connection Info last showed it.
    private(set) var hasUnseenFailure = false
    /// The `before` macro whose failure stopped the session, for the ended screen.
    private(set) var stoppingFailure: MacroFailure?
    /// The questions are Run Macro's, not a connect's.
    var asksAtRunMacro: Bool { rules?.session.asksAtRunMacro ?? false }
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
    /// saved machine. A saved machine has rules even with no macros, so Run Macro runs one added
    /// during the connection.
    func connecting(
        _ kind: MacroConnectKind, machine: Machine?, destination: SSHTarget, screen: ScreenChoice,
        access: MacroAccess
    ) -> BeforeGate? {
        gate?.settle(.failure(.cancelled))
        (gate, stoppingFailure) = (nil, nil)
        guard let machine else {
            replaceRules(with: nil)
            return nil
        }
        if rules?.session.continues(kind, machineID: machine.id, destination: destination.value) != true {
            replaceRules(with: MacroRules(machineID: machine.id, destination: destination))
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

    /// Run Macro's list: the enabled macros of the connection's machine, as stored now.
    var menuMacros: [Macro] { rules?.list.filter(\.isEnabled) ?? [] }

    /// Whether Run Macro can run `macro` now (`MacroSession.canRun`).
    func canRun(_ macro: Macro) -> Bool { rules?.session.canRun(macro) ?? false }

    /// Connection Info showed this connection's runs; written only when it changes, as every
    /// write redraws the toolbar.
    func sawFailures() {
        if hasUnseenFailure { hasUnseenFailure = false }
    }

    /// Connection Info's Stop.
    func stop(runID: UUID) { rules?.sequence.stop(runID: runID) }

    /// The `before` macro running now, for the connecting view.
    var runningBefore: String? {
        runs.first { $0.moment == .before && $0.started != nil && $0.ended == nil }?.name
    }

    /// Each macro's latest run this connection, for Connection Info.
    var latestRuns: [MacroRunRow] {
        var seen = Set<UUID>()
        return runs.reversed().filter { seen.insert($0.macroID).inserted }.reversed()
    }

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
        (rules, pendingApprovals, runs, hasUnseenFailure, stoppingFailure) = (new, [], [], false, nil)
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
                guard current else { break }
                if case .stopSession(let failure) = action { stoppingFailure = failure }
                if let result = action.startResult { gate?.settle(result) }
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
                MacroRunRow(id: $0.runID, macroID: $0.macro.id, name: $0.macro.name, moment: $0.macro.moment)
            }
        }
        batches[batch.id] = Task { [weak self] in
            await rules.sequence.run(batch) { runID in
                guard let index = self?.runs.firstIndex(where: { $0.id == runID }) else { return }
                self?.runs[index].started = .now
            } report: { runID, run in
                guard let self else { return }
                if let index = self.runs.firstIndex(where: { $0.id == runID }) {
                    self.runs[index].ended = (run.result, run.time)
                    if self.runs[index].moment.badgesFailure, run.result.countsAsFailure {
                        self.hasUnseenFailure = true
                    }
                }
                self.perform(rules.handle(.finished(runID: runID, run)), rules)
            }
            self?.batches[batch.id] = nil
        }
    }
}

/// One machine's `MacroSession`, with what its runs need: kept by its batches, so a departing
/// session's results reach the rules they were started under. Observed, so Run Macro follows
/// `session.canRun`.
@Observable final class MacroRules {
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
