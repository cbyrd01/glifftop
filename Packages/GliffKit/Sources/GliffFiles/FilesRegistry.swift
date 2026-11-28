public import GliffTransport
import Synchronization

/// Keeps one `HostFiles` per host, by the host as typed, for the app's life, and which hosts a
/// session window streams from. Its calls don't wait, so the app's main actor can make them.
public final class FilesRegistry: Sendable {
    private let make: @Sendable (SSHTarget) -> HostFiles
    private let state = Mutex((hosts: [String: HostFiles](), streaming: Set<String>()))

    /// Each host's channels on `connections`, sharing one ledger.
    public convenience init(
        connections: HostConnections, ledger: TemporaryLedger,
        activity: any TransferActivity = ProcessActivity()
    ) {
        self.init { target in
            HostFiles(
                host: target.value, channels: FilesChannels(connections: connections, target: target),
                ledger: ledger, activity: activity)
        }
    }

    init(make: @escaping @Sendable (SSHTarget) -> HostFiles) { self.make = make }

    /// The host's files, made streaming or not as `setStreaming` last said.
    public func files(for target: SSHTarget) -> HostFiles {
        state.withLock { state in
            if let files = state.hosts[target.value] { return files }
            let files = make(target)
            files.setStreaming(state.streaming.contains(target.value))
            state.hosts[target.value] = files
            return files
        }
    }

    /// The hosts (as typed) a session window streams from: their batches run narrower.
    public func setStreaming(hosts: Set<String>) {
        state.withLock { state in
            state.streaming = hosts
            for (host, files) in state.hosts { files.setStreaming(hosts.contains(host)) }
        }
    }
}
