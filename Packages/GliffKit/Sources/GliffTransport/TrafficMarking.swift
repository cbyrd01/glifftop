/// How a connection's packets are marked (ssh's `IPQoS`), for a network that queues by it,
/// such as Wi-Fi's access categories. Only a master's marking counts: its channels' packets
/// go out on its socket.
///
/// - `interactive`: `ef`, the sessions' marking, so the picture and input go ahead. OpenSSH 10
///   reads the old `lowdelay` keyword as no marking at all.
/// - `bulk`: `af11`, the separate connection's for port forwards and files, so their transfers
///   don't share the picture's queue.
public enum TrafficMarking: String, Sendable {
    case interactive = "ef"
    case bulk = "af11"

    /// The `-o` value ssh reads.
    var option: String { "IPQoS=" + rawValue }
}
