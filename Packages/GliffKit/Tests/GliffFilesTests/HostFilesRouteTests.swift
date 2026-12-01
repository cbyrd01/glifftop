#if os(macOS)
    import Foundation
    import GliffTestSupport
    import GliffTransport
    import Synchronization
    import Testing

    @testable import GliffFiles

    /// A change of the route's setting: an idle session closes and the next request opens on the
    /// new choice; a running try keeps its session, and the next batch opens anew.
    @Suite struct HostFilesRouteTests {
        let source: TemporaryFolder
        let destination: TemporaryFolder
        let handedOut = HandedOut()
        let transport: PeerTransport

        init() throws {
            (source, destination) = (try TemporaryFolder(), try TemporaryFolder())
            transport = .systemSFTP(handedOut)
        }

        var target: RemotePath {
            RemotePath(absolute: Array(destination.url.path(percentEncoded: false).utf8)) ?? .root
        }

        func hostFiles() -> HostFiles {
            .testing(files: transport, home: destination.url.path(percentEncoded: false))
        }

        /// A 4 MiB upload, stalled on the first connection after 1 MiB.
        func stalledUpload(_ files: HostFiles) async throws -> TransferBatch {
            let file = try source.file("big.bin")
            try Data(count: 4 << 20).write(to: file)
            let batch = await files.enqueue(.upload([file], to: target, clash: .keepBoth), asker: nil)
            #expect(await eventually { batch.progress.counts.bytesDone > 0 })
            return batch
        }

        var first: SeverableConnection? { handedOut.list.withLock { $0.first } }

        func removeFolders() {
            source.remove()
            destination.remove()
        }

        @Test func aChangeClosesAnIdleSession() async throws {
            defer { removeFolders() }
            let files = hostFiles()
            let user = await files.join(asker: nil)
            let session = try await files.session(for: user)
            #expect(transport.connects == 1)
            await files.routeChanged()
            #expect(await session.isEnded)
            let next = try await files.session(for: user)
            #expect(next !== session)
            #expect(transport.connects == 2)
            await files.leave(user)
        }

        @Test func theNextBatchOpensAnew() async throws {
            defer { removeFolders() }
            let files = hostFiles()
            let batch = try await stalledUpload(files)
            await files.routeChanged()
            let browsing = await files.join(asker: nil)
            first?.release()
            #expect(await eventually { batch.progress.counts.state == .finished })
            let file = try source.file("small.txt", "small")
            let next = await files.enqueue(.upload([file], to: target, clash: .keepBoth), asker: nil)
            #expect(await eventually { next.progress.counts.state == .finished })
            #expect(transport.connects == 2)
            await files.leave(browsing)
        }

        @Test func browsingDuringATransferStaysOnItsSession() async throws {
            defer { removeFolders() }
            let files = hostFiles()
            let batch = try await stalledUpload(files)
            let running = try #require(await files.session)
            await files.routeChanged()
            let user = await files.join(asker: nil)
            #expect(try await files.session(for: user) === running)
            first?.release()
            #expect(await eventually { batch.progress.counts.state == .finished })
            #expect(transport.connects == 1)
            await files.leave(user)
        }

        @Test func theRegistryPassesAChangeToEachHost() async throws {
            defer { removeFolders() }
            let opener: HostConnections.Open = { _, _ throws(TransportError) in throw .cancelled }
            let route = BulkRoute(
                shared: HostConnections(open: opener, clock: ManualClock()),
                separate: HostConnections(open: opener, clock: ManualClock()))
            let registry = FilesRegistry { _ in
                HostFiles.testing(files: PeerTransport { UploadPeer().connection })
            }
            registry.follow(route)
            var sessions: [SFTPSession] = []
            for host in ["omarchy", "other"] {
                let files = registry.files(for: try SSHTarget(host))
                sessions.append(try await files.session(for: await files.join(asker: nil)))
            }
            route.setUsesSeparate(false)
            for session in sessions { #expect(await eventually { await session.isEnded }) }
        }

        /// The waiters of an opening under way at a change get a session opened after it.
        @Test func aChangeWhileOpeningOpensAgainForTheWaiters() async throws {
            let (held, release) = AsyncStream<Void>.makeStream()
            let transport = PeerTransport(numbered: { number async throws(TransportError) in
                if number == 1 { for await _ in held { break } }
                return UploadPeer().connection
            })
            let files = HostFiles.testing(files: transport)
            let user = await files.join(asker: nil)
            let waiting = Task { try await files.session(for: user) }
            #expect(await eventually { transport.connects == 1 })
            await files.routeChanged()
            release.yield()
            let session = try await waiting.value
            #expect(transport.connects == 2)
            #expect(await !session.isEnded)
            #expect(await !files.reroutes)
            await files.leave(user)
        }

        /// A request the change cut short runs again on a session opened after it.
        @Test func aListingTheChangeCutShortRunsAgain() async throws {
            defer { removeFolders() }
            let files = hostFiles()
            let user = await files.join(asker: nil)
            let first = try await files.session(for: user)
            let folder = target
            let listing = try await files.rerunning(for: user) { session async throws(FilesError) in
                if session === first { await files.routeChanged() }
                return try await RemoteListing.read(folder, on: session)
            }
            #expect(listing.folder == folder)
            #expect(transport.connects == 2)
            await files.leave(user)
        }

        /// A request that mustn't run twice, such as a rename, keeps its session through a
        /// change, which closes it once the request ends.
        @Test func aRequestRunOnceKeepsItsSessionThroughAChange() async throws {
            defer { removeFolders() }
            let files = hostFiles()
            let user = await files.join(asker: nil)
            let first = try await files.session(for: user)
            let folder = target
            let listing = try await files.once(for: user) { session async throws(FilesError) in
                await files.routeChanged()
                return try await RemoteListing.read(folder, on: session)
            }
            #expect(listing.folder == folder)
            #expect(await first.isEnded)
            #expect(try await files.session(for: user) !== first)
            #expect(transport.connects == 2)
            await files.leave(user)
        }

        /// A request ended by the last user leaving fails as ended, not run again.
        @Test func aRequestEndedByLeavingIsNotRunAgain() async throws {
            defer { removeFolders() }
            let files = hostFiles()
            let user = await files.join(asker: nil)
            let folder = target
            await #expect(throws: FilesError.ended) {
                try await files.rerunning(for: user) { session async throws(FilesError) in
                    await files.leave(user)
                    return try await RemoteListing.read(folder, on: session)
                }
            }
            #expect(transport.connects == 1)
        }

        /// A session reopened after a change, once the old one was lost, is on the new choice: the
        /// try's end leaves it open.
        @Test func aReopenAfterTheChangeIsKept() async throws {
            defer { removeFolders() }
            let files = hostFiles()
            let batch = try await stalledUpload(files)
            await files.routeChanged()
            await first?.sever()
            let browsing = await files.join(asker: nil)
            let reopened = try await files.session(for: browsing)
            #expect(await eventually { batch.progress.counts.state == .failed(.connectionLost) })
            #expect(await !reopened.isEnded)
            #expect(await !files.reroutes)
            await files.leave(browsing)
        }

        /// The last try's end closes the session made before a change, though browsing holds it.
        @Test func theLastTrysEndClosesItsSession() async throws {
            defer { removeFolders() }
            let files = hostFiles()
            let batch = try await stalledUpload(files)
            let running = try #require(await files.session)
            await files.routeChanged()
            let browsing = await files.join(asker: nil)
            first?.release()
            #expect(await eventually { batch.progress.counts.state == .finished })
            #expect(await eventually { await running.isEnded })
            #expect(transport.connects == 1)
            await files.leave(browsing)
        }
    }
#endif
