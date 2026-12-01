import GliffTransport
import Synchronization
import Testing

/// A forward or cancel a connection was asked for, in order; `close`, only to block one.
enum PortsCall: Hashable, Sendable {
    case forward(Int, Loopback)
    case cancel(Int, Loopback)
    case close
}

/// A connection for HostPorts' tests: it records forwards and cancels by local port, answers
/// as scripted, holds a blocked call until released, and ends when told. It mirrors GliffTransportTests' `FakeHostConnection`,
/// which this target can't see.
final class PortsFakeConnection: HostConnection {
    private struct State {
        var calls: [PortsCall] = []
        var answers: [PortsCall: [ForwardError]] = [:]
        var configured = ConfiguredForwards.none
        var end: ConnectFailure??
        var waiters: [CheckedContinuation<ConnectFailure?, Never>] = []
        var blocked: Set<PortsCall?> = []
        var parked: [PortsCall?: CheckedContinuation<Void, Never>] = [:]
        var channels: [PortsChannel] = []
        var refusals = 0
        var closed = false
        /// Under `bindExclusively()`: the forwards made and not cancelled.
        var bound: Set<PortsCall>?
    }

    private let state: Mutex<State>

    init(configured: ConfiguredForwards = .none) {
        state = Mutex(State(configured: configured))
    }

    var calls: [PortsCall] { state.withLock { $0.calls } }

    /// From now, a forward on a Mac port and loopback this connection already forwards fails as
    /// in use, as ssh's bind does.
    func bindExclusively() { state.withLock { $0.bound = [] } }

    /// The next `call` fails with `error`.
    func answer(_ call: PortsCall, with error: ForwardError) {
        state.withLock { $0.answers[call, default: []].append(error) }
    }

    /// The next `call` (nil: the next read of the configured forwards) is answered as it
    /// comes, then waits for `release`, and is recorded once it returns.
    func block(_ call: PortsCall?) { _ = state.withLock { $0.blocked.insert(call) } }

    /// Whether a blocked `call` is waiting.
    func isParked(_ call: PortsCall?) -> Bool { state.withLock { $0.parked[call] != nil } }

    func release(_ call: PortsCall?) {
        state.withLock { $0.parked.removeValue(forKey: call) }?.resume()
    }

    private func gate(_ call: PortsCall?) async {
        await withCheckedContinuation { continuation in
            let wait = state.withLock { state in
                guard state.blocked.remove(call) != nil else { return false }
                state.parked[call] = continuation
                return true
            }
            if !wait { continuation.resume() }
        }
    }

    /// The watcher channels opened, in order.
    var channels: [PortsChannel] { state.withLock { $0.channels } }

    /// The next `count` channels are refused, as sshd past `MaxSessions` refuses them.
    func refuseChannels(_ count: Int) { state.withLock { $0.refusals += count } }

    func channel(command: String, logsStderr: Bool) async throws(TransportError) -> any ByteConnection {
        let channel = state.withLock { state -> PortsChannel? in
            guard state.end == nil else { return nil }
            if state.refusals > 0 {
                state.refusals -= 1
                return nil
            }
            let channel = PortsChannel(command: command)
            state.channels.append(channel)
            return channel
        }
        guard let channel else { throw .exited(status: 255, failure: .channelRefused) }
        return channel
    }

    /// GliffPorts never asks for a subsystem: one is an issue, and fails as cancelled, which
    /// moves no lease.
    func channel(subsystem name: String) async throws(TransportError) -> any ByteConnection {
        Issue.record("GliffPorts asked for a subsystem")
        throw .cancelled
    }

    func forward(_ forward: PortForward, on loopback: Loopback) async throws(ForwardError) {
        try await take(.forward(forward.localPort, loopback))
    }

    func cancel(_ forward: PortForward, on loopback: Loopback) async throws(ForwardError) {
        try await take(.cancel(forward.localPort, loopback))
    }

    private func take(_ call: PortsCall) async throws(ForwardError) {
        let error = state.withLock { state -> ForwardError? in
            if state.end != nil { return .connectionLost }
            if state.bound?.contains(call) == true { return .localPortInUse }
            guard var answers = state.answers[call], !answers.isEmpty else { return nil }
            let first = answers.removeFirst()
            state.answers[call] = answers
            return first
        }
        await gate(call)
        state.withLock { state in
            state.calls.append(call)
            guard error == nil else { return }
            if case .cancel(let port, let loopback) = call {
                state.bound?.remove(.forward(port, loopback))
            } else if case .forward = call {
                state.bound?.insert(call)
            }
        }
        if let error { throw error }
    }

    var configuredForwards: ConfiguredForwards {
        get async {
            let configured = state.withLock { $0.configured }
            await gate(nil)
            return configured
        }
    }

