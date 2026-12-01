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
        w.rootViewController = host
        w.isHidden = false
        window = w
    }
}

/// A window that never takes a touch: everything under it keeps working.
private final class PassThroughWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
}

struct AddedToastView: View {
    let notice: AddedNotice

    var body: some View {
        VStack {
            Spacer()
            if let text = notice.text {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark").font(.subheadline.bold()).foregroundStyle(Color(red: 0.49, green: 0.84, blue: 0.53))
                    Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(Capsule().fill(Color(red: 0.11, green: 0.11, blue: 0.12)))
                .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
                .padding(.bottom, 96)
                .transition(.opacity)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("addedToast")
                .accessibilityAddTraits(.isStaticText)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeInOut(duration: 0.2), value: notice.text)
        .allowsHitTesting(false)
        .onChange(of: notice.serial) {
            if let text = notice.text { UIAccessibility.post(notification: .announcement, argument: text) }
        }
    }
}
