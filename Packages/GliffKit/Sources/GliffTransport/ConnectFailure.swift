/// Why ssh (or the remote command) failed, in terms a person can act on.
public enum ConnectFailure: Equatable, Sendable {
    case unknownHostKey
    /// The key ssh was sent, as ssh printed it, and the name the old key's known_hosts entry is
    /// under (`[addr]:port` for a port other than 22), from the person's own ssh config.
    case changedHostKey(fingerprint: String? = nil, knownHostsName: String? = nil)
    case permissionDenied
    case agentRefused
    case hostNotFound
    /// ssh couldn't resolve a `.local` name: an mDNS lookup on the local network, which macOS
    /// may refuse Glifftop.
    case localNameNotFound
    case connectionRefused
    case unreachable
    /// ssh had no route to the host: the host is off the network, or macOS refuses Glifftop
    /// the local network.
    case noRoute
    case serverNotInstalled
    /// The host refused another session on the shared connection (sshd's `MaxSessions`).
    case channelRefused
    /// The shared connection to the host ended under its sessions.
    case sharedConnectionLost
    /// The shared connection's sign-in didn't finish in time, as when an agent's approval is
    /// never given.
    case signInTimedOut
    /// The person didn't allow the host's key.
    case hostKeyDenied
    /// A reconnect met a host key this Mac doesn't know: only a connection the person starts
    /// asks about one.
    case hostKeyUnchecked
    /// The person cancelled a sign-in question.
    case signInCancelled
    /// The sign-in asked more questions than any honest one does.
    case tooManyQuestions
    /// ssh asked a question Glifftop doesn't recognise, so it couldn't be shown.
    case unknownQuestion
    /// A start macro a person's connect waits for failed, and it stops the session.
    case macroFailed
    /// A lease that may not open a connection found none open with room.
    case noRoomOnConnection
    /// Anything else: the last line ssh printed, or the exit status.
    case other(String)

    /// Where macOS's Local Network consent is, for a failure it may cause.
    private static let localNetworkHint =
        "If it is on your local network, check that Glifftop is allowed in System Settings "
        + "▸ Privacy & Security ▸ Local Network."

    public var message: String {
        switch self {
        case .unknownHostKey:
            "This Mac doesn't know the host's key yet. Connect to the host once with ssh in "
                + "Terminal to check and accept its key."
        case .changedHostKey(let fingerprint, let name):
            "The host's key has changed. This could mean someone is intercepting the connection. "
                + "Check with the host's owner before connecting again."
                + (fingerprint.map { " The host sent the key \(SSHErrorClassifier.displayable($0))." } ?? "")
                + (name.map {
                    " Once you've checked, remove the old key in Terminal with: ssh-keygen -R "
                        + SSHCommand.shellQuoted(SSHErrorClassifier.displayable($0))
                } ?? "")
        case .permissionDenied:
            "The host refused the sign-in. Check that your ssh key is set up for this host."
        case .agentRefused:
            "Your ssh agent declined to sign in. Approve the request in your agent (for example, "
                + "1Password) and try again."
        case .hostNotFound: "That host name couldn't be found."
        case .localNameNotFound: "That host name couldn't be found. " + Self.localNetworkHint
        case .connectionRefused: "The host refused the connection. Is ssh running there?"
        case .unreachable: "The host couldn't be reached."
        case .noRoute: "The host couldn't be reached. " + Self.localNetworkHint
        case .serverNotInstalled: "gliff-server isn't installed on the host, or isn't on its PATH."
        case .channelRefused: "The host refused another session on this connection."
        case .sharedConnectionLost: "The connection to the host was lost."
        case .signInTimedOut:
            "The sign-in didn't finish within a minute. If your ssh agent asked for approval (for "
                + "example, 1Password), approve it and try again."
        case .hostKeyDenied: "You didn't allow the host's key."
        case .hostKeyUnchecked:
            "This Mac doesn't know the host's key yet, and reconnecting never accepts one. "
                + "Connect again to check and accept its key."
        case .signInCancelled: "Sign-in cancelled."
        case .unknownQuestion:
            "ssh asked a question Glifftop doesn't recognise. Connect with ssh in Terminal to see it."
        case .tooManyQuestions: "The host asked too many questions."
        case .macroFailed: "A start macro failed."
        case .noRoomOnConnection: "The connection to the host is full."
        case .other(let text): text
        }
    }
}
