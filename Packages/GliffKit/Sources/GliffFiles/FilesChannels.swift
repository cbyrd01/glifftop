public import GliffTransport

/// How `HostFiles` reaches its host: the sftp channel, and a channel that runs one command.
/// Each takes the asker that answers a sign-in while it waits.
public struct FilesChannels: Sendable {
    let files: @Sendable ((any SignInAsker)?) -> any Transport
    let command: @Sendable (String, (any SignInAsker)?) -> any Transport

    public init(
        files: @escaping @Sendable ((any SignInAsker)?) -> any Transport,
        command: @escaping @Sendable (String, (any SignInAsker)?) -> any Transport
    ) {
        (self.files, self.command) = (files, command)
    }

    /// Channels on `target`'s connection the route picks: the separate one while its setting is
    /// on (with no asker), else, or when it won't open, the shared one.
    public init(route: BulkRoute, target: SSHTarget) {
        self.init(
            files: {
                BulkTransport(
                    route: route, target: target, request: .subsystem(SFTPSubsystem.name), asker: $0)
            },
            command: { BulkTransport(route: route, target: target, request: .command($0), asker: $1) })
    }

    /// Channels on `target`'s shared connection.
    public init(connections: HostConnections, target: SSHTarget) {
        self.init(route: BulkRoute(shared: connections), target: target)
    }
}
