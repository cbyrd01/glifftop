import AppKit

/// The Mac going away (asleep, its screens asleep, locked, another user's session in front) and
/// coming back: capture and the system shortcuts' tap both follow these.
enum AwayNotifications {
    /// Why it is away. Each cause ends only with its own notification back: a display woken
    /// on the lock screen is still locked.
    enum Cause { case asleep, locked, otherSession }

    @MainActor static var all:
        [(center: NotificationCenter, name: Notification.Name, cause: Cause, away: Bool)]
    {
        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        return [
            (workspace, NSWorkspace.willSleepNotification, .asleep, true),
            (workspace, NSWorkspace.screensDidSleepNotification, .asleep, true),
            (workspace, NSWorkspace.sessionDidResignActiveNotification, .otherSession, true),
            (distributed, Notification.Name("com.apple.screenIsLocked"), .locked, true),
            (workspace, NSWorkspace.didWakeNotification, .asleep, false),
            (workspace, NSWorkspace.screensDidWakeNotification, .asleep, false),
            (workspace, NSWorkspace.sessionDidBecomeActiveNotification, .otherSession, false),
            (distributed, Notification.Name("com.apple.screenIsUnlocked"), .locked, false),
        ]
    }
}
