/// What a Hyprland output's name says about it.
public enum OutputName {
    /// A gliff-server virtual screen, any session's: `gliff-<n>`, the lowest number free
    /// (upstream `session.rs`, 0.5.0), or the server's process id (0.4.3).
    public static func isVirtualScreen(_ name: String) -> Bool {
        let prefix = "gliff-"
        guard name.hasPrefix(prefix) else { return false }
        let number = name.dropFirst(prefix.count)
        return !number.isEmpty && number.allSatisfy { ("0"..."9").contains($0) }
    }
}
