#if os(macOS)
    import GliffVideo
    import Testing

    @testable import GliffSession

    /// What the protocol observer hears of a Ping and its Pong, against `fake-server serve input`.
    extension SessionIntegrationTests {
        /// The Ping written and the Pong read each carry the Ping's `t`, so an observer pairs a
        /// Pong with its own Ping even when another went out meanwhile; no other frame has one.
        @Test func aPingAndItsPongCarryItsT() async throws {
            let observer = RecordingObserver()
            let transport = try #require(ObservedTransport(["input"]))
            let session = Session(
                transport: transport, configuration: SessionConfiguration(maxWidth: 4096, maxHeight: 4096),
                decoder: NullFrameDecoder(), observer: observer)
            let runner = Task { await session.run() }
            for await status in session.status {
                if case .streaming = status { break }
            }
            let t = try #require(await session.pingNow())
            #expect(await eventually { observer.events.contains { $0.type == "Pong" && $0.t == t } })
            let events = observer.events
            #expect(events.contains { $0.direction == .sent && $0.type == "Ping" && $0.t == t })
            #expect(events.allSatisfy { ($0.t != nil) == ($0.type == "Ping" || $0.type == "Pong") })
            await session.disconnect()
            await runner.value
            #expect(await transport.serverFailure == nil)
        }
    }
#endif
