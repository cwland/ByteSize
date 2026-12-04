import Foundation

/// The iPhone Dashboard's widgets. The ids are the server's `PAGE_WIDGETS.ios` (backend/tests/ios-widgets.test.ts
/// checks the two match). `defaults` is the order a new Dashboard starts with; the rest wait in Add widget.
public enum DashboardWidget: String, CaseIterable, Identifiable, Sendable {
    case calendar, overview, water, weight, streak, badges, shots
    // 2026-12-04: the weekly calorie widgets, opt-in (Add widget › Calories)
    case caloriesWeekCompare = "calories-week-compare"
    case caloriesWeekByMeal = "calories-week-by-meal"

    public var id: String { rawValue }

    /// A new Dashboard: everything but the opt-in widgets.
    public static let defaults: [DashboardWidget] = [.calendar, .overview, .water, .weight, .streak, .badges, .shots]

    /// The heading the Add widget drawer lists it under; nil: listed first, with no heading.
    public var section: String? {
        switch self {
        case .caloriesWeekCompare, .caloriesWeekByMeal: "Calories"
        default: nil
        }
    }
}
