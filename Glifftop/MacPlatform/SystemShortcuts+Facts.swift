import AppKit
import ApplicationServices
import GliffInput

/// What the system shortcuts' tap depends on outside the key window's capture: where
/// Integrated takes chords, the permission, and sleep and the screen lock.
extension SystemShortcuts {
    /// The key window's picture in global display coordinates, less the windows attached to the
    /// key window (the Connection Info popover) and the menu bar's strips while it shows: where
    /// its key monitor would send a ⌘ chord to the host (`ChromeProbe`, which takes a hidden
    /// menu bar's strip over the key window as the picture). nil without a video view in the
    /// window.
    func region(for capture: CaptureController) -> TapRegion? {
        guard let window = capture.window, let videoView = capture.videoView, videoView.window === window,
            let frame = videoView.frameOnScreen
        else { return nil }
        let attached = NSApp.windows.filter { $0.isVisible && $0.isAttached(to: window) }.map(\.frame)
        let strips = NSMenu.menuBarVisible() ? ChromeProbe.menuBarStrips() : []
        return TapRegion(
            picture: Self.pictureRect(frame), excluded: (attached + strips).map(Self.pictureRect))
    }

    private static func pictureRect(_ rect: NSRect) -> PictureRect {
        let global = ScreenCoordinates.global(fromAppKit: rect)
        return PictureRect(x: global.minX, y: global.minY, width: global.width, height: global.height)
    }

    /// The app's activation (the permission read again: it may have changed in System Settings
    /// meanwhile), sleep, the screen lock and another user's session, for the app's life.
    func observe() {
        let app = NotificationCenter.default
        observe(app, NSApplication.didBecomeActiveNotification) {
            $0.trusted = AXIsProcessTrusted()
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
