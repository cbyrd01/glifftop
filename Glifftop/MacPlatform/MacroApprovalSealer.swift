import CryptoKit
import Foundation
import GliffMacros
import os

/// HMAC-SHA256 of an approval's message under this Mac's key (`MacroApprovalKeyFile`), read
/// once when the sealer is made and kept in memory. With the key unusable, it seals nothing,
/// so every macro asks and Always Run can't remember.
nonisolated struct MacroApprovalSealer: MacroSealer {
    private static let logger = Logger(subsystem: "io.github.cbyrd01.Glifftop", category: "macros")

    private let key: SymmetricKey?

    init(keyFile: MacroApprovalKeyFile) {
        do {
            key = SymmetricKey(data: try keyFile.key())
        } catch {
            Self.logger.error(
                "The macro approval key is unusable: \(String(describing: error), privacy: .public)")
            key = nil
        }
    }

    var canRemember: Bool { key != nil }

    func seal(_ message: [UInt8]) -> Data? {
        key.map { Data(HMAC<SHA256>.authenticationCode(for: message, using: $0)) }
    }
}
