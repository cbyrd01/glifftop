public import Foundation
public import GliffTransport

/// One window's macro rules (spec 3.1 to 3.4), as a value: the app feeds it events and carries
/// out the actions it returns. It holds the connection's answers, the "first connect only"
/// macros already run, the batches running and the disconnect budget's deadline.
public struct MacroSession: Sendable {
    /// Where the window's session is.
    enum Phase: Sendable {
        case idle
        /// Connecting, before HelloAck.
        case connecting
        /// Past HelloAck, with the server's output and whether it is a virtual screen.
        case reached(output: String, headless: Bool, interrupted: Bool)
        /// The session ended, or a reconnect began.
        case lost
    }

    /// An answer, for the text and moment it was given for.
    struct Answered: Sendable {
        let answer: MacroAnswer
        let script: String
        let moment: MacroMoment
    }

    /// The questions open, and what waits for their answers.
    struct Questions: Sendable {
        enum Then: Sendable {
            case before(list: [Macro], access: MacroAccess)
            case manual(Macro)
        }

        var open: [UUID: Macro]
        let then: Then
    }

    /// A batch sent to run: its runs not yet finished, and whether it was cancelled.
    struct Running: Sendable {
        /// The moment its macros are of.
        let moment: MacroMoment
        /// Whether a failed "Stop the session if this fails" macro in it stops the session.
        let stops: Bool
        var pending: [UUID: MacroRequest]
        var cancelled = false
        var deadline: ContinuousClock.Instant?
    }

    public let machineID: UUID
    public let destination: String
    let sealer: any MacroSealer

    var automatic = true
    var phase = Phase.idle
    var kind = MacroConnectKind.person
    var screen = ScreenChoice.focused
    /// The window's sign-in asker, from its connect, for Run Macro's runs.
    var asker: (any SignInAsker)?
    var answers: [UUID: Answered] = [:]
    var ranOnce: Set<UUID> = []
    var questions: Questions?
    var running: [UUID: Running] = [:]

    /// The window's machine, as stored, with its destination: approvals are checked for it.
    public init(machineID: UUID, destination: String, sealer: any MacroSealer) {
        (self.machineID, self.destination, self.sealer) = (machineID, destination, sealer)
    }

    /// Whether a connect of `kind` to machine `machineID` at `destination` goes on with these
    /// rules: a reconnect's try or a switch of the same machine and destination. Any other
    /// connect starts new rules, and the window ends these ones' runs.
    public func continues(_ kind: MacroConnectKind, machineID: UUID, destination: String) -> Bool {
        !kind.startsConnection && machineID == self.machineID && destination == self.destination
    }

    public mutating func handle(_ event: MacroEvent, now: ContinuousClock.Instant) -> [MacroAction] {
        switch event {
        case .connect(let kind, let list, let screen, let access):
            return connect(kind, list: list, screen: screen, access: access)
        case .reachedHelloAck(let list, let output, let headless):
            guard case .connecting = phase else { return [] }
            phase = .reached(output: output, headless: headless, interrupted: false)
            return start(.ready, approved(.ready, in: list), access: MacroAccess(opening: false)).actions
        case .interrupted(let interrupted):
            if case .reached(let output, let headless, _) = phase {
                phase = .reached(output: output, headless: headless, interrupted: interrupted)
            }
            return []
        case .linkLost:
            phase = .lost
            return []
        case .end(let list): return end(list: list, now: now)
        case .runMacro(let id, let list): return runMacro(id: id, list: list)
        case .answered(let id, let answer): return answered(id: id, answer)
        case .finished(let runID, let run): return finished(runID: runID, run)
        case .tick: return tick(now: now)
        case .automaticRuns(let on):
            automatic = on
            return []
        }
    }