    func ended() async -> ConnectFailure? {
        await withCheckedContinuation { continuation in
            let done: ConnectFailure?? = state.withLock { state in
                if let end = state.end { return end }
                state.waiters.append(continuation)
                return nil
            }
            if let done { continuation.resume(returning: done) }
        }
    }

    func invalidate() async { finish(.unreachable) }

    /// Marked closed at once; a blocked `.close` ends the connection only once released.
    func close() async {
        state.withLock { $0.closed = true }
        await gate(.close)
        finish(nil)
    }

    /// Whether something closed it (a lost connection isn't closed).
    var isClosed: Bool { state.withLock { $0.closed } }

    /// The link is gone, as if the master exited.
    func lose() { finish(.unreachable) }

    private func finish(_ failure: ConnectFailure?) {
        let waiters = state.withLock { state -> [CheckedContinuation<ConnectFailure?, Never>] in
            guard state.end == nil else { return [] }
            state.end = .some(failure)
            defer { state.waiters = [] }
            return state.waiters
        }
        for waiter in waiters { waiter.resume(returning: failure) }
    }
}

/// Opens `PortsFakeConnection`s in order, each with the configured forwards set at the time;
/// it can hold opens until released, and fail the next ones.
final class PortsOpener: Sendable {
    private struct State {
        var made: [PortsFakeConnection] = []
        var configured = ConfiguredForwards.none
        var opens = 0
        var failures: [TransportError] = []
        var answers: [(PortsCall, ForwardError)] = []
        var held = false
        var waiting: [CheckedContinuation<Void, Never>] = []
        var exclusive = false
    }

    private let state = Mutex(State())

    var made: [PortsFakeConnection] { state.withLock { $0.made } }
    /// How many opens were asked for, failed ones included.
    var opens: Int { state.withLock { $0.opens } }
    /// How many opens wait for `release()`.
    var waitingCount: Int { state.withLock { $0.waiting.count } }

    func configure(_ configured: ConfiguredForwards) { state.withLock { $0.configured = configured } }

    /// The next open fails with `error`.
    func failNext(_ error: TransportError) { state.withLock { $0.failures.append(error) } }

    /// Each connection opened from now on answers its first `call` with `error`.
    func answerEach(_ call: PortsCall, with error: ForwardError) {
        state.withLock { $0.answers.append((call, error)) }
    }

    /// Each connection opened from now on binds exclusively (`bindExclusively()`).
    func bindEachExclusively() { state.withLock { $0.exclusive = true } }

    /// Opens from now on wait until `release()`.
    func hold() { state.withLock { $0.held = true } }

    func release() {
        let waiting = state.withLock { state in
            state.held = false
            defer { state.waiting = [] }
            return state.waiting
        }
        for continuation in waiting { continuation.resume() }
    }

    var open: HostConnections.Open {
        { [self] _, _ throws(TransportError) in try await self.open() }
    }

    private func open() async throws(TransportError) -> any HostConnection {
        state.withLock { $0.opens += 1 }
        await withCheckedContinuation { continuation in
            let goOn = state.withLock { state in
                if state.held { state.waiting.append(continuation) }
                return !state.held
            }
            if goOn { continuation.resume() }
        }
        return try state.withLock { state throws(TransportError) in
            if !state.failures.isEmpty { throw state.failures.removeFirst() }
            let connection = PortsFakeConnection(configured: state.configured)
            if state.exclusive { connection.bindExclusively() }
            for (call, error) in state.answers { connection.answer(call, with: error) }
            state.made.append(connection)
            return connection
        }
    }
}

/// A loopback check whose taken and IPv4-only ports a test changes as it goes.
final class PortsMac: Sendable {
    private let state = Mutex((taken: Set<Int>(), ipv4Only: Set<Int>(), checked: [Int]()))

    func take(_ ports: Int...) { state.withLock { $0.taken.formUnion(ports) } }
    func free(_ ports: Int...) { state.withLock { $0.taken.subtract(ports) } }
    func ipv4Only(_ ports: Int...) { state.withLock { $0.ipv4Only.formUnion(ports) } }
    var checked: [Int] { state.withLock { $0.checked } }

    var check: @Sendable (Int) -> LoopbackPorts.Availability {
        { [self] port in
            state.withLock { state in
                state.checked.append(port)
                if state.taken.contains(port) { return .taken }
                return state.ipv4Only.contains(port) ? .freeIPv4Only : .free
            }
        }
    }

    var pick: @Sendable () -> Int? { { 50001 } }
}

/// Whether `condition` holds within `seconds`, polled.
func eventually(_ seconds: Double = 5, _ condition: () async -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + .seconds(seconds)
    while ContinuousClock.now < deadline {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return await condition()
}
