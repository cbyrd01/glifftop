#if os(macOS)
    import Foundation
    import GliffTransport

    @testable import GliffFiles

    /// Runs `body` on a session with the system's own `sftp-server`, closing it on every path so
    /// none outlives the test.
    @discardableResult
    func onSystemSFTPServer<T>(_ body: (SFTPSession) async throws -> T) async throws -> T {
        let connection = try await ProcessTransport(
            executable: URL(filePath: "/usr/libexec/sftp-server"), arguments: []
        ).connect()
        let session = try await SFTPSession.start(over: connection)
        do {
            let result = try await body(session)
            await session.close()
            return result
        } catch {
            await session.close()
            throw error
        }
    }
#endif
