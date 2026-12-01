import ByteSizeKit
import SwiftUI
import UIKit

/// "✓ Added to Breakfast" (2026-12-01), drawn in its own see-through window above the app, so it shows over Track
/// Food, Scan and every other sheet. Touches go straight through it. It shows what `AddedNotice.shared` says.
@MainActor
enum AddedToastWindow {
    private static var window: UIWindow?

    /// Once, when the app's window scene is up.
    static func install() {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else { return }
        let host = UIHostingController(rootView: AddedToastView(notice: .shared))
        host.view.backgroundColor = .clear
        let w = PassThroughWindow(windowScene: scene)
        w.windowLevel = .alert + 1
        w.isUserInteractionEnabled = false
        w.rootViewController = host
        w.isHidden = true // shown only while there's something to say, so it never stands over the app otherwise
        window = w
    }

    /// The window shows while the pill does (and through its fade).
    static func setShowing(_ on: Bool) { window?.isHidden = !on }
}

/// A window that never takes a touch: everything under it keeps working.
private final class PassThroughWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
}

struct AddedToastView: View {
    let notice: AddedNotice
    /// The keyboard's height when it's up (Track Food brings it back after an add): the pill sits above it.
    @State private var keyboard: CGFloat = 0

    var body: some View {
        VStack {
            Spacer()
            if let text = notice.text {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark").font(.subheadline.bold()).foregroundStyle(Color(red: 0.49, green: 0.84, blue: 0.53))
                        .accessibilityHidden(true)
                    Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(Capsule().fill(Color(red: 0.11, green: 0.11, blue: 0.12)))
                .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
                .padding(.bottom, max(96, keyboard + 16))
                .transition(.opacity)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("addedToast")
                .accessibilityAddTraits(.isStaticText)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.keyboard)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let screen = UIScreen.main.bounds.height
            keyboard = end.minY >= screen ? 0 : screen - end.minY
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboard = 0 }
        .animation(.easeInOut(duration: 0.2), value: notice.text)
        .allowsHitTesting(false)
        .onChange(of: notice.serial) {
            AddedToastWindow.setShowing(true)
            if let text = notice.text { UIAccessibility.post(notification: .announcement, argument: text) }
        }
        .onChange(of: notice.text) { _, text in
            guard text == nil else { return }
            let serial = notice.serial
            Task { // after the fade, unless another add came meanwhile
                try? await Task.sleep(for: .milliseconds(300))
                if notice.serial == serial, notice.text == nil { AddedToastWindow.setShowing(false) }
            }
        }
    }
}
