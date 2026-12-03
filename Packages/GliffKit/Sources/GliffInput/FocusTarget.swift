/// Where a window's activation puts the remote pointer, in the remote's logical coordinates,
/// so the host's focus (which follows the pointer) lands on what the person sees.
public enum FocusTarget {
    /// The Mac pointer (already mapped by `PointerMapper`) when it is over the uncovered
    /// picture, else the remote cursor's last position (hidden or not: a cursor hidden while
    /// typing is still where the focus is), else the picture's centre.
    /// nil before there is a picture: nowhere to send the pointer.
    public static func target(
        macPointer: (x: Double, y: Double)?, cursor: (x: Double, y: Double)?,
        geometry: PictureGeometry
    ) -> (x: Double, y: Double)? {
        if let macPointer { return macPointer }
        if let cursor { return clamped(x: cursor.x, y: cursor.y, geometry: geometry) }
        guard let size = geometry.logicalSize else { return nil }
        return (size.width / 2, size.height / 2)
    }

    /// The host's pointer (a CursorPos: output-local logical coordinates, `hyprctl cursorpos`
    /// less the monitor's position, on a virtual screen and a mirror alike, whatever the scale
    /// or the stream's size) clamped to the picture's logical size. nil for a picture
    /// with no size, or a point that isn't a number.
    public static func clamped(x: Double, y: Double, geometry: PictureGeometry) -> (x: Double, y: Double)? {
        guard x.isFinite, y.isFinite, let size = geometry.logicalSize else { return nil }
        return (min(max(x, 0), size.width), min(max(y, 0), size.height))
    }
}
