import Testing

@testable import GliffInput

/// The main thread's lease: the tap acts only while it is fresh.
@Suite struct ChordTapLeaseTests {
    @Test func aLeaseLasts150ms() {
        var lease = ChordTapLease()
        lease.renew(at: .zero)
        #expect(lease.isFresh(at: .zero))
        #expect(lease.isFresh(at: .milliseconds(149)))
        #expect(!lease.isFresh(at: .milliseconds(150)))
    }

    @Test func renewingExtendsIt() {
        var lease = ChordTapLease()
        lease.renew(at: .zero)
        lease.renew(at: .milliseconds(100))
        #expect(lease.isFresh(at: .milliseconds(249)))
        #expect(!lease.isFresh(at: .milliseconds(250)))
    }

    @Test func neverRenewedIsStale() {
        #expect(!ChordTapLease().isFresh(at: .zero))
    }

    @Test func endedIsStale() {
        var lease = ChordTapLease()
        lease.renew(at: .zero)
        lease.end()
        #expect(!lease.isFresh(at: .milliseconds(1)))
    }
}
