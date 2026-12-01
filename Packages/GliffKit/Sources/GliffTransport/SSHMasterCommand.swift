/// The system ssh's arguments for one shared connection to `target`, a ControlMaster on
/// `socket`, and for what runs through it. ssh keeps the first value it sees for an option, so
/// each command's own options come before `sshArguments` and the person's ssh_config. Those
/// arguments never hold `-M`, which toggles, or the Control options.
///
/// - `master`: `SSHCommand.options` (with `ClearAllForwardings=yes`) and the master's own
///   (`ControlMaster=yes`, `ControlPersist=no`, `ForkAfterAuthentication=no`, `-S socket`,
///   `-N`): a master with no command, in the foreground,
///   that ends with its process, opening none of the config's forwards.
///   `SystemSSHConnection` adds the config's `LocalForward`s itself, with `forward`.
/// - `marking` is its `IPQoS` (`TrafficMarking`): `.bulk` for the separate connection's master.
/// - With `asking`, the master may ask its questions through askpass: no `BatchMode=yes`,
///   ssh's stdin `/dev/null` (`-n`), `StrictHostKeyChecking` from `MasterAsking` first, and
///   `UpdateHostKeys=no` when it says so.
/// - `check`, `exit`, `forward` and `cancel` ask the master whether it is up, to end, and to
///   add or end one forward (an `SSHForwardSpec`); `channel` runs one command through it, with
///   `SSHCommand.channelOptions`, and `subsystem` asks for one subsystem (`sftp`) with the
///   same options. Each has `ControlMaster=no` (a
///   config's `ControlMaster yes` would make ssh ignore the socket and sign in),
///   `ProxyCommand=/usr/bin/false` (which wins over any proxy in the config) and
///   `BatchMode=yes`, so none of them ever signs in on its own.
/// - ssh asks the master for the config's forwards with each channel it opens and each
///   `-O forward`. A channel has `ClearAllForwardings=yes`; a control request reads no config
///   at all (`-F none`), as `ClearAllForwardings` would clear its own `-L` too.
/// - ssh expands `%` tokens in a control path, so `socket`'s `%` is passed as `%%`.
public struct SSHMasterCommand: Equatable, Sendable {
    public var target: SSHTarget
    public var socket: String
    public var sshArguments: [String]
    /// Whether `ConnectTimeout=10` is added to the master, as `SSHCommand.connectTimeout`.
    public var connectTimeout: Bool
    /// How the master may ask its questions; nil: it never asks.
    public var asking: MasterAsking?
    /// How the master's packets are marked.
    public var marking: TrafficMarking

    public init(
        target: SSHTarget, socket: String, sshArguments: [String] = [], connectTimeout: Bool = false,
        asking: MasterAsking? = nil, marking: TrafficMarking = .interactive
    ) {
        (self.target, self.socket, self.sshArguments, self.connectTimeout, self.asking, self.marking) =
            (target, socket, sshArguments, connectTimeout, asking, marking)
    }

    public var master: [String] {
        let own = [
            "-o", "ControlMaster=yes", "-o", "ControlPersist=no", "-o", "ForkAfterAuthentication=no", "-S",
            socketArgument, "-N",
        ]
        return SSHCommand.options(
            sshArguments, connectTimeout: connectTimeout, own: own, asking: asking, marking: marking)
            + ["--", target.value]
    }

    public var check: [String] { askMaster("check") }

    public var exit: [String] { askMaster("exit") }

    /// `spec` is an `SSHForwardSpec`, built from typed values only.
    func forward(_ spec: String) -> [String] { askMaster("forward", ["-L", spec]) }

    func cancel(_ spec: String) -> [String] { askMaster("cancel", ["-L", spec]) }

    /// `command` is one line for the remote login shell, quoted by the caller.
    public func channel(_ command: String) -> [String] {
        channelOptions + ["--", target.value, command]
    }

    /// Asks for the subsystem `name` (`sftp`), with the same options as `channel`. `-s` comes
    /// first: ssh refuses it after a `SessionType`, and keeps the first value it sees, so the
    /// channel options' `SessionType=default` doesn't undo it.
    public func subsystem(_ name: String) -> [String] {
        ["-s"] + channelOptions + ["--", target.value, name]
    }

    /// Every option a channel carries, whatever it asks for.
    private var channelOptions: [String] {
        ["-T", "-S", socketArgument] + Self.guards + SSHCommand.noConfigForwards + SSHCommand.channelOptions
            + sshArguments
    }

    private static let guards = [
        "-o", "ControlMaster=no", "-o", "ProxyCommand=/usr/bin/false", "-o", "BatchMode=yes",
    ]

    private var socketArgument: String { socket.replacing("%", with: "%%") }

    private func askMaster(_ request: String, _ arguments: [String] = []) -> [String] {
        ["-S", socketArgument, "-F", "none"] + Self.guards + ["-O", request] + arguments + [
            "--", target.value,
        ]
    }
}
