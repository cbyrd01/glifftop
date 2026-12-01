import AppKit
import ApplicationServices
import Carbon
import GliffInput
import Observation
import os

/// Settings' "Send ⌘Tab and ⌘Space to the host", and the main thread's side of its tap: it
/// gathers the facts (`SystemShortcuts+Facts.swift`), publishes the snapshot the tap's thread
/// reads, renews its lease (`ChordTapLease`) while armed, and asks for Accessibility.
@Observable final class SystemShortcuts {
    static let shared = SystemShortcuts()
    static let enabledKey = "sendSystemShortcuts"
    static let log = Logger(subsystem: "io.github.cbyrd01.Glifftop", category: "shortcuts")

    /// The setting, off until turned on.
    var enabled: Bool {
        didSet {
            guard enabled != oldValue else { return }
            UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
            trusted = AXIsProcessTrusted()
            refresh()
        }
    }
    private(set) var status = SystemShortcutsStatus.off

    @ObservationIgnored private let gate = ChordTapGate()
    @ObservationIgnored private let origin = ContinuousClock.now
    @ObservationIgnored private var tap: SystemShortcutsTap?
    /// `AXIsProcessTrusted()`, read again by `recheck()` and when the setting changes.
    @ObservationIgnored var trusted = AXIsProcessTrusted()
    /// Why the Mac is away: asleep, the screens asleep, locked, or another user's session in
    /// front.
    @ObservationIgnored var awayCauses: Set<AwayNotifications.Cause> = []
    @ObservationIgnored private var armed = false
    /// Renews the lease every `ChordTapLease.renewalInterval` while it may arm, secure input aside.
    @ObservationIgnored private var renewal: Task<Void, Never>?
    @ObservationIgnored var observers: [(NotificationCenter, any NSObjectProtocol)] = []

    private init() {
        enabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        observe()
    }

    /// Reads the permission again, then the facts: the permission and secure input change
    /// without telling the app (when it becomes active, and when Settings shows the status).
    func recheck() {
        trusted = AXIsProcessTrusted()
        refresh()
    }

    /// Reads the facts again: makes or drops the tap, sets the status, publishes the snapshot
    /// (renewing the lease while armed), and turns the tap and the renewal on or off.
    func refresh() {
        let wanted = enabled && trusted
        // Read before a tap turned off is dropped, for the disarm's log.
        let counts = tap?.counts
        if wanted, tap == nil {
            tap = SystemShortcutsTap(gate: gate, origin: origin)
            Self.log.notice("tap \(self.tap == nil ? "not created" : "created", privacy: .public)")
        } else if !wanted, let tap {
            tap.invalidate()
            self.tap = nil
        }
        let key = CaptureController.all.allObjects.first { $0.window?.isKeyWindow == true }
        let facts = ChordTapArming.Facts(
            enabled: enabled, permitted: tap != nil, appActive: NSApp.isActive,
            captured: key?.isCaptured ?? false, away: !awayCauses.isEmpty,
            secureInput: IsSecureEventInputEnabled())
        let newStatus = ChordTapArming.status(facts)
        if newStatus != status {
            status = newStatus
            Self.log.notice("status \(String(describing: newStatus), privacy: .public)")
        }
        let isArmed = ChordTapArming.armed(facts)
        let snapshot =
            if isArmed, let key {
                // Capture takes anywhere: no region to gather.
                ChordTapSnapshot(
                    armed: true, mode: key.mode, region: key.mode == .integrated ? region(for: key) : nil)
            } else {
                ChordTapSnapshot.disarmed
            }
        let now = ContinuousClock.now - origin
        gate.publish(snapshot, at: now, commandHeld: isArmed && !armed && SystemShortcutsTap.commandIsDown())
        if isArmed != armed {
            armed = isArmed
            tap?.setEnabled(isArmed)
            if isArmed {
                Self.log.notice("armed")
            } else if let counts {
                Self.log.notice("disarmed, timeouts \(counts.timeouts), own re-posts seen \(counts.marked)")
            } else {
                Self.log.notice("disarmed")
            }
        } else if isArmed, let tap, !tap.isEnabled {
            // macOS disabled it for a slow callback while the lease was stale; the lease is
            // fresh now.
            gate.reenables(at: now, commandHeld: SystemShortcutsTap.commandIsDown()) { tap.setEnabled(true) }
        }
        updateRenewal(ChordTapArming.renews(facts))
    }

    private func updateRenewal(_ on: Bool) {
        if on, renewal == nil {
            renewal = Task { [weak self] in
                while true {
                    do { try await Task.sleep(for: ChordTapLease.renewalInterval) } catch { return }
                    self?.refresh()
                }
            }
        } else if !on, let renewal {
            renewal.cancel()
            self.renewal = nil
        }
    }

    /// macOS's prompt for Accessibility, then Privacy & Security ▸ Accessibility, where the
    /// person turns Glifftop on.
    func requestAccess() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        if let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        {
            NSWorkspace.shared.open(url)
        }
    }
}