    /// A connect: a new connection forgets the old one's answers and cancels its runs but a
    /// departing one's; a try or a switch cancels the old session's `before` and `ready` runs.
    /// A switch before the session reached HelloAck is that connect again, on the new screen.
    private mutating func connect(
        _ kind: MacroConnectKind, list: [Macro], screen: ScreenChoice, access: MacroAccess
    ) -> [MacroAction] {
        if kind == .restart {
            (self.screen, phase) = (screen, .connecting)
            return cancel { $0.moment == .before || $0.moment == .ready } + [.startSession]
        }
        let kind = if kind == .screenSwitch, case .connecting = phase { self.kind } else { kind }
        var actions = closeQuestions()
        if kind.startsConnection {
            (answers, ranOnce) = ([:], [])
            actions += cancel { $0.moment != .disconnect }
        } else {
            actions += cancel { $0.moment == .before || $0.moment == .ready }
        }
        (self.kind, self.screen, phase) = (kind, screen, .connecting)
        asker = access.asker
        if kind.startsConnection {
            let unasked = [MacroMoment.before, .ready, .disconnect]
                .flatMap { planned($0, in: list) }
                .filter { !isApproved($0) }
            if !unasked.isEmpty {
                let open = Dictionary(unasked.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                questions = Questions(open: open, then: .before(list: list, access: access))
                return actions + [.ask(unasked)]
            }
        }
        return actions + runBefore(list: list, access: access)
    }

    private mutating func runBefore(list: [Macro], access: MacroAccess) -> [MacroAction] {
        let (batch, actions) = start(.before, approved(.before, in: list), access: access)
        if batch != nil { return actions }
        if case .stopSession? = actions.last { return actions }
        return actions + [.startSession]
    }

    /// Run Macro (spec 7.5), of any moment's enabled macro, while the session is live, nothing
    /// is being asked and that macro isn't running. A macro neither approved nor answered Run in
    /// this connection (at its own moment or at Run Macro) is asked about, Don't Run included.
    private mutating func runMacro(id: UUID, list: [Macro]) -> [MacroAction] {
        guard let macro = list.first(where: { $0.id == id }), canRun(macro) else { return [] }
        guard answer(for: macro) == .run || answer(for: macro, at: .manual) == .run || isApproved(macro)
        else {
            questions = Questions(open: [macro.id: macro], then: .manual(macro))
            return [.ask([macro])]
        }
        return runManual(macro)
    }

    /// `macro` run as `manual`, with its own limit; a `disconnect` macro's is a `manual` one's.
    /// The person asked, so it asks again and may open a connection, with the window's asker.
    private mutating func runManual(_ macro: Macro) -> [MacroAction] {
        var run = macro
        run.moment = .manual
        if macro.moment == .disconnect { run.timeLimit = MacroMoment.manual.defaultLimit }
        return start(.manual, ([run], []), access: MacroAccess(fresh: true, asker: asker)).actions
    }

    /// Whether a run of macro `id` hasn't reported yet, a cancelled one included: it goes on
    /// until its channel closes.
    private func isRunning(_ id: UUID) -> Bool {
        running.values.contains { $0.pending.values.contains { $0.macro.id == id } }
    }

    /// An answer, kept for the moment asked about: Run Macro's as `manual`, so it never runs the
    /// macro at its own moment.
    private mutating func answered(id: UUID, _ answer: MacroAnswer) -> [MacroAction] {
        guard let then = questions?.then, let macro = questions?.open.removeValue(forKey: id) else {
            return []
        }
        let moment = if case .manual = then { MacroMoment.manual } else { macro.moment }
        answers[id] = Answered(answer: answer, script: macro.script, moment: moment)
        guard let questions, questions.open.isEmpty else { return [] }
        self.questions = nil
        switch questions.then {
        case .before(let list, let access): return runBefore(list: list, access: access)
        case .manual(let macro):
            guard answer == .run, isLive else { return [] }
            return runManual(macro)
        }
    }

    /// Whether Run Macro would run `macro` (or ask about it) now.
    public func canRun(_ macro: Macro) -> Bool {
        isLive && questions == nil && !isRunning(macro.id) && macro.isEnabled && macro.canRun
    }

    /// Whether the open questions are Run Macro's, which runs the macro now as `manual`.
    public var asksAtRunMacro: Bool {
        if case .manual? = questions?.then { true } else { false }
    }

    /// Whether the session reached HelloAck and its link isn't known lost.
    var isLive: Bool {
        if case .reached(_, _, interrupted: false) = phase { true } else { false }
    }

    /// `moment`'s macros from `list`, as `MacroPlan` picks them for this connection.
    func planned(_ moment: MacroMoment, in list: [Macro]) -> [Macro] {
        MacroPlan.macros(for: moment, in: list, ranOnce: ranOnce, automatic: automatic)
    }

    /// Whether `macro` carries this Mac's approval for the window's machine.
    func isApproved(_ macro: Macro) -> Bool {
        MacroApproval.isApproved(macro, machineID: machineID, destination: destination, sealer: sealer)
    }

    /// The connection's answer for `macro`, if it was asked about with this text at `moment`
    /// (its own by default).
    func answer(for macro: Macro, at moment: MacroMoment? = nil) -> MacroAnswer? {
        guard let answered = answers[macro.id], answered.moment == moment ?? macro.moment,
            macro.hasScript(answered.script)
        else { return nil }
        return answered.answer
    }

    /// Closes the open questions.
    mutating func closeQuestions() -> [MacroAction] {
        guard questions != nil else { return [] }
        questions = nil
        return [.closeQuestions]
    }
}
