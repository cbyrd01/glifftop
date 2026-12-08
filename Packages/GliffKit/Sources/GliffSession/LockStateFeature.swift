import GliffProtocol

/// gliff 0.5's `lock-state`: once the server echoes it, the host's Caps Lock follows the
/// Mac's and its Num Lock is on (a Mac keypad always types digits). This sends the state at
/// HelloAck; the app sends `InputMessage.locks` at each activation, which the session drops
/// for a server that didn't echo the feature.
public struct LockStateFeature: SessionFeature {
    private let capsLock: @Sendable () -> Bool

    /// `capsLock`: whether the Mac's Caps Lock is on now.
    public init(capsLock: @escaping @Sendable () -> Bool) {
        self.capsLock = capsLock
    }

    public var name: String { GliffProtocol.Feature.lockState }
    public var serverVariants: Set<Int64> { [] }

    public func activate(_ context: FeatureContext) async {
        await context.send(body: ClientMessage.locks(caps: capsLock(), num: true).encoded)
    }

    public func receive(variant: Int64, body: [UInt8], payload: [UInt8]) async {}
}
