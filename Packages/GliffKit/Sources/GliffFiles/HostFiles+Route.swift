/// The route's setting changing: sftp moves to the connection it now picks.
///
/// - With no try running and no opening under way, the open session closes at once, and the
///   next request opens on the new choice.
/// - A running try finishes on its own session, which serves browsing meanwhile; it closes once
///   the try ends, before any next batch starts.
/// - An opening under way, with no try running, closes what it made and opens again for the
///   same waiters (`finishOpening`).
/// - A request closed under it fails as ended; `rerunning(for:_:)` runs one that may run twice
///   again.
extension HostFiles {
    /// The setting changed.
    public func routeChanged() async {
        reroutes = true
        guard running == nil, let old = reroute() else { return }
        await old.close()
    }

    /// `body` on the user's session, for a request that may run twice, such as a listing.
    public func rerunning<T: Sendable>(
        for user: FilesUser, _ body: @Sendable (SFTPSession) async throws(FilesError) -> T
    ) async throws(FilesError) -> T {
        let first = try await session(for: user)
        do {
            return try await body(first)
        } catch .ended where users[user.id] != nil && session !== first {
            // A change closed it under the request.
            return try await body(session(for: user))
        }
    }

    /// After a change, the session made before it, taken off for the caller to close; nil
    /// while an opening is under way, which keeps the change for later.
    func reroute() -> SFTPSession? {
        guard reroutes, opening == nil else { return nil }
        reroutes = false
        return takeSession()
    }
}
