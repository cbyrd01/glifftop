/// A Files window's way through its host's folders: the folder shown, Back and Forward as a
/// browser keeps them, and the last five folders shown, newest first.
public struct FolderHistory: Equatable, Sendable {
    public static let recentCount = 5

    /// The folder shown; nil before the first.
    public private(set) var current: RemotePath?
    public private(set) var back: [RemotePath] = []
    public private(set) var forward: [RemotePath] = []
    public private(set) var recent: [RemotePath] = []

    public init() {}

    /// Shows `path`: the folder shown before it goes on Back, and Forward is cleared, unless it
    /// is `path` itself.
    public mutating func go(to path: RemotePath) {
        if let current, current != path {
            back.append(current)
            forward = []
        }
        show(path)
    }

    /// The folder Back shows, now shown; nil with nothing on Back.
    public mutating func goBack() -> RemotePath? {
        guard let previous = back.popLast() else { return nil }
        if let current { forward.append(current) }
        show(previous)
        return previous
    }

    /// The folder Forward shows, now shown; nil with nothing on Forward.
    public mutating func goForward() -> RemotePath? {
        guard let next = forward.popLast() else { return nil }
        if let current { back.append(current) }
        show(next)
        return next
    }

    /// The enclosing folder, now shown as `go(to:)` shows it; nil at `/` or before the first.
    public mutating func goUp() -> RemotePath? {
        guard let current, current != .root else { return nil }
        go(to: current.parent)
        return current.parent
    }

    private mutating func show(_ path: RemotePath) {
        current = path
        recent.removeAll { $0 == path }
        recent.insert(path, at: 0)
        recent = Array(recent.prefix(Self.recentCount))
    }
}
