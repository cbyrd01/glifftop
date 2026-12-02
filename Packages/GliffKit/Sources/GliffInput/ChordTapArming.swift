/// What Settings says of "Send ⌘Tab and ⌘Space to the host".
public enum SystemShortcutsStatus: Sendable, Equatable {
    /// The setting is off.
    case off
    /// On, but macOS's Accessibility permission isn't granted (or the tap couldn't be made).
    case needsAccessibility
    /// On and permitted, but another app has Secure Event Input on, which blinds the tap.
    case pausedSecureInput
    case active
}

/// When the system shortcuts' tap acts, from the facts the app gathers.
public enum ChordTapArming {
    public struct Facts: Sendable, Equatable {
        /// The setting is on.
        public var enabled: Bool
        /// Accessibility is granted, and macOS hasn't refused the tap since that was read.
        public var permitted: Bool
        public var appActive: Bool
        /// The key window has input captured.
        public var captured: Bool
        /// Asleep, the screens asleep, locked, or another user's session in front.
        public var away: Bool
        /// Some app has Secure Event Input on.
        public var secureInput: Bool

        public init(
            enabled: Bool, permitted: Bool, appActive: Bool, captured: Bool, away: Bool, secureInput: Bool
        ) {
            (self.enabled, self.permitted, self.appActive) = (enabled, permitted, appActive)
            (self.captured, self.away, self.secureInput) = (captured, away, secureInput)
        }
    }

    /// Every fact right: the tap may take chords.
    public static func armed(_ facts: Facts) -> Bool {
        facts.enabled && facts.permitted && facts.appActive && facts.captured && !facts.away
            && !facts.secureInput
    }

    /// The main thread keeps renewing the lease, and so asking again: armed, or held off by
    /// secure input alone, which ends without a notification.
    public static func renews(_ facts: Facts) -> Bool {
        var facts = facts
        facts.secureInput = false
        return armed(facts)
    }

    /// The setting's status line: the facts beyond the setting, the permission and secure input
    /// change only whether it acts now, not what it says.
    public static func status(_ facts: Facts) -> SystemShortcutsStatus {
        guard facts.enabled else { return .off }
        guard facts.permitted else { return .needsAccessibility }
        return facts.secureInput ? .pausedSecureInput : .active
    }
}

/// Where Integrated takes a chord, in global display coordinates (origin at the main display's
/// top-left, `y` growing down, as an event's location): the picture, less the windows attached
/// to the key window and the menu bar's strips, where the app's own routing would give a ⌘
/// chord to the Mac. `PointerPlace` is that routing's rule; the app builds the region from the
/// same facts, so the tap never takes a chord the window would hand to the Mac.
public struct TapRegion: Sendable, Equatable {
    public var picture: PictureRect
    public var excluded: [PictureRect]

    public init(picture: PictureRect, excluded: [PictureRect] = []) {
        (self.picture, self.excluded) = (picture, excluded)
    }

    /// Inside the picture and in none of the excluded rects, each half-open.
    public func contains(x: Double, y: Double) -> Bool {
        picture.contains(x: x, y: y) && !excluded.contains { $0.contains(x: x, y: y) }
    }
}

/// What the main thread publishes for the tap's thread: whether it is armed, the key window's
/// mode, and (Integrated) where it takes chords.
public struct ChordTapSnapshot: Sendable, Equatable {
    public var armed: Bool
    public var mode: CaptureMode
    /// nil without a picture: Integrated then takes nothing.
    public var region: TapRegion?

    public init(armed: Bool, mode: CaptureMode, region: TapRegion?) {
        (self.armed, self.mode, self.region) = (armed, mode, region)
    }

    public static let disarmed = ChordTapSnapshot(armed: false, mode: .integrated, region: nil)

    /// Whether a fresh chord key-down at this location may be taken: Capture anywhere,
    /// Integrated only in its region.
    public func takes(x: Double, y: Double) -> Bool {
        guard armed else { return false }
        switch mode {
        case .confined: return true
        case .integrated: return region?.contains(x: x, y: y) ?? false
        }
    }
}
