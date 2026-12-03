import GliffInput
import SwiftUI

/// The Input menu's items, in the menu bar (the key window's session) and the toolbar (its
/// window's): Send to the Host, then the mode (Integrated or Capture, radio items), then Release
/// Input (⇧⎋), while input is captured or held off only by an open menu (this one, while an
/// item is chosen). While captured, Shift+Esc itself reaches the capture controller first; the
/// item shows the shortcut and works by mouse. The toolbar's copy carries no shortcut, so ⇧⎋
/// has one binding. Send to the Host needs a picture and a live link; everything is disabled
/// without a session.
struct InputMenuContent: View {
    let model: SessionModel?
    /// The menu bar's: Release Input's ⇧⎋.
    var bindsShortcut = true

    var body: some View {
        Menu("Send to the Host") {
            ForEach(HostChord.menu) { chord in
                Button(chord.menuTitle) { model?.capture.send(chord) }
            }
        }
        .disabled(model?.capture.hasLivePicture != true)
        Divider()
        Picker("Mode", selection: mode) {
            ForEach(CaptureMode.allCases, id: \.self) { Text($0.label).tag($0) }
        }
        .pickerStyle(.inline)
        .labelsHidden()
        .disabled(model == nil)
        Divider()
        Button("Release Input") { model?.capture.release() }
            .keyboardShortcut(bindsShortcut ? KeyboardShortcut(.escape, modifiers: .shift) : nil)
            .disabled(model?.capture.isReleasable != true)
    }

    /// The session's mode; Integrated shown without one.
    private var mode: Binding<CaptureMode> {
        Binding(
            get: { model?.capture.mode ?? .integrated },
            set: { model?.capture.mode = $0 })
    }
}

extension HostChord {
    /// The host's keys, then the Mac chord that sends them when the Mac lets it through.
    fileprivate var menuTitle: String {
        macEquivalent.map { "\(title) (\($0))" } ?? title
    }
}
