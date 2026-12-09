import Foundation
import Observation

/// "✓ Added to Breakfast" after any add (2026-12-01): the app shows `text` in a pill at the top of every screen for
/// `visible`, then clears it. A new add replaces the one showing and restarts its time. The add buttons read
/// `buttonTitle` ("Add to Breakfast", "Add 3 to Lunch").
@MainActor
@Observable
public final class AddedNotice {
    public static let shared = AddedNotice()
    public static let visible: Duration = .milliseconds(2500)

    public private(set) var text: String?
    /// Goes up with every add, so only the latest add's time clears the text.
    public private(set) var serial = 0
    /// How long each add shows (UI tests hold it longer, so a check after a screen change still sees it).
    public var holdFor: Duration = AddedNotice.visible
    @ObservationIgnored private let sleep: @Sendable (Duration) async -> Void

    public init(sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }) {
        self.sleep = sleep
    }

    public static func text(meal: Meal, count: Int) -> String {
        count > 1 ? "Added \(count) to \(meal.title)" : "Added to \(meal.title)"
    }

    public static func buttonTitle(meal: Meal, count: Int = 1) -> String {
        count > 1 ? "Add \(count) to \(meal.title)" : "Add to \(meal.title)"
    }

    public func show(meal: Meal, count: Int = 1) {
        serial += 1
        let mine = serial
        text = Self.text(meal: meal, count: count)
        let sleep = self.sleep, hold = holdFor
        Task { [weak self] in
            await sleep(hold)
            guard let self, self.serial == mine else { return }
            self.text = nil
        }
    }
}
