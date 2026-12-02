import AppKit
import GliffInput

/// What the system shortcuts' tap depends on outside the key window's capture: where
/// Integrated takes chords, the permission, and sleep and the screen lock.
extension SystemShortcuts {
    /// The key window's picture in global display coordinates, less the windows attached to the
    /// key window (the Connection Info popover) and the menu bar's strips: where its key monitor
    /// would send a ⌘ chord to the host (`ChromeProbe`). The strips are left out even with the
    /// menu bar hidden, where `ChromeProbe` takes the strip as the picture until the bar is
    /// revealed: the snapshot can't follow the reveal, and a chord there stays the Mac's rather
    /// than being re-posted and lost. nil without a video view in the window.
    func region(for capture: CaptureController) -> TapRegion? {
        guard let window = capture.window, let videoView = capture.videoView, videoView.window === window,
            let frame = videoView.frameOnScreen
        else { return nil }
        let attached = NSApp.windows.filter { $0.isVisible && $0.isAttached(to: window) }.map(\.frame)
        return TapRegion(
            picture: Self.pictureRect(frame),
            excluded: (attached + ChromeProbe.menuBarStrips()).map(Self.pictureRect))
    }

    private static func pictureRect(_ rect: NSRect) -> PictureRect {
        let global = ScreenCoordinates.global(fromAppKit: rect)
        return PictureRect(x: global.minX, y: global.minY, width: global.width, height: global.height)
    }

    /// The app's activation (the permission read again: it may have changed in System Settings
    /// meanwhile), sleep, the screen lock and another user's session, for the app's life. A
    /// return missed can't hold the tap off for good: the system's wake ends sleep too, and the
    /// app becoming active (which none of them allows) ends every cause.
    func observe() {
        let app = NotificationCenter.default
        observe(app, NSApplication.didBecomeActiveNotification) {
            $0.awayCauses.removeAll()
            $0.recheck()
        }
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification) {
            $0.awayCauses.remove(.asleep)
            $0.refresh()
        }
        observe(app, NSApplication.didResignActiveNotification) { $0.refresh() }
        for (center, name, cause, away) in AwayNotifications.all {
            observe(center, name) {
                if away { $0.awayCauses.insert(cause) } else { $0.awayCauses.remove(cause) }
                $0.refresh()
            }
        }
    }

    private func observe(
        _ center: NotificationCenter, _ name: Notification.Name,
        _ action: @escaping @MainActor (SystemShortcuts) -> Void
    ) {
        let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self { action(self) }
            }
        }
        observers.append((center, observer))
    }
}
