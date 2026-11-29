import Foundation
import GliffTransport
import Synchronization
import Testing

@testable import GliffMacros

/// A batch's runs, one at a time.
@Suite struct MacroSequenceTests {
    private let fixture = MacroSessionFixture()

    private func batch(_ names: [String]) throws -> MacroBatch {
        let context = MacroContext.preview(for: .ready, screen: .virtual)
        let requests = names.map {
            MacroRequest(
                runID: UUID(), macro: fixture.macro($0, .ready), context: context,
                access: MacroAccess(opening: false))
        }
        return MacroBatch(id: UUID(), requests: requests)
    }

    @Test func runsInListOrder() async throws {
        let started = Mutex<[String]>([])
        let sequence = MacroSequence { macro, _, _ in
            started.withLock { $0.append(macro.name) }
            return MacroRun(result: .exited(0), duration: .zero)
        }
        let batch = try batch(["A", "B", "C"])
        var reported: [UUID] = []
        await sequence.run(batch) { id, _ in reported.append(id) }
        #expect(started.withLock { $0 } == ["A", "B", "C"])
        #expect(reported == batch.requests.map(\.runID))
    }

    @Test func aFailureDoesntStopTheNext() async throws {
        let sequence = MacroSequence { macro, _, _ in
            MacroRun(result: macro.name == "A" ? .exited(1) : .exited(0), duration: .zero)
        }
        var results: [MacroResult] = []
        await sequence.run(try batch(["A", "B"])) { _, run in results.append(run.result) }
        #expect(results == [.exited(1), .exited(0)])
    }

    @Test func cancelStopsTheCurrentAndRunsNoMore() async throws {
        let started = Mutex<[String]>([])
        let sequence = MacroSequence { macro, _, _ in
            started.withLock { $0.append(macro.name) }
            while !Task.isCancelled { await Task.yield() }
            return MacroRun(result: .stopped, duration: .zero)
        }
        let batch = try batch(["A", "B", "C"])
        let results = Mutex<[MacroResult]>([])
        let task = Task {
            await sequence.run(batch) { _, run in results.withLock { $0.append(run.result) } }
        }
        while started.withLock({ $0.isEmpty }) { await Task.yield() }
        task.cancel()
        await task.value
        #expect(started.withLock { $0 } == ["A"])
        #expect(results.withLock { $0 } == [.stopped, .stopped, .stopped])
    }
}
