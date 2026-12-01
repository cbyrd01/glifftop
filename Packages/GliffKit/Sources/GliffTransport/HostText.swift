/// The rule for text a host sends: what never shows as it came.
public enum HostText {
    /// What host text never shows: control and format characters (escape codes, bidi overrides,
    /// zero-width and tag characters), line and paragraph breaks.
    package static let hiddenCategories: Set<Unicode.GeneralCategory> = [
        .control, .format, .lineSeparator, .paragraphSeparator,
    ]

    /// Whether `scalar` is in `hiddenCategories`.
    public static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        // Printable ASCII, most of any host text, is never hidden.
        if (0x20...0x7E).contains(scalar.value) { return false }
        return hiddenCategories.contains(scalar.properties.generalCategory)
    }
}
