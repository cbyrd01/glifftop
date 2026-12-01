import GliffTransport
import os

/// The separate connection for forwards (`BulkRoute`): which lease a forward is applied on.
///
/// - With the setting on, forwards go on a lease of the separate connection, taken on first
///   need (no asker, so in batch mode) and held until the end or until that connection ends,
///   even after the setting goes off, so a TCP connection through a moved forward isn't cut.
/// - A take that fails (any way but a cancel) marks the host shared only, while still attached
///   to the shared connection, and the forward goes on the shared one; a cancelled one leaves
///   the forwards waiting. The take runs on its own task: a caller gone doesn't cancel it.
/// - Its end makes its forwards wait; they are applied again at once, on a new separate
///   connection or the shared one, on the same Mac ports when free.
extension HostPorts {
    /// The lease the next forward is applied on, and its connection's kind; nil while not
    /// attached to the shared connection, or when the separate one's open was cancelled.
    func forwardingLease() async -> (kind: ConnectionKind, lease: any ForwardingLease)? {
        guard let lease else { return nil }
        guard route.usesSeparate else { return (.shared, lease) }
        if let separate { return (.separate, separate) }
        guard route.mayOpenSeparate(for: target), let connections = route.separate else {
            return (.shared, lease)
        }
        await followSeparate(on: connections)
        let (target, mark) = (target, route.connectMark(for: target))
        let taking = Task { () async -> Result<HostLease, TransportError> in
            do throws(TransportError) {
                return .success(try await connections.lease(for: target))
            } catch {
                return .failure(error)
            }
        }
        var failure: TransportError?
        do {
            let taken = try await taking.value.get()
            // The last hold ended while it opened: nothing is forwarded on it.
            guard !isFinished, !expiring else {
                await taken.end()
                return nil
            }
            (separate, separateCarried) = (taken, false)
            HostPortsLog.separateTaken()
        } catch .cancelled {
            return nil
        } catch {
            failure = error
        }
        // Still attached after the wait: a failure is the host's answer, not the network's.
        guard let lease = self.lease else { return nil }
        if let failure {
            route.separateFailed(for: target, mark: mark, network: BulkRoute.isNetwork(failure))
            HostPortsLog.fellBack(failure)
        }
        return separate.map { (.separate, $0) } ?? (.shared, lease)
    }

    /// The lease a forward active on `kind` is on.
    func heldLease(on kind: ConnectionKind) -> (any ForwardingLease)? {
        switch kind {
        case .shared: lease
        case .separate: separate
        }
    }

    /// Whether `lease` is still the one held for `kind`.
    func isCurrent(_ lease: any ForwardingLease, _ kind: ConnectionKind) -> Bool {
        heldLease(on: kind) === lease
    }

    /// The held separate lease lost a forward: true when it was let go, its end already
    /// announced (or never to be), so a new one may be taken at once; false when its connection
    /// is ended instead, and its end, when announced, applies its forwards again, or when it was
    /// closed (`closeAll()`), and its end makes them wait.
    func separateLost(_ held: HostLease) async -> Bool {
        guard await !held.isLive else {
            await held.channelSilent()
            return false
        }
        guard separate === held, await !held.wasClosed else { return false }
        await dropSeparate()
        return true
    }

    /// At an attachment, of `config`'s forwards: the forwards live on the separate connection
    /// that stay as they are (a config one only while the config keeps its line, else it is
    /// cancelled), and the config lines none of them forwards.
    func keepSeparate(_ config: [Entry]) async -> (kept: Set<ForwardID>, added: [Entry]) {
        for id in entries.filter({ $0.isLiveOnSeparate && $0.kind == .config }).map(\.id) {
            // Read again after each cancel: the person may have stopped it meanwhile.
            guard let index = self.index(of: id), entries[index].isLiveOnSeparate else { continue }
            let entry = entries[index]
            let line = config.contains {
                $0.forwards(entry.destination, entry.remotePort, localPort: entry.wanted)
            }
            guard !line else { continue }
            // Waiting while cancelled, as a move's: a stop meanwhile waits for the cancel, then
            // forgets it, cancelling it again if this one is refused.
            switch await cancelInPlace(entry, meanwhile: .waiting) {
            case true?: entries.removeAll { $0.id == entry.id }
            // Refused, it may still listen: kept, no longer the config's.
            case false?: if let index = self.index(of: entry.id) { entries[index].kind = .manual }
            case nil: break
            }
        }
        let live = entries.filter(\.isLiveOnSeparate)
        // A line is carried only by a live forward on its Mac port.
        let added = config.filter { line in
            !live.contains { line.forwards($0.destination, $0.remotePort, localPort: $0.local) }
        }
        return (Set(live.map(\.id)), added)
    }

    /// Follows the separate connections' events from the first take on.
    private func followSeparate(on connections: HostConnections) async {
        guard separateEvents == nil else { return }
        let stream = await connections.events(for: target)
        guard !isFinished, separateEvents == nil else { return }
        separateEvents = Task { [weak self] in
            for await event in stream { await self?.handleSeparate(event) }
        }
    }

    /// The held separate connection ended: its forwards wait. Lost, they are applied again at
    /// once; closed (`closeAll()`, as at quit), they wait for the next change, so no connection
    /// opens after the close.
    private func handleSeparate(_ event: ConnectionEvent) async {
        guard !isFinished, case .ended(let id, let failure) = event, let held = separate,
            held.connectionID == id
        else { return }
        let lost = failure != nil
        await dropSeparate(lost: lost)
        if lost { await settle() }
    }

    /// Lets go of the separate lease: its forwards wait, before anything else can be made on a
    /// new one.
    private func dropSeparate(lost: Bool = true) async {
        guard let held = separate else { return }
        separate = nil
        // Lost before it carried a forward while the shared one lives: a failed open, as of a
        // host that drops each new master.
        if lost, !separateCarried, lease != nil {
            route.separateFailed(for: target, network: true)
            HostPortsLog.lostUnused()
        }
        makeWaiting(on: .separate)
        await held.end()
    }
}

extension HostPortsLog {
    static func lostUnused() {
        GliffPorts.log.info(
            "forwards: the separate connection ended before its first forward, on the shared one")
    }

    static func separateTaken() { GliffPorts.log.info("forwards: on the separate connection") }

    static func fellBack(_ failure: TransportError) {
        if case .exited(_, .changedHostKey) = failure {
            GliffPorts.log.error(
                "forwards: the separate connection met a changed host key, on the shared one")
        } else {
            GliffPorts.log.info("forwards: the separate connection didn't open, on the shared one")
        }
    }
}
