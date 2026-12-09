import ByteSizeKit
import SwiftUI
import UIKit

/// "✓ Added to Breakfast" (2026-12-01), drawn in its own small see-through window above the app, so it shows over
/// Track Food, Scan and every other sheet. The window is only the pill's strip at the top of the screen, just under
/// the status bar (2026-12-09; it was above the tab bar), never takes a touch, and is hidden between adds. It shows
/// what `AddedNotice.shared` says.
@MainActor
enum AddedToastWindow {
    private static var window: UIWindow?
    private static let height: CGFloat = 64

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
    }

    /// The strip the pill sits in: the top of the screen, under the status bar and Dynamic Island (never under the
    /// keyboard, so it needs no moving when one comes up).
    private static func place() {
        guard let window, let scene = window.windowScene else { return }
        let top = scene.windows.first { $0 !== window && $0.isKeyWindow }?.safeAreaInsets.top
            ?? scene.windows.first { $0 !== window }?.safeAreaInsets.top ?? 47
        window.frame = CGRect(x: 0, y: top, width: scene.screen.bounds.width, height: height)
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
                .transition(.move(edge: .top).combined(with: .opacity))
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
