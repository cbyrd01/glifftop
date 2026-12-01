public import GliffTransport
import os

/// Making, stopping and applying forwards, one at a time.
extension HostPorts {
    /// Forwards `remote` on the host to a Mac port: `localPort` alone when the person typed
    /// one (it fails when taken), else the chooser's. A forward of it already kept, on that
    /// Mac port if one is typed, is the one there is (a failed one tried again). Nil once these
    /// ports have ended: the registry has others for the host.
    @discardableResult
    public func forward(remote: Int, destination: ForwardDestination, localPort: Int?) async -> ForwardID? {
        guard !isFinished else { return nil }
        if let kept = entries.first(where: { entry in
            entry.forwards(destination, remote, localPort: localPort) && entry.state != .stopping
        }) {
            if case .failed = kept.state { await retry(kept.id) }
            return kept.id
        }
        let id = newID()
        entries.append(
            Entry(
                id: id, kind: .manual, destination: destination, remotePort: remote, wanted: localPort,
                exact: localPort != nil))
        dropTakenOffers()
        publish()
        await settle()
        return id
    }

    /// Cancels a forward on its loopbacks and removes it. A config or saved forward comes back
    /// on the next attachment. One already stopping is left to finish; one whose cancel the
    /// master refuses stays active, as it may still listen.
    public func stop(_ id: ForwardID) async { await stop(id, asked: true) }

    /// `stop`, `asked` by the person or not (a port gone): only the person's leaves a saved
    /// port stopped.
    func stop(_ id: ForwardID, asked: Bool) async {
        // Once the grace has ended, the end cancels every forward itself.
        guard !isFinished, let index = entries.firstIndex(where: { $0.id == id }),
            entries[index].state != .stopping
        else { return }
        // A move's cancel under way: stopping, so the move applies it nowhere; that cancel's
        // end finishes the stop (`cancelInPlace`).
        if stops[id] != nil {
            entries[index].state = .stopping
            publish()
            await withCheckedContinuation { stopsAfterCancel[id, default: (asked, [])].waiters.append($0) }
            return
        }
        let entry = entries[index]
        absent.removeValue(forKey: id)?.cancel()
        if await cancelInPlace(entry) != false { forget(entry, asked: asked) }
        publish()
    }

    /// Cancels an active forward on its own connection, `meanwhile`'s state: true once gone
    /// (or its connection with it); false when the master refused, and it is put back as it was;
    /// nil when it isn't active.
    func cancelInPlace(_ entry: Entry, meanwhile: ForwardState = .stopping) async -> Bool? {
        guard let (forward, loopbacks, lease) = place(of: entry), let index = self.index(of: entry.id) else {
            return nil
        }
        entries[index].state = meanwhile
        publish()
        // The grace's end waits for these cancels before it ends the lease.
        let cancelling = Task { await Self.cancel(forward, loopbacks, on: lease) }
        stops[entry.id] = cancelling
        let gone = await cancelling.value
        stops[entry.id] = nil
        // A stop that came meanwhile: done with this cancel, or with its own once refused.
        let stopping = stopsAfterCancel.removeValue(forKey: entry.id)
        defer { for waiter in stopping?.waiters ?? [] { waiter.resume() } }
        guard !gone, isCurrent(lease, entry.connection), let index = self.index(of: entry.id) else {
            if let stopping, let index = self.index(of: entry.id) {
                forget(entries[index], asked: stopping.asked)
                publish()
            }
            return true
        }
        HostPortsLog.refused(cancels: 1)
        entries[index].state = entry.state
        if let stopping { await stop(entry.id, asked: stopping.asked) }
        return false
    }

    /// An active forward's Mac forward, its loopbacks and the lease it is on.
    func place(of entry: Entry) -> (forward: PortForward, loopbacks: Loopbacks, lease: any ForwardingLease)? {
        guard case .active(let local, let loopbacks) = entry.state, let forward = entry.forward(local: local),
            let lease = heldLease(on: entry.connection)
        else { return nil }
        return (forward, loopbacks, lease)
    }

    func index(of id: ForwardID) -> Int? { entries.firstIndex { $0.id == id } }

    /// Drops a stopped forward; one a hold saves stays stopped while this attachment lasts,
    /// if the person `asked`.
    private func forget(_ entry: Entry, asked: Bool) {
        entries.removeAll { $0.id == entry.id }
        if asked, isSaved(entry.hostPort) { stoppedSaved.insert(entry.hostPort) }
    }

    /// Applies a failed forward again.
    public func retry(_ id: ForwardID) async {
        guard let index = entries.firstIndex(where: { $0.id == id }), case .failed = entries[index].state
        else { return }
        entries[index].state = .waiting
        publish()
        await settle()
    }

    /// Dismisses a notice.
    public func dismiss(_ notice: PortNotice) {
        switch notice {
        case .listening(let offer): offered.removeAll { $0.port == offer.port }
        case .several(let ports): offered.removeAll { ports.contains($0.port) }
        case .forwarded, .moved:
            if let index = entries.firstIndex(where: { $0.notice == notice }) { entries[index].notice = nil }
        }
        publish()
    }

