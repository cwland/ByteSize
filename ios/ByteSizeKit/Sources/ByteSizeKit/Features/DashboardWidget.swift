import Foundation

/// The iPhone Dashboard's widgets. The ids are the server's `PAGE_WIDGETS.ios` (backend/tests/ios-widgets.test.ts
/// checks the two match). `defaults` is the order a new Dashboard starts with; the rest wait in Add widget.
public enum DashboardWidget: String, CaseIterable, Identifiable, Sendable {
    case calendar, overview, water, weight, streak, badges, shots
    // 2026-12-04: the weekly calorie widgets, opt-in (Add widget › Calories)
    case caloriesWeekCompare = "calories-week-compare"
    case caloriesWeekByMeal = "calories-week-by-meal"
    // 2026-12-19 (0.28.0): the chart widgets, opt-in too
    case nutrientWeek = "nutrient-week"
    case weightTrend = "weight-trend"
    case eatingVsScale = "eating-vs-scale"
    case shotCycle = "shot-cycle"
    case caloriesMonth = "calories-month"
    case macroSplit = "macro-split"
    case stepsWeek = "steps-week"

    public var id: String { rawValue }

    /// A new Dashboard: everything but the opt-in widgets.
    public static let defaults: [DashboardWidget] = [.calendar, .overview, .water, .weight, .streak, .badges, .shots]

    /// The heading the Add widget drawer lists it under; nil: listed first, with no heading.
    public var section: String? {
        switch self {
        case .caloriesWeekCompare, .caloriesWeekByMeal: "Calories"
        case .nutrientWeek: "Nutrients"
        case .weightTrend, .eatingVsScale: "Weight"
        case .shotCycle: "GLP-1"
        case .caloriesMonth: "Consistency"
        case .macroSplit: "Macros"
        case .stepsWeek: "Activity"
        default: nil
        }
    }
}
