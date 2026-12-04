import Darwin
import GliffAskpass
import Testing

/// The tests' own listener: its descriptor stays its own while it exists, so an accept never
/// takes a connection meant for another test's listener.
@Suite struct TestListenerTests {
    /// Stopped, as when the helper never connects, it keeps its descriptor: a listener made next
    /// gets another number, so a late accept can't reach it.
    @Test func aStoppedListenerKeepsItsDescriptor() throws {
        let first = try TestListener()
        first.stop()
        let second = try TestListener()
        #expect(fcntl(first.descriptor, F_GETFD) != -1)
        #expect(second.descriptor != first.descriptor)
    }

    /// An accept after `stop` takes nothing, even with a connection waiting.
    @Test func anAcceptAfterStopTakesNothing() throws {
        let listener = try TestListener()
        let client = try #require(AskpassSocket.connect(to: listener.path))
        defer { Darwin.close(client) }
        listener.stop()
        let taken = listener.accept()
        if let taken { Darwin.close(taken) }
        #expect(taken == nil)
    }
}
