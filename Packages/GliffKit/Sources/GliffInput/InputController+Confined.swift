/// The confined pointer (Capture mode, once the pointer entered the picture): the Mac's
/// deltas move a `VirtualPointer` on the host, which follows the host's own warps; clicks and
/// scrolls land where it is. It ends when confinement does.
extension InputController {
    /// How long a new picture's reports wait for it to be drawn: one of the same geometry (a
    /// new codec) never shows as a change.
    public static let newPictureLimit: Duration = .milliseconds(500)

    /// Starts the virtual pointer at (x, y) logical, where the Mac pointer entered, at `time`
    /// (the clock `pointerMoved` and `hostPointer` use). The absolute motions sent just before
    /// count as its own, so their late echoes are no warps. `hostHiddenAt`: the host's last
    /// report hid its pointer there (logical), so it starts hidden, and that place
    /// re-sent on showing is no warp. `newPicture`: the host's last report announced a new
    /// picture, so its next reports wait for it (`hostPictureChanged`). Only while confined, and
    /// only once: an entry reported again keeps it where it is.
    public mutating func confine(
        x: Double, y: Double, hostHiddenAt hidden: (x: Double, y: Double)? = nil,
        newPicture: Bool = false, geometry: PictureGeometry, at time: Duration
    ) {
        guard isConfined, virtual == nil, x.isFinite, y.isFinite, let size = geometry.logicalSize else {
            return
        }
        let hiddenAt = hidden.map {
            FocusTarget.clamped(x: $0.x, y: $0.y, geometry: geometry) ?? (x, y)
        }
        virtual = VirtualPointer(
            x: x, y: y, hiddenAt: hiddenAt, width: size.width, height: size.height, sent: recentMotions,
            at: time)
        recentMotions = []
        virtualGeometry = geometry
        pendingPicture = nil
        if newPicture { pendingPicture = (geometry, time, nil) }
        unconfinedAt = nil
    }

    /// Ends the virtual pointer, keeping its place in `unconfinedAt`.
    public mutating func unconfine() {
        guard let virtual else { return }
        unconfinedAt = (virtual.x, virtual.y)
        self.virtual = nil
        virtualGeometry = nil
        pendingPicture = nil
    }

    /// The virtual pointer's position and whether the host shows a pointer; nil unless confined.
    public var confinedPointer: (x: Double, y: Double, visible: Bool)? {
        virtual.map { ($0.x, $0.y, $0.visible) }
    }

    /// A logical delta from the Mac's pointer. Not confined: not consumed, nothing sent. One
    /// that isn't a number is dropped. During the click that took input back, it moves the
    /// virtual pointer but sends nothing: that click's up moves the remote pointer there.
    public mutating func pointerMoved(dx: Double, dy: Double, at time: Duration) -> InputResult {
        guard var pointer = virtual else { return InputResult() }
        guard dx.isFinite, dy.isFinite else { return InputResult(consumed: true) }
        let sent = pointer.move(dx: dx, dy: dy, at: time)
        virtual = pointer
        guard recapturingButton == nil else { return InputResult(consumed: true) }
        return InputResult(consumed: true, messages: move(sent.x, sent.y))
    }

    /// The host announced a new picture (a StreamConfig with a new size or codec): its reports
    /// are of that picture, and clamped to its size, so they wait until it is drawn.
    mutating func hostPictureChanged(at time: Duration) {
        guard virtual != nil, let virtualGeometry else { return }
        pendingPicture = (virtualGeometry, time, nil)
    }

    /// One tick of the host's reports (logical; nil: a new picture), in order,
    /// then the picture drawn now (`pictureDrawn`). Returns whether the virtual pointer followed
    /// a warp.
    public mutating func followHost(
        _ reports: [(x: Double, y: Double, visible: Bool)?], drawn geometry: PictureGeometry,
        at time: Duration
    ) -> Bool {
        var warped = false
        for report in reports {
            guard let report else {
                hostPictureChanged(at: time)
                continue
            }
            let followed = hostPointer(
                x: report.x, y: report.y, visible: report.visible, geometry: geometry,
                at: time)
            warped = warped || followed
        }
        return pictureDrawn(geometry, at: time) || warped
    }

    /// The picture drawn now, each tick: a new picture's wait ends once it is drawn, or at
    /// `newPictureLimit`, and the virtual pointer follows the report it skipped (the host may
    /// send no other). Otherwise as `resizeConfined`. Returns whether it followed one (a warp).
    mutating func pictureDrawn(_ geometry: PictureGeometry, at time: Duration) -> Bool {
        guard let pending = pendingPicture,
            geometry != pending.geometry || time - pending.at >= Self.newPictureLimit
        else {
            resizeConfined(geometry)
            return false
        }
        pendingPicture = nil
        resizeConfined(geometry)
        guard let skipped = pending.skipped else { return false }
        return hostPointer(
            x: skipped.x, y: skipped.y, visible: skipped.visible, geometry: geometry, at: time)
    }

    /// The host's pointer from a CursorPos (logical, clamped to the picture the virtual pointer
    /// follows; `geometry` is the picture drawn). After `hostPictureChanged`, a report is
    /// skipped (the last one kept for `pictureDrawn`) until the picture drawn changes, or for
    /// `newPictureLimit`, and then the virtual pointer follows the new picture. Returns whether
    /// the virtual pointer followed it (a warp); the host is already there, so nothing is sent.
    mutating func hostPointer(
        x: Double, y: Double, visible: Bool, geometry: PictureGeometry, at time: Duration
    ) -> Bool {
        guard virtual != nil, var stream = virtualGeometry else { return false }
        if let pending = pendingPicture {
            guard geometry != pending.geometry || time - pending.at >= Self.newPictureLimit else {
                pendingPicture?.skipped = (x, y, visible)
                return false
            }
            pendingPicture = nil
            resizeConfined(geometry)
            stream = geometry
        }
        guard var pointer = virtual,
            let at = FocusTarget.clamped(x: x, y: y, geometry: stream)
        else { return false }
        let adopted = pointer.hostReported(x: at.x, y: at.y, visible: visible, at: time)
        virtual = pointer
        if adopted { remoteAt = (pointer.x, pointer.y) }
        return adopted
    }

    /// A new picture (the same one again changes nothing): the virtual pointer keeps its
    /// logical point, inside it. A mirror fitted into a new stream size keeps its logical size
    /// (the scale carries the shrink), so the pointer stays on the same host point.
    public mutating func resizeConfined(_ geometry: PictureGeometry) {
        guard virtual != nil, geometry != virtualGeometry, let size = geometry.logicalSize else { return }
        virtual?.resize(width: size.width, height: size.height)
        virtualGeometry = geometry
    }
}
