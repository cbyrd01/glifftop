#if os(macOS)
    import Foundation

    /// With `GLIFFTOP_LIVE_SERVER_LOG=NAME` (letters, digits, `-`), the gliff-server of each
    /// session `LiveFocusScreen` starts (those on the live check's screens, and the link
    /// measurement's) writes its debug log to `$XDG_RUNTIME_DIR/NAME.log` on the host
    /// (`/run/user/UID` when that is unset), appended and left there to read; without it, the
    /// command is unchanged.
    enum LiveServerLog {
        static let name = ProcessInfo.processInfo.environment["GLIFFTOP_LIVE_SERVER_LOG"].flatMap {
            $0.wholeMatch(of: /[A-Za-z0-9-]+/) != nil ? $0 : nil
        }

        static func wrapped(_ command: String) -> String {
            guard let name else { return command }
            return #"RUST_LOG=gliff_server=debug "# + command
                + #" 2>>"${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/"# + name + #".log""#
        }
    }
#endif
