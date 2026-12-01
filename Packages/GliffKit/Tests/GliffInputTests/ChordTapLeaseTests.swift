import Testing

@testable import GliffInput

/// The main thread's lease: the tap acts only while it is fresh.
@Suite struct ChordTapLeaseTests {
    /// Long enough for a short stall of the main thread, short enough that a hung Glifftop
    /// gives ⌘Tab back to the Mac within half a second.
    @Test func aLeaseLasts500ms() {
        var lease = ChordTapLease()
        lease.renew(at: .zero)
        #expect(lease.isFresh(at: .zero))
        #expect(lease.isFresh(at: .milliseconds(499)))
        #expect(!lease.isFresh(at: .milliseconds(500)))
    }

    /// The renewals come well inside the lease, so one late renewal doesn't let it lapse.
    @Test func renewalsComeWellInsideIt() {
        #expect(ChordTapLease.renewalInterval * 5 <= ChordTapLease.length)
    }

    @Test func renewingExtendsIt() {
        var lease = ChordTapLease()
        lease.renew(at: .zero)
        lease.renew(at: .milliseconds(100))
        #expect(lease.isFresh(at: .milliseconds(599)))
        #expect(!lease.isFresh(at: .milliseconds(600)))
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
