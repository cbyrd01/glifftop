import Foundation
import GliffTransport

@testable import GliffMacros

/// A window's `MacroSession` for one machine, with helpers to read what it returns.
struct MacroSessionFixture: Sendable {
    let machineID = UUID()
    let destination = "person@omarchy"
    let sealer = MacroApprovalTests.TestSealer(key: Array("this Mac".utf8))
    let start = ContinuousClock.now
    var session: MacroSession

    init() {
        session = MacroSession(machineID: machineID, destination: destination, sealer: sealer)
    }

    func approved(_ macro: Macro) -> Macro {
        var macro = macro
        macro.approval = MacroApproval.approval(
            for: macro, machineID: machineID, destination: destination, sealer: sealer)
        return macro
    }

    func macro(
        _ name: String, _ moment: MacroMoment, runs: MacroRuns = .everyConnect, approved: Bool = true,
        stops: Bool = false
    ) -> Macro {
        let macro = Macro(
            name: name, moment: moment, runs: runs, script: "echo \(name)\n", stopsSessionOnFailure: stops)
        return approved ? self.approved(macro) : macro
    }

    mutating func handle(_ event: MacroEvent, after seconds: Double = 0) -> [MacroAction] {
        session.handle(event, now: start.advanced(by: .seconds(seconds)))
    }

    mutating func connect(
        _ kind: MacroConnectKind = .person, _ list: [Macro], access: MacroAccess = MacroAccess(fresh: true)
    ) -> [MacroAction] {
        handle(.connect(kind, list: list, screen: .virtual, access: access))
    }

    mutating func reach(_ list: [Macro]) -> [MacroAction] {
        handle(.reachedHelloAck(list: list, output: "HEADLESS-2", headless: true))
    }

    /// Connects as a person, runs the `before` batch and reaches HelloAck, every run ending 0:
    /// what reaching it returned.
    mutating func live(_ list: [Macro]) -> [MacroAction] {
        _ = finish(connect(.person, list))
        return reach(list)
    }

    /// Finishes every run of `actions`' batches with `result`, returning what that gave.
    mutating func finish(
        _ actions: [MacroAction], with result: MacroResult = .exited(0), after seconds: Double = 0
    ) -> [MacroAction] {
        actions.batches.flatMap(\.requests).flatMap { request in
            handle(
                .finished(runID: request.runID, MacroRun(result: result, duration: .seconds(1))),
                after: seconds)
        }
    }
}

extension [MacroAction] {
    var asked: [String] {
        flatMap { action -> [String] in if case .ask(let macros) = action { macros.map(\.name) } else { [] } }
    }

    var batches: [MacroBatch] {
        compactMap { if case .run(let batch) = $0 { batch } else { nil } }
    }

    /// The names of the macros the batches run, in order.
    var ran: [String] { requests.map(\.macro.name) }

    var requests: [MacroRequest] { batches.flatMap(\.requests) }

    var logged: [String: MacroResult] {
        Dictionary(
            compactMap { if case .log(let entry) = $0 { (entry.name, entry.run.result) } else { nil } },
            uniquingKeysWith: { $1 })
    }

    var cancelled: [UUID] {
        flatMap { action -> [UUID] in if case .cancel(let ids) = action { ids } else { [] } }
    }

    var startsSession: Bool { contains { if case .startSession = $0 { true } else { false } } }
    var stopsSession: Bool { contains { if case .stopSession = $0 { true } else { false } } }
    var closesQuestions: Bool { contains { if case .closeQuestions = $0 { true } else { false } } }

    /// Each `endDepartingSession`'s batch (nil when none ran).
    var endsDeparting: [UUID?] {
        compactMap { if case .endDepartingSession(let id) = $0 { .some(id) } else { nil } }
    }

    var deadlines: [ContinuousClock.Instant] {
        compactMap { if case .deadline(let at) = $0 { at } else { nil } }
    }
}
