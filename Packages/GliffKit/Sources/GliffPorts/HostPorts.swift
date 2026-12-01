public import GliffTransport

/// One host's forwards, kept while a window holds them (`PortsRegistry`).
///
/// - Its work runs one pass at a time (`settle`): attaching, applying, and the end of the
///   grace. A change during a pass makes it go round again.
/// - It attaches a passive lease on its first hold and at each `.opened` while it has none:
///   it never opens a shared connection, asks a sign-in or keeps one open.
/// - Forwards go on the route's separate connection when the setting is on, taken on first need
///   and kept until the end (`HostPorts+Separate`); else, or when it won't open, on the shared
///   one through the passive lease.
/// - Attached, it applies its forwards one at a time: config, saved, then those made this
///   session. A lost connection makes them `.waiting` until it attaches again, at once when
///   another connection lives, else at the next `.opened`.
/// - Re-applied, a forward takes its old Mac port when free, else the chooser's, with a
///   `.moved` notice. The setting changing moves each forward on its Mac port
///   (`HostPorts+Move`).
/// - Attached, it runs the watcher on a spare place (`HostPorts+Watcher`) and offers the new
///   ports it reports (`HostPorts+Offers`).
/// - 10 s after the last hold ends it cancels every forward, ends its lease and is dropped.
/// - Logs counts only: never a port, address, destination, name or config line.
public actor HostPorts {
    /// One forward, as kept.
    struct Entry {
        let id: ForwardID
        /// An automatic forward saved becomes the machine's.
        var kind: ForwardKind
        let destination: ForwardDestination
        let remotePort: Int
        /// The Mac port it asks for first: remembered (saved), typed or configured.
        let wanted: Int?
        /// Tried alone, never moved: a config forward's port, or one the person typed.
        let exact: Bool
        /// A config forward's bind address isn't loopback.
        var bindNotLoopback = false
        /// What the window says of it: forwarded automatically, or moved.
        var notice: PortNotice?
        /// The Mac port it has, or last had.
        var local: Int?
        /// The Mac port it asked for, when it got another.
        var movedFrom: Int?
        var state: ForwardState = .waiting
        /// The connection it is active on.
        var connection: ConnectionKind = .shared
        /// Moving to the other connection: applied before any other waiting forward, so none
        /// takes the Mac port it just freed, until it is active or failed.
        var moving = false
        /// The loopbacks its Mac port is asked for again on, with no check, at its next apply: a
        /// move's, as the port it just freed is its own. Spent at that apply, whatever its
        /// outcome, so a later one checks the port.
        var ownPort: Loopbacks?
    }

    /// A port on the host, as a forward reaches it.
    struct HostPort: Hashable {
        let destination: ForwardDestination
        let port: Int

    }

    public nonisolated let target: SSHTarget
    let route: BulkRoute
    var connections: HostConnections { route.shared }
    let clock: any Clock<Duration>
    let chooser: LocalPortChooser
    private let publishSnapshot: @Sendable (PortsSnapshot) -> Void
    private let finished: @Sendable (HostPorts) async -> Void
    static let grace = Duration.seconds(10)

    var entries: [Entry] = []
    var nextID = 0
    var lease: PassiveLease?
    /// The separate connection's lease, held from the first forward on it to the end, or until
    /// that connection ends.
    var separate: HostLease?
    /// Follows the separate connection's events, from the first take on.
    var separateEvents: Task<Void, Never>?
    var notApplied: [String] = []
    /// The grace has run out: the pass under way is the last.
    var expiring = false
    /// The setting changed: active forwards move at the next pass that runs attached.
    var rerouting = false
    /// A forward was applied on the held separate lease: its loss is no failed open.
    var separateCarried = false
    private var holds: [Int: [PortForward]] = [:]
    /// Saved forwards the person stopped: not added again until the next attachment, or until
    /// no hold saves them (`pruneStopped`).
    var stoppedSaved: Set<HostPort> = []
    /// A window holds these ports.
    var isHeld: Bool { !holds.isEmpty }
    private var settling = false
    private var again = false
    private var subscribed = false
    private var events: Task<Void, Never>?
    private var graceTask: Task<Void, Never>?
    private(set) var isFinished = false
    /// Which grace is running: an earlier one that ends late changes nothing.
    private var grace = 0
    // The watcher and the offers.
    var detection = PortDetection.idle
    var watcher: Task<Void, Never>?
    /// A place was freed while the watcher waited for one, or was still ending.
    var placeWasFreed = false
    /// The latest frame, while the watcher reads them.
    var frame: PortFrame?
    /// The ports of this attachment's last frame; nil before its first, which is silent.
    var known: Set<Int>?
    /// New Available ports with a notice, oldest first.
    var offered: [RemotePort] = []
    /// The ports of offers not answered when the watcher stopped: offered again when a frame
    /// shows them, even a first.
    var unanswered: Set<Int> = []
    var ignored: Set<Int> = []
    private let automaticSetting: AutomaticSetting
    var automatic: Bool { automaticSetting.isOn }
    /// Automatic forwards whose port is gone, each with the timer that stops it.
    var absent: [ForwardID: Task<Void, Never>] = [:]
    /// The cancels of each forward being stopped.
    var stops: [ForwardID: Task<Bool, Never>] = [:]
    /// Stops asked while another's cancel ran (a move's), whether the person asked, and the
    /// callers waiting for them.
    var stopsAfterCancel: [ForwardID: (asked: Bool, waiters: [CheckedContinuation<Void, Never>])] = [:]

    /// Waiting for it to end; nil once it has.
    var endWaiters: [CheckedContinuation<Void, Never>]? = []

    init(
        target: SSHTarget, route: BulkRoute, clock: any Clock<Duration>,
        chooser: LocalPortChooser, publish: @escaping @Sendable (PortsSnapshot) -> Void,
        automatic: AutomaticSetting, finished: @escaping @Sendable (HostPorts) async -> Void
    ) {
        (self.target, self.route, self.clock, self.chooser) = (target, route, clock, chooser)
        (publishSnapshot, automaticSetting, self.finished) = (publish, automatic, finished)
    }

    func publish() {
        guard !isFinished else { return }
        publishSnapshot(snapshot)
    }

    /// Attaches when it has no lease, then applies the waiting forwards, or ends once the grace
    /// has run out; a call during a pass makes that pass go round again.
    func settle() async {
        again = true
        guard !settling else { return }
        settling = true
        defer { settling = false }
        while again, !isFinished {
            again = false
            if expiring {
                await expire()
            } else {
                if lease == nil { await attach() }
                if rerouting { await reroute() }
                await drain()
            }
        }
    }

    // MARK: Holds

    /// False once the grace has run out, after its forwards are cancelled and it is dropped:
    /// the registry makes a new HostPorts, which finds their Mac ports free.
    func addHold(_ id: Int, saved: [PortForward]) async -> Bool {
        guard !isFinished else {
            await untilEnded()
            return false
        }
        graceTask?.cancel()
        (graceTask, expiring) = (nil, false)
        holds[id] = saved
        addSaved(saved)
        if !subscribed {
            subscribed = true
            let stream = await connections.events(for: target)
            if !isFinished {
                events = Task { [weak self] in
                    for await event in stream { await self?.handle(event) }
                }
            }
        }
        await settle()
        return true
    }

    private func untilEnded() async {
        guard endWaiters != nil else { return }
        await withCheckedContinuation { endWaiters?.append($0) }
    }

    func updateHold(_ id: Int, saved: [PortForward]) async {
        guard holds[id] != nil else { return }
        holds[id] = saved
        pruneStopped()
        addSaved(saved)
        await settle()
    }

    func removeHold(_ id: Int) {
        guard holds.removeValue(forKey: id) != nil else { return }
        pruneStopped()
        guard !isHeld, !isFinished else { return }
        grace += 1
        graceTask = Task { [clock, grace] in
            guard (try? await clock.sleep(for: Self.grace)) != nil else { return }
            await self.graceEnded(grace)
        }
    }

    private func graceEnded(_ generation: Int) async {
        guard generation == grace, !isHeld, !isFinished else { return }
        expiring = true
        await settle()
    }

    /// Whether a hold saves `port`.
    func isSaved(_ port: HostPort) -> Bool { holds.values.joined().contains { $0.hostPort == port } }

    /// A stopped port no hold saves is forgotten: saved again, it is forwarded.
    private func pruneStopped() {
        stoppedSaved.formIntersection(holds.values.joined().map(\.hostPort))
    }

    /// The holds' forwards of `port` come back, as after a stop the person didn't ask for.
    func restoreSaved(_ port: HostPort) async {
        addSaved(holds.sorted { $0.key < $1.key }.flatMap(\.value).filter { $0.hostPort == port })
        await settle()
    }

    /// Saved forwards are kept until the last hold ends: a port already forwarded isn't added
    /// again.
    private func addSaved(_ saved: [PortForward]) {
        guard appendSaved(saved) else { return }
        dropTakenOffers()
        publish()
    }

    /// `addSaved` but for the snapshot, which the caller publishes; whether any changed. An
    /// automatic forward saved is the machine's, never stopped for absence.
    private func appendSaved(_ saved: [PortForward]) -> Bool {
        var changed = false
        for forward in saved where !stoppedSaved.contains(forward.hostPort) {
            if let index = entries.firstIndex(where: { $0.forwards(forward.destination, forward.remotePort) })
            {
                guard entries[index].kind == .automatic else { continue }
                entries[index].kind = .saved
                absent.removeValue(forKey: entries[index].id)?.cancel()
            } else {
                entries.append(
                    Entry(
                        id: newID(), kind: .saved, destination: forward.destination,
                        remotePort: forward.remotePort, wanted: forward.localPort, exact: false))
            }
            changed = true
        }
        return changed
    }

    private func expire() async {
        isFinished = true
        events?.cancel()
        separateEvents?.cancel()
        // Its channel closes before the lease gives back the watcher's place.
        let watching = watcher
        endWatch()
        await watching?.value
        for stop in stops.values { _ = await stop.value }
        var cancelled = 0
        var refused = 0
        for entry in entries {
            guard let (forward, loopbacks, on) = place(of: entry) else { continue }
            if await Self.cancel(forward, loopbacks, on: on) { cancelled += 1 } else { refused += 1 }
        }
        await lease?.end()
        await separate?.end()
        (lease, separate) = (nil, nil)
        HostPortsLog.ended(forwards: cancelled)
        if refused > 0 { HostPortsLog.refused(cancels: refused) }
        entries = []
        await finished(self)
        for waiter in endWaiters ?? [] { waiter.resume() }
        endWaiters = nil
    }

    // MARK: Connections

    private func handle(_ event: ConnectionEvent) async {
        guard !isFinished else { return }
        switch event {
        case .opened:
            if lease == nil { await settle() }
        case .ended(let id, _):
            if id == lease?.connectionID { detach() }
            if lease == nil { await settle() }
        case .placeFreed(let id):
            guard id == lease?.connectionID else { return }
            placeWasFreed = true
            if watcher == nil, detection == .waitingForPlace { startWatcher() }
        }
    }

    /// Lets go of a lost shared connection. The master took its listeners with it: forwards on
    /// it wait for the next, a failed one stays failed, one being stopped is not applied again,
    /// and those on the separate connection stay.
    func detach() {
        lease = nil
        endWatch()
        makeWaiting(on: .shared)
    }

    /// The forwards active on connection `kind`, gone with it, wait for the next.
    func makeWaiting(on kind: ConnectionKind) {
        var waiting = 0
        for index in entries.indices where entries[index].connection == kind && entries[index].isActive {
            entries[index].state = .waiting
            waiting += 1
        }
        HostPortsLog.waiting(forwards: waiting)
        publish()
    }

    /// Attaches to the host's live connection, if any, and takes its config forwards.
    private func attach() async {
        guard isHeld, let attached = await connections.attach(to: target) else { return }
        lease = attached
        let configured = await attached.configuredForwards
        guard lease === attached else { return }
        // Config forwards come back on each attachment, a stopped one included.
        let config = configured.local.map { line in
            var entry = Entry(
                id: newID(), kind: .config, destination: line.forward.destination,
                remotePort: line.forward.remotePort, wanted: line.forward.localPort, exact: true)
            entry.bindNotLoopback = !Self.isLoopbackBind(line.bind)
            return entry
        }
        // A port the config forwards is kept once, as the config's, but for those live on the
        // separate connection (`keepSeparate`).
        let (kept, added) = await keepSeparate(config)
        guard lease === attached else { return }
        entries =
            added
            + entries.filter { entry in
                kept.contains(entry.id)
                    || entry.kind != .config
                        && !added.contains {
                            $0.forwards(entry.destination, entry.remotePort, localPort: entry.typed)
                        }
            }
        notApplied = configured.notApplied
        // The holds' saved ports the config no longer forwards are theirs again, a stopped one
        // included.
        stoppedSaved = []
        _ = appendSaved(holds.sorted { $0.key < $1.key }.flatMap(\.value))
        dropTakenOffers()
        publish()
        startWatcher()
    }

    /// A bind address that is loopback, or none (ssh's default, loopback). An empty one is
    /// every interface, as `*` is.
    static func isLoopbackBind(_ bind: String?) -> Bool {
        guard let bind else { return true }
        return ForwardDestination(configuredHost: bind)?.isLoopback ?? false
    }

    func newID() -> ForwardID {
        nextID += 1
        return ForwardID(value: nextID)
    }
}
