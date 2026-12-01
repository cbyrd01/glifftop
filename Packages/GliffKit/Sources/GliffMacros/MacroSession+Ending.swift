import Foundation
import GliffTransport

/// The runs: a moment's batch, its results, cancelling, and the end of a connection.
extension MacroSession {
    /// `moment`'s macros from `list` that are approved or answered Run in this connection, and a
    /// "Not run: not approved" entry for each of the others.
    func approved(_ moment: MacroMoment, in list: [Macro]) -> (macros: [Macro], logs: [MacroAction]) {
        var macros: [Macro] = []
        var logs: [MacroAction] = []
        for macro in planned(moment, in: list) {
            if answer(for: macro) == .run || isApproved(macro) {
                macros.append(macro)
            } else {
                logs.append(.notRun(macro, reconnecting: reconnecting(moment), .notApproved))
            }
        }
        return (macros, logs)
    }

    /// Starts a batch of `chosen.macros` at `moment`: their actions (`chosen.logs`, then the
    /// batch's run) and the batch, nil when nothing runs. A context that can't be made is logged
    /// for each macro instead, and stops the session when one of them would have.
    mutating func start(
        _ moment: MacroMoment, _ chosen: (macros: [Macro], logs: [MacroAction]), access: MacroAccess
    ) -> (batch: MacroBatch?, actions: [MacroAction]) {
        guard !chosen.macros.isEmpty else { return (nil, chosen.logs) }
        var output: String?
        var headless: Bool?
        if case .reached(let name, let virtual, _) = phase { (output, headless) = (name, virtual) }
        let reconnecting = reconnecting(moment)
        let stops = moment == .before && kind.startsConnection
        let context: MacroContext
        do {
            context = try MacroContext(
                moment: moment, reconnecting: reconnecting, screen: screen, output: output, headless: headless
            )
        } catch {
            let result: MacroResult = error == .badMonitorName ? .badMonitorName : .badOutputName
            let logs = chosen.logs + chosen.macros.map { .notRun($0, reconnecting: reconnecting, result) }
            guard stops, let stopping = chosen.macros.first(where: \.stopsSessionOnFailure) else {
                return (nil, logs)
            }
            return (nil, logs + [.stopSession(MacroFailure(name: stopping.name, result: result))])
        }
        for macro in chosen.macros where MacroPlan.runsOnce(macro) { ranOnce.insert(macro.id) }
        let requests = chosen.macros.map {
            MacroRequest(runID: UUID(), macro: $0, context: context, access: access)
        }
        let batch = MacroBatch(id: UUID(), requests: requests)
        running[batch.id] = Running(
            moment: moment, stops: stops,
            pending: Dictionary(uniqueKeysWithValues: requests.map { ($0.runID, $0) }))
        return (batch, chosen.logs + [.run(batch)])
    }

    /// `GLIFF_RECONNECT`: a reconnect's try's own `before` and `ready` runs.
    private func reconnecting(_ moment: MacroMoment) -> Bool {
        kind == .reconnectTry && (moment == .before || moment == .ready)
    }

    /// Cancels the batches running that `matching` picks; their runs still report.
    mutating func cancel(where matching: (Running) -> Bool) -> [MacroAction] {
        let ids = running.filter { !$0.value.cancelled && matching($0.value) }.keys
        for id in ids { running[id]?.cancelled = true }
        return ids.isEmpty ? [] : [.cancel(ids.sorted { $0.uuidString < $1.uuidString })]
    }

