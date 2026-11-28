#if os(macOS)
    import GliffSession
    import Testing

    /// The link measurement's pairing of Pongs with Pings (by `t`) and of FrameAcks with VideoFrames,
    /// from recorded events alone (no host).
    struct LiveLinkReportTests {
        let start = ContinuousClock.now

        func event(
            _ direction: ProtocolEvent.Direction, _ type: String, at ms: Int, t: UInt64? = nil
        ) -> ProtocolEvent {
            ProtocolEvent(direction: direction, type: type, bytes: 10, time: start + .milliseconds(ms), t: t)
        }

        @Test func aPongAnsweringItsPingIsItsRoundTrip() {
            let trips = LiveLinkReport.roundTrips([
                event(.sent, "Ping", at: 0, t: 1), event(.received, "VideoFrame", at: 20),
                event(.received, "Pong", at: 45, t: 1),
            ])
            #expect(trips.map(\.milliseconds) == [45])
            #expect(trips.map(\.at) == [start + .milliseconds(45)])
        }

        @Test func eachPongIsPairedWithItsOwnPingByT() {
            // The session's own Ping goes out while the test's is unanswered; the test's next
            // Ping follows the first Pong: each Pong is its own Ping's, whatever the order.
            let trips = LiveLinkReport.roundTrips([
                event(.sent, "Ping", at: 0, t: 1), event(.sent, "Ping", at: 2000, t: 2),
                event(.received, "Pong", at: 2500, t: 1), event(.sent, "Ping", at: 2525, t: 3),
                event(.received, "Pong", at: 2600, t: 2), event(.received, "Pong", at: 2700, t: 3),
            ])
            #expect(trips.map(\.milliseconds) == [2500, 600, 175])
        }

        @Test func aPingWhosePongWasCoalescedHasNoRoundTrip() {
            // The server may drop a queued Pong when a newer one is queued.
            let trips = LiveLinkReport.roundTrips([
                event(.sent, "Ping", at: 0, t: 1), event(.sent, "Ping", at: 100, t: 2),
                event(.received, "Pong", at: 300, t: 2),
            ])
            #expect(trips.map(\.milliseconds) == [200])
        }

        @Test func aPongWithNoPingIsNoRoundTrip() {
            let trips = LiveLinkReport.roundTrips([
                event(.received, "Pong", at: 10, t: 9), event(.sent, "Ping", at: 20, t: 10),
                event(.received, "Pong", at: 70, t: 10),
            ])
            #expect(trips.map(\.milliseconds) == [50])
        }

        @Test func eachFrameAckAnswersTheOldestFrameNotYetAcked() {
            let delays = LiveLinkReport.ackDelays([
                event(.received, "VideoFrame", at: 0), event(.received, "VideoFrame", at: 5),
                event(.sent, "FrameAck", at: 7), event(.sent, "FrameAck", at: 9),
                event(.sent, "FrameAck", at: 12),
            ])
            #expect(delays.map(\.milliseconds) == [7, 4])
            #expect(delays.map(\.at) == [start, start + .milliseconds(5)])
        }
    }
#endif
