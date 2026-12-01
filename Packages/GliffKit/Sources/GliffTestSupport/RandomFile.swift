public import Foundation

/// Writes a new file of `mebibytes` MiB of random bytes at `url`, a fresh block for each MiB,
/// so a copy that drops, repeats or reorders a block is caught by its hash.
public func writeRandomFile(at url: URL, mebibytes: Int) throws {
    FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: nil)
    let handle = try FileHandle(forWritingTo: url)
    defer { try? handle.close() }
    var block = [UInt8](repeating: 0, count: 1 << 20)
    for _ in 0..<mebibytes {
        block.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, $0.count) }
        try handle.write(contentsOf: block)
    }
}
