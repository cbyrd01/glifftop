// Gliff protocol v1 constants. Source of truth: upstream gliff-proto `msg.rs` at v0.5.0.

/// Protocol-wide constants exchanged in the handshake.
public enum GliffProtocol {
    /// The protocol version this client speaks (`PROTOCOL_VERSION`).
    public static let version: UInt16 = 1

    /// Optional features, offered by name in Hello and echoed in HelloAck by a server that has
    /// them.
    public enum Feature {
        /// The server applies `ClientMessage.locks`; sent only once the server echoes it.
        public static let lockState = "lock-state"
    }
}

/// `ServerMessage.error` codes.
public enum ErrorCode {
    public static let version: UInt16 = 1
    public static let noChroma: UInt16 = 2
    public static let noCodec: UInt16 = 3
    /// The server could not start the session. Outside the incompatible range, so a
    /// reconnect may succeed.
    public static let setup: UInt16 = 256
    /// The host ended the session (its server got SIGTERM or SIGINT). Reconnecting would
    /// start a new session the host just ended, so a client doesn't retry by itself.
    public static let endedByHost: UInt16 = 257

    /// Codes 1 to 255 mean the two ends cannot work together, so reconnecting would fail
    /// the same way. A new code in that range is fatal even if this client predates it.
    public static func isIncompatible(_ code: UInt16) -> Bool {
        (1..<256).contains(code)
    }
}
