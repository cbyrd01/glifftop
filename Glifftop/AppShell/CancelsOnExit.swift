import SwiftUI

extension View {
    /// Escape and ⌘. in a sheet run `action`, its Cancel button's. They reach the sheet's focused
    /// content, not a button's `.cancelAction` shortcut: with nothing in the sheet focused, they
    /// would do nothing. The sheet's content takes focus first, with no focus ring. Once text in
    /// it is selected, the text has them, and the Cancel button is the way out.
    func cancelsOnExit(perform action: @escaping () -> Void) -> some View {
        modifier(CancelsOnExit(action: action))
    }
}

private struct CancelsOnExit: ViewModifier {
    let action: () -> Void
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focusable()
            .focusEffectDisabled()
            // To VoiceOver, still the sheet's own elements, not one unnamed stop before them.
            .accessibilityElement(children: .contain)
            .defaultFocus($focused, true)
            .focused($focused)
            .onExitCommand(perform: action)
    }
}
