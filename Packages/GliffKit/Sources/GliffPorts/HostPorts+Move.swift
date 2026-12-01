import GliffTransport
import os

/// The setting changing: forwards move to the connection it now picks, on their Mac ports.
///
/// - Each active forward on the other connection, one at a time, is cancelled there and
///   applied on the new one (`drain`) before any other waiting forward, at its Mac port and
///   loopbacks with no loopback check, as the port it just freed is its own; a TCP connection
///   through the old forward runs on until it closes. Only that apply skips the check: after
///   the new connection was lost on the way, the next apply (still first) checks the port, so
///   the forward moves only when something else holds it.
/// - A cancel the master refuses leaves the forward where it is. A port ssh refuses on the new
///   connection is applied as after a reconnect: the chooser's, with a `.moved` notice; a config
///   or typed one fails as in use.
/// - The separate connection is taken only when a forward moves to it. A change while detached
///   moves them at the next attachment.
extension HostPorts {
    /// The setting changed: forwards move at the next pass that runs attached.
    public func routeChanged() async {
        guard !isFinished else { return }
        rerouting = true
        await settle()
    }

    /// Moves the active forwards on the connection the setting no longer picks, each applied
    /// at once; done (`rerouting` cleared) once none is left to move but those refused.
    func reroute() async {
        var refused: Set<ForwardID> = []
        var moved = 0
        defer { if moved > 0 { HostPortsLog.moved(moved) } }
        while true {
            // Detached, the move waits for the next attachment.
            guard !expiring, lease != nil else { return }
            let wanted: ConnectionKind = route.usesSeparate ? .separate : .shared
            guard
                let entry = entries.first(where: {
                    $0.isActive && $0.connection != wanted && !refused.contains($0.id)
                })
            else { break }
            // Nil: detached, or the separate open cancelled; the move waits for the next pass.
            guard let (kind, _) = await forwardingLease() else { return }
            // Changed while it opened: the next round follows the latest choice.
            guard wanted == (route.usesSeparate ? .separate : .shared) else { continue }
            // The separate connection wouldn't open: the forwards stay on the shared one.
            guard kind == wanted else { break }
            guard let current = index(of: entry.id).map({ entries[$0] }), current.isActive,
                current.connection != kind
            else { continue }
            // Waiting while cancelled: a stop meanwhile waits for the cancel, then forgets it.
            guard let (_, loopbacks, _) = place(of: current),
                await cancelInPlace(current, meanwhile: .waiting) == true,
                let index = self.index(of: entry.id)
            else {
                refused.insert(entry.id)
                continue
            }
            (entries[index].moving, entries[index].ownPort) = (true, loopbacks)
            await drain()
            if let index = self.index(of: entry.id), entries[index].isActive,
                entries[index].connection == kind
            {
                moved += 1
            }
        }
        rerouting = false
    }
}

extension HostPortsLog {
    static func moved(_ count: Int) {
        GliffPorts.log.info("forwards moved to the other connection: \(count, privacy: .public)")
    }
}
