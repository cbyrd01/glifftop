import GliffTransport
import Testing

/// GliffTransport's quoting rule, used from the package's other modules through a plain import.
struct ShellQuotingTests {
    @Test func shellQuotedReachesOtherModules() {
        #expect(SSHCommand.shellQuoted("it's") == "'it'\\''s'")
    }
}
