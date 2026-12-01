import SwiftUI
import UIKit

extension View {
    /// A Done bar right above the keyboard while it's up (2026-12-01): number pads have no return key, so without
    /// it the keyboard can't be closed. A bar of the screen's own, not a keyboard toolbar: those can stay behind from
    /// an earlier screen, double up, or upset the first tap into a field.
    func keyboardDone() -> some View { modifier(KeyboardDoneBar()) }
}

private struct KeyboardDoneBar: ViewModifier {
    @State private var keyboardUp = false
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if keyboardUp {
                    HStack {
                        Spacer()
                        Button("Done") {
                            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        }
                        .bold()
                        .frame(minHeight: 44)
                        .padding(.horizontal, 16)
                        .accessibilityIdentifier("keyboardDone")
                    }
                    .background(.bar)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardUp = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardUp = false }
    }
}
