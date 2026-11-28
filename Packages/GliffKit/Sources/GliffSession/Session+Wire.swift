import GliffProtocol
import os

/// Frames onto the writer, and what the protocol observer hears of the frames read.
extension Session {
    /// Sends a Ping now, whenever the last went (`SessionCore.pingNow`): its `t`, or nil unless
    /// streaming.
    func pingNow() -> UInt64? {
        guard case .send(let ping)? = core.pingNow(now: Self.now()), case .ping(let t) = ping else {
            return nil
        }
        liveness.pinged(at: Self.uptime())
        enqueue(ping)
        return t
    }

    func enqueue(_ message: ClientMessage) {
        // Recorded as written: the barrier matches each Pong to its Ping.
        var ping: UInt64?
        if case .ping(let t) = message, writer != nil {
            fences.pingSent(t: t)
            ping = t
        }
        send(body: message.encoded, type: SessionCore.name(of: message), t: ping)
    }

    /// `type` names the message for the observer (a feature's frames, by the feature), and `t`
    /// is a Ping's.
    func send(body: [UInt8], payload: [UInt8] = [], type: String, t: UInt64? = nil) {
        guard let writer else { return }
        do {
            writer.send(try Frame.encode(body: body, payload: payload), type: type, t: t)
        } catch {
            Self.log.error("not sent, over the frame limits: \(error)")
        }
    }

    /// A frame read and decoded: its type, its whole size (header included) and a Pong's `t`.
    func observed(_ frame: Frame, _ message: ServerMessage) {
        guard let observer else { return }
        let bytes = FrameHeader.size + frame.body.count + frame.payload.count
        var pong: UInt64?
        if case .pong(let t, _) = message { pong = t }
        observer.observed(
            ProtocolEvent(
                direction: .received, type: SessionCore.name(of: message), bytes: bytes, time: .now, t: pong))
    }
}
