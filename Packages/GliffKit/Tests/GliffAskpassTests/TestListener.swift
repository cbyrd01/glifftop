import Foundation
import GliffAskpass
import Synchronization

/// A Unix socket listener in a private temporary directory, for playing the app's side. Its
/// descriptor is closed only when the listener goes, so never while an accept holding it can
/// still run: closed earlier, a parallel test's new listener could take the number, and a late
/// accept would take that test's connection.
final class TestListener: Sendable {
    let path: String
    /// The listening socket, open as long as the listener exists.
    let descriptor: Int32
    private let directory: String
    private let stopped = Mutex(false)

    struct Failed: Error {}

    init() throws {
        directory = "/tmp/gat-\(UUID().uuidString.prefix(8))"
        try FileManager.default.createDirectory(
            atPath: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        path = directory + "/b"
        guard let socket = AskpassSocket.listening(at: path) else {
            try? FileManager.default.removeItem(atPath: directory)
            throw Failed()
        }
        descriptor = socket
    }

    deinit {
        Darwin.close(descriptor)
        try? FileManager.default.removeItem(atPath: directory)
    }

    /// The next connection, or nil once `stop` is called (checked every 20 ms).
    func accept() -> Int32? {
        while !stopped.withLock({ $0 }) {
            var waiting = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&waiting, 1, 20) > 0 else { continue }
            let client = Darwin.accept(descriptor, nil, nil)
            return client >= 0 ? client : nil
        }
        return nil
    }

    /// An accept waiting, or still to come, returns nil.
    func stop() { stopped.withLock { $0 = true } }

    static func read(_ socket: Int32, count: Int) -> [UInt8]? {
        var bytes = [UInt8](repeating: 0, count: count)
        return bytes.withUnsafeMutableBytes { AskpassSocket.read(socket, into: $0) } ? bytes : nil
    }

    static func write(_ socket: Int32, _ bytes: [UInt8]) {
        _ = bytes.withUnsafeBytes { AskpassSocket.write(socket, $0) }
    }
}
