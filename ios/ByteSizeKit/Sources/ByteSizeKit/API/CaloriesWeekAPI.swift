import Foundation

/// GET /api/stats/calories-week: the week holding a day and the week before, for the weekly calorie widgets
/// ("Calories vs last week", "Calories by meal"; 2026-12-04). The server works out every figure.
public struct CaloriesWeek: Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable { case below, within = "in", above }

    public struct Meals: Codable, Equatable, Sendable {
        public let breakfast: Int
        public let lunch: Int
        public let dinner: Int
        public let snacks: Int
        /// Bottom to top, as the chart stacks them.
        public var ordered: [Part] {
            [Part(meal: "breakfast", calories: breakfast), Part(meal: "lunch", calories: lunch), Part(meal: "dinner", calories: dinner), Part(meal: "snacks", calories: snacks)]
        }

        public struct Part: Equatable, Identifiable, Sendable {
            public let meal: String
            public let calories: Int
            public var id: String { meal }
        }
    }

    public struct Day: Codable, Equatable, Identifiable, Sendable {
        public let day: String
        public let logged: Bool
        public let total: Int
        public let status: Status?
        public let byMeal: Meals
        public var id: String { day }
    }

    public struct LastWeekDay: Codable, Equatable, Identifiable, Sendable {
        public let day: String
        public let logged: Bool
        public let total: Int
        public var id: String { day }
    }

    public struct Meal: Codable, Equatable, Identifiable, Sendable {
        public let meal: String
        public let total: Int
        public let avgPerLoggedDay: Int?
        public let share: Int?
        public var id: String { meal }
    }

    public struct Summary: Codable, Equatable, Sendable {
        public let total: Int
        public let avgPerLoggedDay: Int?
        public let loggedDays: Int
        public let thisWeekToDate: Int
        public let lastWeekToDate: Int
        public var diff: Int?
        public let daysUnder: Int
        public let daysInRange: Int
        public let daysOver: Int
        public let lastWeekAvg: Int?
        public let meals: [Meal]

        /// The meal with the biggest share (ties: the first in meal order); nil when nothing was eaten.
        public var biggestMeal: String? {
            meals.reduce(nil as Meal?) { best, m in
                guard let s = m.share else { return best }
                return s > (best?.share ?? -1) ? m : best
            }?.meal
        }
    }

    public let weekStart: String
    public let weekEnd: String
    public let today: String
    public let compareThrough: String
    public let range: TargetRange?
    public let thisWeek: [Day]
    public let lastWeek: [LastWeekDay]
    public var summary: Summary
}

public enum CaloriesWeekAPI {
    public static func week(day: String) -> Endpoint<CaloriesWeek> {
        Endpoint("GET", "/api/stats/calories-week", query: [URLQueryItem(name: "day", value: day)])
    }
}
