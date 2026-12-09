import GliffProtocol
import Testing

@testable import GliffClipboard

/// Copies that cross: each of our offers says which of the host's offers the app had handled
/// (`seen_server`), so a gliff 0.5 server keeps its own copy over one made before ours reached
/// the Mac.
@Suite(.timeLimit(.minutes(1))) struct ClipboardSeenServerTests {
    private func lastSeen(_ wire: Wire) -> UInt32?? {
        guard case .offer(_, _, _, let seen)? = wire.messages.last else { return .none }
        return .some(seen)
    }

    /// Before any host offer handled, no claim: the Mac's copy at connect replaces the host's
    /// (`ClipboardPolicy`), as with an older server.
    @Test func theFirstOfferClaimsNothing() async {
        let (bridge, wire) = recordedBridge()
        await bridge.offer(LocalClipboardOffer(mimeTypes: [ClipboardMimes.text], token: 1))
        #expect(lastSeen(wire) == .some(nil))
    }

    /// The last host offer the app handled, an empty one included; one read off the wire but
    /// not yet handled isn't seen.
    @Test func anOfferCarriesWhatTheAppHandled() async {
        let (bridge, wire) = recordedBridge()
        await bridge.hostOfferSeen(1)
        await bridge.hostOfferSeen(3)
        await bridge.receive(.offer(serial: 4, mimeTypes: [ClipboardMimes.text], files: []), payload: [])
        await bridge.offer(LocalClipboardOffer(mimeTypes: [ClipboardMimes.text], token: 1))
        #expect(lastSeen(wire) == .some(3))
    }

    /// The empty offer at a withdrawal says it too: it mustn't clear a host copy it never saw.
    @Test func anEmptyOfferCarriesItToo() async throws {
        let (bridge, wire) = recordedBridge()
        await bridge.hostOfferSeen(2)
        await bridge.revoke(sendEmpty: true)
        let serial = try #require(wire.lastOfferSerial)
        #expect(wire.messages == [.offer(serial: serial, mimeTypes: [], files: [], seenServer: 2)])
    }
}
