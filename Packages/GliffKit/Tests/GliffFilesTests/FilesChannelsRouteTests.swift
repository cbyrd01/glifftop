import GliffTestSupport
import GliffTransport
import Synchronization
import Testing

@testable import GliffFiles

/// A connection that records the channels asked of it, each one open and silent.
final class RecordingHostConnection: HostConnection {
    enum Request: Equatable {
        case subsystem(String)
        case command(String)
    }

    private let recorded = Mutex<[Request]>([])
    var requests: [Request] { recorded.withLock { $0 } }

    func channel(command: String, logsStderr: Bool) async throws(TransportError) -> any ByteConnection {
        recorded.withLock { $0.append(.command(command)) }
        return ScriptedSFTPPeer(version: nil)
    }

    func channel(subsystem name: String) async throws(TransportError) -> any ByteConnection {
        recorded.withLock { $0.append(.subsystem(name)) }
        return ScriptedSFTPPeer(version: nil)
    }

    /// It lives until `closeAll()` cancels its watcher.
    func ended() async -> ConnectFailure? {
        try? await Task.sleep(for: .seconds(86_400))
        return nil
    }

    func invalidate() async {}
    func close() async {}
    func forward(_ forward: PortForward, on loopback: Loopback) async throws(ForwardError) {}
    func cancel(_ forward: PortForward, on loopback: Loopback) async throws(ForwardError) {}
    var configuredForwards: ConfiguredForwards { get async { .none } }
}

/// The sftp channel and the folders command go on the route's choice of connection.
@Suite struct FilesChannelsRouteTests {
    let sharedHost = RecordingHostConnection()
    let separateHost = RecordingHostConnection()
    let shared: HostConnections
    let separate: HostConnections
    let route: BulkRoute

    init() {
        let (sharedHost, separateHost) = (sharedHost, separateHost)
        shared = HostConnections(open: { _, _ in sharedHost }, clock: ManualClock())
        separate = HostConnections(open: { _, _ in separateHost }, clock: ManualClock())
        route = BulkRoute(shared: shared, separate: separate)
    }

    /// Opens both channels, then closes the connections.
    func connectBoth() async throws {
        let channels = FilesChannels(route: route, target: try SSHTarget("omarchy"))
        _ = try await channels.files(nil).connect()
        _ = try await channels.command(HostFoldersCommand.remoteCommand, nil).connect()
        await shared.closeAll()
        await separate.closeAll()
    }

    @Test func theSFTPChannelAndFoldersCommandGoSeparately() async throws {
        try await connectBoth()
        #expect(separateHost.requests == [.subsystem("sftp"), .command(HostFoldersCommand.remoteCommand)])
        #expect(sharedHost.requests == [])
    }

    @Test func offTheyGoShared() async throws {
        route.setUsesSeparate(false)
        try await connectBoth()
        #expect(sharedHost.requests == [.subsystem("sftp"), .command(HostFoldersCommand.remoteCommand)])
        #expect(separateHost.requests == [])
    }
}