    /// Applies the waiting forwards one at a time, a moving one first, then config, saved and
    /// those made this session, while attached to the shared connection, each on the connection
    /// `forwardingLease()` picks; returns once none is left, a connection is gone, the separate
    /// one's open was cancelled or the grace has run out.
    func drain() async {
        var applied: [ConnectionKind: Int] = [:]
        while !expiring, nextWaiting != nil {
            guard let (kind, lease) = await forwardingLease(), !expiring, let next = nextWaiting else {
                break
            }
            guard let outcome = await apply(next, kind, on: lease) else {
                // Lost without an end announced: the shared one attaches again at the next open
                // or end; a separate one let go is taken anew, else its end applies them again.
                guard isCurrent(lease, kind) else { break }
                if kind == .shared {
                    detach()
                    break
                }
                if let held = lease as? HostLease, await separateLost(held) { continue }
                break
            }
            if outcome { applied[kind, default: 0] += 1 }
        }
        if !applied.isEmpty { HostPortsLog.applied(applied, of: entries) }
    }

    /// The first waiting forward: one moving first, so no other takes the Mac port its move just
    /// freed; then in `order`.
    private var nextWaiting: Entry? {
        entries.first { $0.state == .waiting && $0.moving }
            ?? Self.order.lazy.compactMap { kind in
                self.entries.first { $0.kind == kind && $0.state == .waiting }
            }.first
    }

    static let order: [ForwardKind] = [.config, .saved, .manual, .automatic]

    /// Applies one forward on `lease`, of connection `kind`: true when it became active, false
    /// when it failed or was stopped meanwhile, nil when the connection is gone (it stays
    /// `.waiting`).
    func apply(_ entry: Entry, _ kind: ConnectionKind, on lease: any ForwardingLease) async -> Bool? {
        if let index = index(of: entry.id) { entries[index].ownPort = nil }
        let made = await make(entry, on: lease)
        let index = entries.firstIndex { $0.id == entry.id }
        guard isCurrent(lease, kind), let index else {
            // Stopped, or its connection ended, while it was applied: what was made goes, and
            // a forward still kept is applied on the next connection.
            if case .success(let choice) = made, let forward = entry.forward(local: choice.port) {
                await Self.cancel(forward, choice.loopbacks, on: lease)
            }
            return index == nil ? false : nil
        }
        switch made {
        case .success(let choice):
            let old = entries[index].local
            let remembered = old ?? entry.wanted
            let asked = LocalPortChooser.firstTry(remote: entry.remotePort, remembered: remembered)
            // The chooser's own start under 1024 is no port anyone asked for.
            let moved = choice.port != asked && (remembered != nil || asked == entry.remotePort)
            // A forward that had a Mac port, or a saved one, may be in a bookmark: it says so.
            let notice: PortNotice? =
                if entry.kind == .automatic, old == nil {
                    .forwarded(id: entry.id, remote: entry.remotePort, local: choice.port)
                } else if moved, old != nil || entry.kind == .saved {
                    .moved(id: entry.id, remote: entry.remotePort, from: asked, to: choice.port)
                } else {
                    nil
                }
            // The latest replaces the forward's earlier one.
            if let notice { entries[index].notice = notice }
            if moved { entries[index].movedFrom = asked }
            entries[index].local = choice.port
            entries[index].state = .active(local: choice.port, loopbacks: choice.loopbacks)
            entries[index].connection = kind
            if kind == .separate { separateCarried = true }
        case .failure(.connectionLost):
            entries[index].state = .waiting
        case .failure(.localPortInUse):
            (entries[index].state, entries[index].notice) = (.failed(.localPortInUse), nil)
            entries[index].movedFrom = nil
        case .failure:
            (entries[index].state, entries[index].notice) = (.failed(.failed), nil)
            entries[index].movedFrom = nil
        }
        if case .failure(.connectionLost) = made {
            publish()
            return nil
        }
        entries[index].moving = false
        publish()
        return made.isSuccess
    }

    /// Chooses a Mac port and forwards it on 127.0.0.1, then ::1. A port ssh finds taken since
    /// the check (not a config or typed one) gives one more choice, from the next port. A move
    /// first asks for its own port on its loopbacks (`ownPort`), with no check.
    private func make(_ entry: Entry, on lease: any ForwardingLease) async -> Result<Choice, ForwardError> {
        var skipping = entry.kind == .automatic ? AutomaticPortPolicy.databasePorts : []
        var from = entry.local ?? entry.wanted
        for attempt in 1...2 {
            let choice: Choice
            if attempt == 1, let local = entry.local, let own = entry.ownPort {
                choice = Choice(port: local, loopbacks: own)
            } else if let chosen = await Self.choose(entry, from: from, skipping: skipping, chooser) {
                choice = chosen
            } else {
                return .failure(.localPortInUse)
            }
            guard let forward = entry.forward(local: choice.port) else { return .failure(.failed) }
            switch await Self.request(forward, on: .ipv4, lease) {
            case nil:
                guard choice.loopbacks == .both else { return .success(choice) }
                switch await Self.request(forward, on: .ipv6, lease) {
                case nil: return .success(choice)
                case .connectionLost: return .failure(.connectionLost)
                default: return .success(Choice(port: choice.port, loopbacks: .ipv4Only))
                }
            case .localPortInUse where !entry.exact && attempt == 1:
                (from, skipping) = (choice.port + 1, skipping.union([choice.port]))
            case let error?:
                return .failure(error)
            }
        }
        return .failure(.localPortInUse)
    }

