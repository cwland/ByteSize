import SwiftUI
import UIKit

extension View {
    /// A Done button above the keyboard, and a drag down the form to put it away (2026-12-01): number pads have
    /// no return key, so without it the keyboard can't be closed. Put it once at a screen's root, never on a field
    /// (two would show two Done buttons).
    func keyboardDone() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
                .bold()
                .accessibilityIdentifier("keyboardDone")
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }
}
