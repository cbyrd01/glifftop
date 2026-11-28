#if os(macOS)
    import Foundation
    import GliffSession

    /// `LiveLinkTests`' numbers, from the frames the session wrote and read.
    enum LiveLinkReport {
        struct Phase {
            let name: String
            let start, end: ContinuousClock.Instant
            /// The stream in force at the phase's end.
            let stream: String
        }

        /// A delay: a Pong's round trip (when it was read, and how long after its Ping), or a
        /// FrameAck's (when its frame was read, and how long the ack took).
        struct Delay {
            let at: ContinuousClock.Instant
            let milliseconds: Double
        }

        static func milliseconds(_ duration: Duration) -> Double { duration / .milliseconds(1) }

        /// Each Pong's round trip from its own Ping, paired by `t`: the session's Pings count as
        /// the test's do, and a Ping whose Pong the server coalesced into a newer one has none.
        static func roundTrips(_ events: [ProtocolEvent]) -> [Delay] {
            var sent: [UInt64: ContinuousClock.Instant] = [:]
            var trips: [Delay] = []
            for event in events {
                guard let t = event.t else { continue }
                if event.direction == .sent, event.type == "Ping" { sent[t] = event.time }
                if event.direction == .received, event.type == "Pong", let ping = sent.removeValue(forKey: t)
                {
                    trips.append(Delay(at: event.time, milliseconds: milliseconds(event.time - ping)))
                }
            }
            return trips
        }

        /// From each VideoFrame read to its FrameAck written (acks go in order, one per frame).
        static func ackDelays(_ events: [ProtocolEvent]) -> [Delay] {
            var frames: [ContinuousClock.Instant] = []
            var delays: [Delay] = []
            for event in events {
                if event.direction == .received, event.type == "VideoFrame" { frames.append(event.time) }
                if event.direction == .sent, event.type == "FrameAck", !frames.isEmpty {
                    let frame = frames.removeFirst()
                    delays.append(Delay(at: frame, milliseconds: milliseconds(event.time - frame)))
                }
            }
            return delays
        }

        static func spread(_ values: [Double]) -> String {
            guard !values.isEmpty else { return "none" }
            let sorted = values.sorted()
            func at(_ fraction: Double) -> Double {
                sorted[min(sorted.count - 1, Int(Double(sorted.count) * fraction))]
            }
            return String(
                format: "n %d, min %.0f, median %.0f, p90 %.0f, max %.0f", sorted.count, sorted[0], at(0.5),
                at(0.9), sorted[sorted.count - 1])
        }

        static func text(
            _ phases: [Phase], events: [ProtocolEvent], interruptions: [ContinuousClock.Instant]
        ) -> String {
            let trips = roundTrips(events)
            let acks = ackDelays(events)
            var lines: [String] = []
            for phase in phases {
                let inside = { (time: ContinuousClock.Instant) in time >= phase.start && time < phase.end }
                let seconds = milliseconds(phase.end - phase.start) / 1000
                let frames = events.filter {
                    $0.direction == .received && $0.type == "VideoFrame" && inside($0.time)
                }
                let phaseTrips = trips.filter { inside($0.at) }
                let configs = events.count {
                    $0.direction == .received && $0.type == "StreamConfig" && inside($0.time)
                }
                let bytes = frames.reduce(0) { $0 + $1.bytes }
                lines.append("link: == \(phase.name) (\(Int(seconds.rounded())) s), ends at \(phase.stream)")
                lines.append(
                    String(
                        format:
                            "link: frames %d (%.1f fps), %.2f Mbit/s, stream configs %d, interruptions %d",
                        frames.count, Double(frames.count) / seconds, Double(bytes) * 8 / seconds / 1_000_000,
                        configs, interruptions.count(where: inside)))
                lines.append("link: frame KB \(spread(frames.map { Double($0.bytes) / 1024 }))")
                lines.append("link: ping ms \(spread(phaseTrips.map(\.milliseconds)))")
                lines.append("link: ack ms \(spread(acks.filter { inside($0.at) }.map(\.milliseconds)))")
                lines.append("link: per second: frames, KB, worst ping ms")
                var second = phase.start
                var row: [String] = []
                while second < phase.end {
                    let next = second + .seconds(1)
                    let within = { (time: ContinuousClock.Instant) in time >= second && time < next }
                    let these = frames.filter { within($0.time) }
                    let worst = phaseTrips.filter { within($0.at) }.map(\.milliseconds).max()
                    row.append(
                        "\(these.count)/\(these.reduce(0) { $0 + $1.bytes } / 1024)/\(worst.map { String(Int($0)) } ?? "-")"
                    )
                    if row.count == 10 {
                        lines.append("link:   " + row.joined(separator: " "))
                        row = []
                    }
                    second = next
                }
                if !row.isEmpty { lines.append("link:   " + row.joined(separator: " ")) }
            }
            return lines.joined(separator: "\n")
        }
    }
#endif
