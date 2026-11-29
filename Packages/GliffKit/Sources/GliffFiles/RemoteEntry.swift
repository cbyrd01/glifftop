public import GliffSFTP

/// One item of a host folder, as its listing gave it.
public struct RemoteEntry: Equatable, Sendable {
    public let name: RemoteName
    /// The mode as the host sent it, type bits included; nil when it sent none.
    public let permissions: UInt32?
    /// From the permissions' `S_IFMT` bits; nil when the host sent no permissions.
    public var kind: SFTPFileType? { permissions.map(SFTPFileType.init(mode:)) }
    public let size: UInt64?
    /// Seconds since 1970.
    public let modified: UInt32?
    /// For a link: what it points to, from STAT; nil when not looked up or not found.
    public var linkTarget: SFTPFileType?

    /// What it is, a link by what it points to; a link not looked up, or leading nowhere, is a
    /// link, and one with no permissions unknown.
    public var shownKind: SFTPFileType {
        let own = kind ?? .unknown
        return own == .link ? linkTarget ?? .link : own
    }

    /// A device, FIFO or socket (a link's by its target): shown, never downloaded.
    public var isSpecial: Bool { [.fifo, .socket, .device].contains(shownKind) }

    /// A file or a folder (a link's by its target): what a download copies.
    public var canDownload: Bool { shownKind == .regular || shownKind == .directory }

    public init(name: RemoteName, attributes: SFTPAttributes) {
        self.name = name
        permissions = attributes.permissions
        size = attributes.size
        modified = attributes.times?.modification
    }
}
