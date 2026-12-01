#if os(macOS)
    import Foundation

    /// A TCP connection to a numeric address, each read waiting at most 5 s.
    final class TCPClient {
        private let socket: Int32

        init?(host: String, port: Int) {
            var hints = addrinfo()
            hints.ai_flags = AI_NUMERICHOST
            hints.ai_socktype = SOCK_STREAM
            var found: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, String(port), &hints, &found) == 0, let info = found else { return nil }
            defer { freeaddrinfo(found) }
            socket = Darwin.socket(info.pointee.ai_family, SOCK_STREAM, 0)
            guard socket >= 0 else { return nil }
            var timeout = timeval(tv_sec: 5, tv_usec: 0)
            setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            guard connect(socket, info.pointee.ai_addr, info.pointee.ai_addrlen) == 0 else {
                Darwin.close(socket)
                return nil
            }
        }

        /// What arrives next, empty after 5 s or at the end.
        func read() -> [UInt8] {
            var buffer = [UInt8](repeating: 0, count: 256)
            let count = recv(socket, &buffer, buffer.count, 0)
            return count > 0 ? Array(buffer.prefix(count)) : []
        }

        func send(_ text: String) {
            let bytes = Array(text.utf8)
            _ = bytes.withUnsafeBytes { Darwin.send(socket, $0.baseAddress, $0.count, 0) }
        }

        func close() { Darwin.close(socket) }

        /// What a connection to `host` and `port` first reads, within 5 s; nil when it can't
        /// connect or reads nothing.
        static func firstBytes(host: String, port: Int) -> String? {
            guard let client = TCPClient(host: host, port: port) else { return nil }
            defer { client.close() }
            let read = client.read()
            return read.isEmpty ? nil : String(decoding: read, as: UTF8.self)
        }

        /// Whether an ssh server answers on `host` and `port`.
        static func servesSSH(host: String = "127.0.0.1", port: Int) -> Bool {
            firstBytes(host: host, port: port)?.hasPrefix("SSH-2.0-") == true
        }
    }
#endif