    /// A run's result: logged, and once its batch is done, the session started or the departing
    /// one ended. A `before` run that couldn't sign in ends the start with that failure (a shared
    /// connection lost as its channel opened, or a full one, doesn't: the session opens its own);
    /// a failed "Stop the session if this fails" macro at a person's connect stops the session,
    /// but one the connection kept from starting ends the start with the channel's failure, which
    /// offers Try Again. Either cancels the rest of its batch. A "first connect only" macro that
    /// never started may run again in the connection; one that started, even if stopped, doesn't.
    mutating func finished(runID: UUID, _ run: MacroRun) -> [MacroAction] {
        guard let entry = running.first(where: { $0.value.pending[runID] != nil }) else { return [] }
        let id = entry.key
        var batch = entry.value
        guard let request = batch.pending.removeValue(forKey: runID) else { return [] }
        running[id] = batch.pending.isEmpty ? nil : batch
        if case .notStarted = run.result { ranOnce.remove(request.macro.id) }
        if !run.mayHaveRun { ranOnce.remove(request.macro.id) }
        let log = MacroAction.log(MacroLogEntry(request.macro, context: request.context, run: run))
        guard !batch.cancelled else { return [log] }
        let gates = batch.stops && request.macro.stopsSessionOnFailure
        let ending: MacroAction? =
            if batch.moment == .before, let error = run.channelError,
                Self.endsStart(run.result, error, gates: gates)
            {
                .failStart(error)
            } else if gates, run.result.countsAsFailure {
                .stopSession(MacroFailure(name: request.macro.name, result: run.result))
            } else {
                nil
            }
        if let ending {
            if batch.pending.isEmpty { return [log, ending] }
            running[id]?.cancelled = true
            return [log, .cancel([id]), ending]
        }
        guard batch.pending.isEmpty else { return [log] }
        switch batch.moment {
        case .before: return [log, .startSession]
        case .disconnect: return [log, .endDepartingSession(id)]
        case .ready, .manual: return [log]
        }
    }

    /// Whether a `before` run's channel failure ends the start: a sign-in's always; another
    /// window's master lost, a full connection or a refused channel, only for a macro that
    /// `gates` the session.
    private static func endsStart(_ result: MacroResult, _ error: TransportError, gates: Bool) -> Bool {
        switch result {
        case .notStarted(.noConnection): gates || !lostShared(error)
        case .notStarted(.connectionFull), .notStarted(.refused): gates
        default: false
        }
    }

    /// Another window's master lost as this channel opened, whatever ssh's status.
    private static func lostShared(_ error: TransportError) -> Bool {
        if case .exited(_, .sharedConnectionLost) = error { true } else { false }
    }

    /// Disconnect, closing or quitting: the questions close, the window's other runs stop, and
    /// the `disconnect` macros run when the session is live, within the disconnect budget. A
    /// window already ended has no session to end, so an earlier end's batch keeps its time.
    mutating func end(list: [Macro], now: ContinuousClock.Instant) -> [MacroAction] {
        let actions = closeQuestions() + cancel { $0.moment != .disconnect }
        if case .idle = phase { return actions }
        let chosen = isLive ? approved(.disconnect, in: list) : ([], [])
        let (batch, started) = start(.disconnect, chosen, access: MacroAccess(opening: false))
        phase = .idle
        guard let batch else { return actions + started + [.endDepartingSession(nil)] }
        let deadline = now.advanced(by: MacroLimits.disconnectBudget)
        running[batch.id]?.deadline = deadline
        return actions + started + [.deadline(deadline)]
    }

    /// At its deadline a departing batch is cancelled and its session ended at once.
    mutating func tick(now: ContinuousClock.Instant) -> [MacroAction] {
        let due = running.filter { batch in
            guard let deadline = batch.value.deadline else { return false }
            return !batch.value.cancelled && deadline <= now
        }
        return due.keys.sorted { $0.uuidString < $1.uuidString }.flatMap { id -> [MacroAction] in
            running[id]?.cancelled = true
            return [.cancel([id]), .endDepartingSession(id)]
        }
    }
}

extension MacroAction {
    /// A log entry for `macro`'s run that never started.
    fileprivate static func notRun(_ macro: Macro, reconnecting: Bool, _ result: MacroResult) -> MacroAction {
        .log(
            MacroLogEntry(
                moment: macro.moment, name: macro.name, reconnecting: reconnecting,
                run: MacroRun(result: result, duration: .zero)))
    }
}
