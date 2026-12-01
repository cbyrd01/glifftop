public import Foundation

/// Computes an approval's MAC with this Mac's key; the app's is HMAC-SHA256 over the key file's
/// bytes.
public protocol MacroSealer: Sendable {
    /// Whether there is a key. Without one nothing is approved, and Always Run acts as Run and
    /// says it can't remember.
    var canRemember: Bool { get }
    /// The MAC of `message`; nil with no key.
    func seal(_ message: [UInt8]) -> Data?
}

/// Always Run's record: a MAC, under this Mac's key, of what the approval covers. An approval
/// made for one machine, destination, moment or script never checks for another, and one
/// copied from another Mac never checks here. The name, the limit, `runs` and "Stop the
/// session" are not covered: they change how long, how often or whether an approved text runs.
public enum MacroApproval {
    static let tag = Array("glifftop-macro-approval-1".utf8)

    /// The tag, then each field as a 4-byte big-endian length and its bytes: the machine id's
    /// 16 bytes, the destination as stored, the moment's raw value, and the script's UTF-8.
    static func message(machineID: UUID, destination: String, moment: MacroMoment, script: String) -> [UInt8]
    {
        let id = withUnsafeBytes(of: machineID.uuid) { Array($0) }
        var message = tag
        for field in [id, Array(destination.utf8), Array(moment.rawValue.utf8), Array(script.utf8)] {
            withUnsafeBytes(of: UInt32(field.count).bigEndian) { message += $0 }
            message += field
        }
        return message
    }

    /// The approval Always Run stores for `macro`, or nil when its script can't run or there is
    /// no key.
    public static func approval(
        for macro: Macro, machineID: UUID, destination: String, sealer: some MacroSealer
    ) -> Data? {
        guard macro.canRun else { return nil }
        return sealer.seal(
            message(
                machineID: machineID, destination: destination, moment: macro.moment, script: macro.script))
    }

    /// Whether `macro`'s stored approval is this Mac's for its script, moment, machine and
    /// destination. Compared in constant time.
    public static func isApproved(
        _ macro: Macro, machineID: UUID, destination: String, sealer: some MacroSealer
    ) -> Bool {
        guard let stored = macro.approval,
            let expected = approval(
                for: macro, machineID: machineID, destination: destination, sealer: sealer)
        else { return false }
        return equalInConstantTime(stored, expected)
    }

    /// Whether `a` and `b` hold the same bytes, taking the same time wherever they differ.
    static func equalInConstantTime(_ a: Data, _ b: Data) -> Bool {
        guard a.count == b.count else { return false }
        var difference: UInt8 = 0
        for (x, y) in zip(a, b) { difference |= x ^ y }
        return difference == 0
    }
}
