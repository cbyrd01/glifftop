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
            recheck()
        }
    }
    private(set) var status = SystemShortcutsStatus.off

    @ObservationIgnored private let gate = ChordTapGate()
    @ObservationIgnored private let origin = ContinuousClock.now
    /// The tap, only while armed.
    @ObservationIgnored private var tap: SystemShortcutsTap?
    @ObservationIgnored private var presence = ChordTapPresence()
    /// `AXIsProcessTrusted()`, read again by `recheck()`. Reading it needs no tap.
    @ObservationIgnored var trusted = AXIsProcessTrusted()
    /// Why the Mac is away: asleep, the screens asleep, locked, or another user's session in
    /// front.
    @ObservationIgnored var awayCauses: Set<AwayNotifications.Cause> = []
    /// Renews the lease every `ChordTapLease.renewalInterval` while it may arm, secure input aside.
    @ObservationIgnored private var renewal: Task<Void, Never>?
    @ObservationIgnored var observers: [(NotificationCenter, any NSObjectProtocol)] = []

    private init() {
        enabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        observe()
    }

    /// Reads the permission again, then the facts: the permission and secure input change
    /// without telling the app (when it becomes active, when Settings shows the status, and
    /// when the setting changes). A tap macOS refused may be asked for again.
    func recheck() {
        trusted = AXIsProcessTrusted()
        presence.permissionRead()
        refresh()
    }

    /// Reads the facts again: sets the status, publishes the snapshot (renewing the lease while
    /// armed), makes the tap on arming and removes it on disarming, and turns the renewal on or
    /// off.
    func refresh() {
        let key = CaptureController.all.allObjects.first { $0.window?.isKeyWindow == true }
        var facts = ChordTapArming.Facts(
            enabled: enabled, permitted: trusted && presence.mayCreate, appActive: NSApp.isActive,
            captured: key?.isCaptured ?? false, away: !awayCauses.isEmpty,
            secureInput: IsSecureEventInputEnabled())
        let now = ContinuousClock.now - origin
        if ChordTapArming.armed(facts), let key {
            // Published before a new tap exists, so its first event finds the gate armed.
            let snapshot = ChordTapSnapshot(
                armed: true, mode: key.mode, region: key.mode == .integrated ? region(for: key) : nil)
            let arming = !presence.exists
            gate.publish(snapshot, at: now, commandHeld: arming && SystemShortcutsTap.commandIsDown())
            if presence.change(armed: true) == .create, !createTap() {
                gate.publish(.disarmed, at: now)
            } else if !arming, let tap, !tap.isEnabled {
                // macOS disabled it for a slow callback while the lease was stale; the lease is
                // fresh now.
                gate.reenables(at: now, commandHeld: SystemShortcutsTap.commandIsDown()) {
                    tap.setEnabled(true)
                }
            }
        } else {
            // Every event passes before the tap goes.
            gate.publish(.disarmed, at: now)
            if presence.change(armed: false) == .remove { removeTap() }
        }
        // A refusal shows until a tap is made, though the next arm may ask again.
        facts.permitted = trusted && !presence.refused
        let newStatus = ChordTapArming.status(facts)
        if newStatus != status {
            status = newStatus
            Self.log.notice("status \(String(describing: newStatus), privacy: .public)")
        }
        updateRenewal(ChordTapArming.renews(facts))
    }

    /// Makes the tap, enabled; false when macOS refuses it.
    private func createTap() -> Bool {
        tap = SystemShortcutsTap(gate: gate, origin: origin)
        presence.created(tap != nil)
        Self.log.notice("tap \(self.tap == nil ? "not created" : "created", privacy: .public)")
        return tap != nil
    }

    /// Invalidates the tap: its port, its run loop source and its thread end.
    private func removeTap() {
        guard let tap else { return }
        let counts = tap.counts
        tap.invalidate()
        self.tap = nil
        Self.log.notice("tap removed, timeouts \(counts.timeouts), own re-posts seen \(counts.marked)")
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
