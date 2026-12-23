import SwiftUI
import UIKit

/// A tap anywhere outside a text box closes the keyboard (2026-12-08; it replaced the Done bar, which covered what was
/// right above the keyboard). One recognizer on the app's window, so it works on every screen and sheet. The tap still
/// reaches whatever was tapped: a button works at the first tap, and another text box just takes the keyboard.
@MainActor
final class KeyboardCloser: NSObject, UIGestureRecognizerDelegate {
    private static let shared = KeyboardCloser()
    private static var keptOpenAt = Date.distantPast

    /// For a button that empties the box being typed in (ⓧ): its tap leaves the keyboard up.
    static func keepOpen() { keptOpenAt = Date() }

    /// Closes the keyboard now. Before a screen swaps the box being typed in for something else: a list that removes
    /// the row holding the keyboard crashes (UICollectionView's own assertion).
    static func closeNow() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    /// Put once behind the app's root view.
    struct Installer: UIViewRepresentable {
        func makeUIView(context: Context) -> UIView { Finder() }
        func updateUIView(_ view: UIView, context: Context) {}
    }

    private final class Finder: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window, !(window.gestureRecognizers ?? []).contains(where: { $0.delegate === KeyboardCloser.shared }) else { return }
            let tap = UITapGestureRecognizer(target: KeyboardCloser.shared, action: #selector(KeyboardCloser.tapped))
            tap.cancelsTouchesInView = false
            tap.delegate = KeyboardCloser.shared
            window.addGestureRecognizer(tap)
        }
    }

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        guard let box = tap.view?.firstResponderInside else { return }
        // After the tapped button has had its turn. Only the box that had the keyboard: the tap may have opened a
        // screen whose own box has it by now.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            guard Date().timeIntervalSince(Self.keptOpenAt) > 0.5, box.isFirstResponder else { return }
            box.resignFirstResponder()
        }
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // Not in a text box, nor on its Paste / Select menu
        var view = touch.view
        while let v = view {
            if v is UITextInput || NSStringFromClass(type(of: v)).contains("EditMenu") { return false }
            view = v.superview
        }
        return true
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

private extension UIView {
    var firstResponderInside: UIView? {
        if isFirstResponder { return self }
        for v in subviews { if let found = v.firstResponderInside { return found } }
        return nil
    }
}
