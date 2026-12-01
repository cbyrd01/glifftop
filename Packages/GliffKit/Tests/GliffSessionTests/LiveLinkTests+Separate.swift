#if os(macOS)
    import Foundation
    import GliffFiles
    @testable import GliffPorts
    import GliffTestSupport
    @testable import GliffTransport
    import Synchronization
    import Testing

    /// The separate connection against the shared one: one virtual screen at 1920×1080 with a
    /// terminal scrolling, pinged every 250 ms, through nine phases: the scrolling alone, then
    /// a download and an upload through a port forward and through sftp, each on the session's
    /// connection and then on the separate one, the setting changed between phases.
    ///
    /// On the host: a zero server on 127.0.0.1 for the forward, ended with its channel, and a
    /// 64 MiB file of zeros in a folder under `$XDG_RUNTIME_DIR` for sftp, removed at the end
    /// (skipped without it, or with less than 512 MiB free there). Reported, numbers only, as
    /// `live-link-LABEL-separate.txt`: the link report, then each phase's transfer rate.
    extension LiveLinkTests {
        @Test func measuresTheSeparateConnection() async throws {
            try await Self.measuring(Self.measureSeparate)
        }

        static func measureSeparate(_ label: String) async throws {
            let source = FileManager.default.temporaryDirectory.appending(
                path: "glifftop-check-\(UUID()).bin")
            try writeRandomFile(at: source, mebibytes: 64)
            defer { try? FileManager.default.removeItem(at: source) }
            try await LiveScreens.with(1, terminals: false, largest: (1920, 1080)) { screens in
                let screen = screens[0]
                let target = try SSHTarget(try #require(LiveHost.target))
                guard !(try LiveHyprland.run("command -v python3")).isEmpty else {
                    Issue.record("skipped: the zero server needs python3 on the host", severity: .warning)
                    return
                }
                guard
                    let (directory, folder) = try await LiveFilesRoundTripTests.makeFolder(
                        screen.connections, target, then: #"head -c 67108864 /dev/zero > "$d/zeros""#)
                else { return }
                let bench = await SeparateLinkBench(screen: screen, target: target, directory: directory)
                do {
                    try await bench.start()
                    try await Self.measure(on: bench, folder: folder, source: source, label: label)
                } catch {
                    await bench.end()
                    throw error
                }
                await bench.end()
            }
        }

        /// The busy phase, then the eight transfer phases, each with the forward checked on the
        /// connection the setting picks and on its Mac port.
        static func measure(on bench: SeparateLinkBench, folder: RemotePath, source: URL, label: String)
            async throws
        {
            let screen = bench.screen
            let local = try await bench.forwardPort(on: .shared)
            try await Self.openScroller(screen)
            var phases = [try await Self.phase("busy", seconds: 30, screen)]
            var rates = ["busy: transfer-mbit-per-s 0"]
            let (files, user) = (bench.files, bench.user)
            let zeros = folder.appending(try #require(RemoteName(raw: Array("zeros".utf8))))
            let transfers: [(String, @Sendable (ContinuousClock.Instant) async throws -> UInt64)] = [
                ("forward-down", { await LiveLinkTraffic.pump(port: local, download: true, until: $0) }),
                ("forward-up", { await LiveLinkTraffic.pump(port: local, download: false, until: $0) }),
                ("sftp-down", { try await LiveLinkTraffic.download(zeros, files: files, until: $0) }),
                (
                    "sftp-up",
                    {
                        try await LiveFilesRoundTripTests.upload(
                            source, to: folder, files: files, user: user, until: $0)
                    }
                ),
            ]
            for (name, transfer) in transfers {
                for kind in [ConnectionKind.shared, .separate] {
                    bench.route.setUsesSeparate(kind == .separate)
                    #expect(try await bench.forwardPort(on: kind) == local, "the forward kept its Mac port")
                    let (phase, bytes) = try await Self.phase(
                        "\(name)-\(kind)", seconds: 30, screen, during: transfer)
                    if kind == .separate {
                        #expect(await bench.separate.connectionCount(for: bench.target) == 1)
                        // The forward's lease, and sftp's while it copies on the separate one.
                        #expect(
                            await bench.separate.leaseCount(for: bench.target)
                                == (name.hasPrefix("sftp") ? 2 : 1),
                            "\(phase.name) ran on the separate connection")
                    }
                    phases.append(phase)
                    rates.append(
                        "\(phase.name): transfer-mbit-per-s \(LiveFilesRoundTripTests.mbitPerSecond(bytes, phase))"
                    )
                }
            }
            let report = LiveLinkReport.text(
                phases, events: screen.screen.written.events,
                interruptions: screen.screen.interruptions.withLock { $0 })
            Attachment.record(
                report + "\n" + rates.joined(separator: "\n") + "\n", named: "live-link-\(label)-separate.txt"
            )
            #expect(screen.screen.end == nil, "the session ended: \(String(describing: screen.screen.end))")
        }
    }

    /// What `measuresTheSeparateConnection` sets up beside the screen: the separate connection
    /// and the route, a hold on the host's ports and a forward of the zero server, and a user of
    /// the host's files; `end()` ends what was started and removes the host's folder.
    final class SeparateLinkBench {
        let screen: LiveScreens.Screen
        let target: SSHTarget
        let directory: String
        /// Opened as the app opens it, marked as bulk traffic.
        let separate = HostConnections(open: SystemSSH.opener(marking: .bulk))
        let route: BulkRoute
        let registry: PortsRegistry
        /// Kept: it tells `files` of the route's changes.
        let filesRegistry: FilesRegistry
        let files: HostFiles
        let user: FilesUser
        let ledger = FileManager.default.temporaryDirectory.appending(path: "ledger-\(UUID()).json")
        private var hold: PortsHold?
        private var server: LiveLinkTraffic.ZeroServer?
        private var forward: (ports: HostPorts, id: ForwardID)?

        init(screen: LiveScreens.Screen, target: SSHTarget, directory: String) async {
            (self.screen, self.target, self.directory) = (screen, target, directory)
            route = BulkRoute(shared: screen.connections, separate: separate, usesSeparate: false)
            registry = PortsRegistry(route: route)
            filesRegistry = FilesRegistry(
                route: route, ledger: TemporaryLedger(store: FileLedgerStore(url: ledger)))
            files = filesRegistry.files(for: target)
            user = await files.join(asker: nil)
        }

        /// Starts the zero server and forwards its port, on the shared connection.
        func start() async throws {
            hold = await registry.hold(target, saved: [])
            let server = try await LiveLinkTraffic.startZeroServer(screen.connections, target)
            self.server = server
            let ports = try #require(await registry.ports(for: target))
            let destination = ForwardDestination.address(try #require(IPLiteral("127.0.0.1")))
            let id = try #require(
                await ports.forward(remote: server.port, destination: destination, localPort: nil))
            forward = (ports, id)
        }

        /// The forward's Mac port once it is active on `kind`'s connection, within 15 s.
        func forwardPort(on kind: ConnectionKind) async throws -> Int {
            let (ports, id) = try #require(forward)
            var found: Int?
            for _ in 0..<150 {
                if let entry = await ports.entries.first(where: { $0.id == id }), entry.connection == kind,
                    case .active(let local, _) = entry.state
                {
                    found = local
                    break
                }
                try await Task.sleep(for: .milliseconds(100))
            }
            return try #require(found, "the forward never became active on that connection")
        }

        func end() async {
            await hold?.end()
            await server?.end()
            await LiveFilesRoundTripTests.end(files, user, directory, screen.connections, target, ledger)
            await separate.closeAll()
        }
    }
#endif
