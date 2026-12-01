import Foundation
import GliffMacros

/// The app's one macro log store and approval sealer, made once and shared by every window.
nonisolated enum MacroEnvironment {
    /// `~/Library/Logs/Glifftop/Macros`: one private log per machine.
    static let logs = MacroLogStore(
        folder: FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appending(path: "Logs/Glifftop/Macros", directoryHint: .isDirectory))

    /// This Mac's approvals, under the key in `~/Library/Application Support/Glifftop`. Made on
    /// first use, which reads (or makes) the key file: `prepare()` starts that off the main
    /// actor at launch, and a use before it is done makes it, or waits for it, on the caller's.
    static let sealer = MacroApprovalSealer(
        keyFile: MacroApprovalKeyFile(
            folder: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appending(path: "Glifftop", directoryHint: .isDirectory)))

    /// At launch (each window's first appearance; the work is done once): the sealer's key
    /// read, and every log trimmed, away from the main actor.
    static func prepare() { _ = preparation }

    /// At quit: once every log write asked for is done.
    static func flush() async { await logs.flush() }

    private static let preparation = Task.detached(priority: .userInitiated) {
        _ = sealer
        logs.trimAll()
    }
}
