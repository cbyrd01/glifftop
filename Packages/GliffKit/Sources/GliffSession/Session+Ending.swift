extension Session {
    /// How long a failed write leaves the reader to read the server's reason for closing
    /// (upstream's `LAST_NOTICE_WAIT`).
    static let lastNoticeWait = Duration.milliseconds(200)

    /// The core's `.awaitLastNotice`: the session ends as lost after `lastNoticeWait`, unless
    /// what the reader reads meanwhile ends it.
    func awaitLastNotice() {
        Task { [weak self] in
            try? await Task.sleep(for: Self.lastNoticeWait)
            await self?.lastNoticeMissed()
        }
    }

    private func lastNoticeMissed() async {
        await perform(core.lastNoticeMissed())
    }
}
