import ByteSizeKit
import SwiftUI
import UIKit

/// "✓ Added to Breakfast" (2026-12-01), drawn in its own small see-through window above the app, so it shows over
/// Track Food, Scan and every other sheet. The window is only the pill's strip (above the tab bar, or above the
/// keyboard when it's up), never takes a touch, and is hidden between adds. It shows what `AddedNotice.shared` says.
@MainActor
enum AddedToastWindow {
    private static var window: UIWindow?
    private static var keyboardTop: CGFloat?
    private static let height: CGFloat = 64
    /// Room left under the pill for the tab bar and bottom buttons.
    private static let clearance: CGFloat = 96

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
        w.backgroundColor = .clear
        w.rootViewController = host
        w.isHidden = true
        window = w
        place()
        let center = NotificationCenter.default
        center.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main) { note in
            let end = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect) ?? .zero
            MainActor.assumeIsolated {
                keyboardTop = end.minY >= (window?.windowScene?.screen.bounds.height ?? .infinity) ? nil : end.minY
                place()
            }
        }
        center.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                keyboardTop = nil
                place()
            }
        }
    }

    /// The strip the pill sits in: above the keyboard when it's up, else above the tab bar.
    private static func place() {
        guard let window, let screen = window.windowScene?.screen.bounds else { return }
        let bottom = keyboardTop.map { $0 - 8 } ?? (screen.height - clearance)
        window.frame = CGRect(x: 0, y: bottom - height, width: screen.width, height: height)
    }

    /// The window shows while the pill does (and through its fade).
    static func setShowing(_ on: Bool) {
        place()
        window?.isHidden = !on
    }
}

/// A window that never takes a touch: everything under it keeps working.
private final class PassThroughWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
}

struct AddedToastView: View {
    let notice: AddedNotice

    var body: some View {
        ZStack {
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
                .transition(.opacity)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("addedToast")
                .accessibilityAddTraits(.isStaticText)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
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