    typealias Choice = LocalPortChooser.Choice

    /// The loopback checks bind sockets and may wait: off the actor.
    @concurrent
    private nonisolated static func choose(
        _ entry: Entry, from: Int?, skipping: Set<Int>, _ chooser: LocalPortChooser
    ) async -> Choice? {
        if entry.exact { return entry.wanted.flatMap(chooser.exactly) }
        return chooser.choose(remote: entry.remotePort, remembered: from, skipping: skipping)
    }

    /// One request, retried once after `.timedOut`. A forward that timed out may have been
    /// made, so it is cancelled before the retry and after the last.
    private static func request(_ forward: PortForward, on loopback: Loopback, _ lease: any ForwardingLease)
        async
        -> ForwardError?
    {
        for attempt in 1...2 {
            do {
                try await lease.forward(forward, on: loopback)
                return nil
            } catch .timedOut {
                try? await lease.cancel(forward, on: loopback)
                if attempt == 2 { return .timedOut }
            } catch {
                return error
            }
        }
        return .timedOut
    }

    /// Cancels `forward` on the loopbacks it holds: true once it is gone, cancelled or ended
    /// with its connection; false when the master refused a cancel, so it may still listen.
    @discardableResult
    static func cancel(_ forward: PortForward, _ loopbacks: Loopbacks, on lease: any ForwardingLease) async
        -> Bool
    {
        var gone = await cancelled(forward, on: .ipv4, lease)
        if loopbacks == .both { gone = await cancelled(forward, on: .ipv6, lease) && gone }
        return gone
    }

    private static func cancelled(_ forward: PortForward, on loopback: Loopback, _ lease: any ForwardingLease)
        async
        -> Bool
    {
        do {
            try await lease.cancel(forward, on: loopback)
            return true
        } catch {
            return error == .connectionLost
        }
    }
}

extension PortForward {
    var hostPort: HostPorts.HostPort { HostPorts.HostPort(destination: destination, port: remotePort) }
}

extension HostPorts.Entry {
    var hostPort: HostPorts.HostPort { HostPorts.HostPort(destination: destination, port: remotePort) }

    /// Whether it is the forward of `remotePort` at `destination`, on Mac port `localPort` when
    /// one is typed: one port forwarded twice is the same forward, but on a Mac port of its own.
    func forwards(_ destination: ForwardDestination, _ remotePort: Int, localPort: Int? = nil) -> Bool {
        hostPort == HostPorts.HostPort(destination: destination, port: remotePort)
            && (localPort == nil || localPort == local || localPort == wanted)
    }

    /// Whether it is active on the separate connection, which outlasts the shared one.
    var isLiveOnSeparate: Bool { isActive && connection == .separate }

    var isActive: Bool {
        if case .active = state { true } else { false }
    }

    /// The Mac port the person typed, if any.
    var typed: Int? { kind == .config || !exact ? nil : wanted }

    /// The forward at Mac port `local`.
    func forward(local: Int) -> PortForward? {
        PortForward(localPort: local, destination: destination, remotePort: remotePort)
    }
}

extension Result {
    fileprivate var isSuccess: Bool {
        if case .success = self { true } else { false }
    }
}

/// HostPorts' log lines: counts and kinds only.
enum HostPortsLog {
    static func applied(_ counts: [ConnectionKind: Int], of entries: [HostPorts.Entry]) {
        let failed = entries.filter { if case .failed = $0.state { true } else { false } }.count
        let (shared, separate) = (counts[.shared] ?? 0, counts[.separate] ?? 0)
        GliffPorts.log.info(
            "forwards applied: \(shared, privacy: .public) shared, \(separate, privacy: .public) separate, failed: \(failed, privacy: .public)"
        )
    }

    static func waiting(forwards count: Int) {
        GliffPorts.log.info("connection ended: \(count, privacy: .public) forwards waiting")
    }

    static func ended(forwards count: Int) {
        GliffPorts.log.info("ports released: \(count, privacy: .public) forwards cancelled")
    }

    /// Cancels the master refused: their listeners stay until the connection ends.
    static func refused(cancels count: Int) {
        GliffPorts.log.error("forward cancels refused: \(count, privacy: .public)")
    }
}
