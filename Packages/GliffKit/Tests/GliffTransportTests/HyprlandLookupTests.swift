#if os(macOS)
    import Foundation
    import GliffTestSupport
    import Testing

    @testable import GliffTransport

    /// `HyprlandLookup.function`, run by /bin/sh against `FakeHyprland`: it exports the
    /// signature of an instance that answers, and otherwise says nothing and goes on.
    @Suite(.timeLimit(.minutes(1))) struct HyprlandLookupTests {
        /// The function, its call, then its status and the variable it leaves.
        private static let probe =
            HyprlandLookup.function
            + "; glifftop_find_hyprland; echo \"after=$? sig=${HYPRLAND_INSTANCE_SIGNATURE-unset}\""

        @Test func noRuntimeDirectoryFindsNothingQuietly() async throws {
            let host = try FakeHyprland(live: [])
            let result = try await host.run(Self.probe, runtimeDirectory: false)
            #expect(result.status == 0)
            #expect(result.text == "after=1 sig=unset\n")
        }

        @Test func noAnsweringInstanceFindsNothingQuietly() async throws {
            let host = try FakeHyprland(live: [])
            try host.instance("crashed")
            #expect(try await host.run(Self.probe).text == "after=1 sig=unset\n")
        }

        @Test func noHyprctlFindsNothingQuietly() async throws {
            let host = try FakeHyprland(live: [], hyprctl: false)
            try host.instance("a")
            #expect(try await host.run(Self.probe).text == "after=1 sig=unset\n")
        }

        /// A signature from a login file that no instance answers to is unset, not kept.
        @Test func aStaleSignatureIsUnset() async throws {
            let host = try FakeHyprland(live: [])
            try host.instance("stale")
            let result = try await host.run("export HYPRLAND_INSTANCE_SIGNATURE=stale; " + Self.probe)
            #expect(result.text == "after=1 sig=unset\n")
        }

        /// Without hyprctl nothing was checked, so a signature is left as it was.
        @Test func noHyprctlLeavesTheSignature() async throws {
            let host = try FakeHyprland(live: [], hyprctl: false)
            let result = try await host.run("export HYPRLAND_INSTANCE_SIGNATURE=kept; " + Self.probe)
            #expect(result.text == "after=1 sig=kept\n")
        }

        @Test func theNewestAnsweringInstanceIsExported() async throws {
            let host = try FakeHyprland(live: ["live"])
            try host.instance("live")
            try host.instance("crashed")
            let result = try await host.run(Self.probe + "; sh -c 'echo child=$HYPRLAND_INSTANCE_SIGNATURE'")
            #expect(result.text == "after=0 sig=live\nchild=live\n")
        }

        /// With `print`, the monitor list it read, once.
        @Test func printWritesTheListItRead() async throws {
            let host = try FakeHyprland(live: ["live"])
            try host.instance("live")
            let script = HyprlandLookup.function + "; glifftop_find_hyprland print"
            #expect(try await host.run(script).text == FakeHyprland.monitors + "\n")
        }

        @Test func theSessionsOwnSignatureComesFirst() async throws {
            let host = try FakeHyprland(live: ["mine", "newer"])
            try host.instance("mine")
            try host.instance("newer")
            #expect(try await host.run(Self.probe, signature: "mine").text == "after=0 sig=mine\n")
        }

        @Test func itKeepsThePersonsVariables() async throws {
            let host = try FakeHyprland(live: ["live"])
            try host.instance("live")
            let script =
                "dir=d; sig=s; out=o; " + Self.probe
                + "; echo \"$dir$sig$out\"; set | grep -c '^glifftop_[a-z_]*='"
            #expect(try await host.run(script).text == "after=0 sig=live\ndso\n0\n")
        }

        /// csh and tcsh refuse a newline inside single quotes, which `shellQuoted` adds.
        @Test func theFunctionIsOneLineWithoutQuotes() {
            #expect(!HyprlandLookup.function.contains("\n"))
            #expect(!HyprlandLookup.function.contains("'"))
        }
    }
#endif
