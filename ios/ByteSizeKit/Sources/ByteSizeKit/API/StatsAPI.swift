import Foundation

/// The chart widgets' calls (0.28.0): GET /api/stats/* plus the weekly trends, the after-injection view and the weight
/// history they draw from. The server works out every figure; the cards only draw them.
public enum StatsAPI {
    public static func nutrientWeek(day: String, nutrient: String) -> Endpoint<NutrientWeek> {
        Endpoint("GET", "/api/stats/nutrient-week", query: [URLQueryItem(name: "day", value: day), URLQueryItem(name: "nutrient", value: nutrient)])
    }

    public static func caloriesMonth(month: String) -> Endpoint<CaloriesMonth> {
        Endpoint("GET", "/api/stats/calories-month", query: [URLQueryItem(name: "month", value: month)])
    }

    public static func macros(day: String) -> Endpoint<MacrosStats> {
        Endpoint("GET", "/api/stats/macros", query: [URLQueryItem(name: "day", value: day)])
    }

    public static func stepsWeek(day: String) -> Endpoint<StepsWeek> {
        Endpoint("GET", "/api/stats/steps-week", query: [URLQueryItem(name: "day", value: day)])
    }

    public static func today(day: String? = nil) -> Endpoint<TodayStats> {
        Endpoint("GET", "/api/stats/today", query: day.map { [URLQueryItem(name: "day", value: $0)] } ?? [])
    }

    /// The `weeks` weeks ending with the week holding `day` (0.28.0; the server takes min(day, today)). An older server
    /// ignores `day` and answers the weeks up to today.
    public static func weekly(weeks: Int, day: String? = nil) -> Endpoint<WeeklyTrends> {
        Endpoint("GET", "/api/trends/weekly", query: [URLQueryItem(name: "weeks", value: String(weeks))] + (day.map { [URLQueryItem(name: "day", value: $0)] } ?? []))
    }

    public static func afterInjection() -> Endpoint<AfterInjection> {
        Endpoint("GET", "/api/glp1/after-injection")
    }

    /// The weigh-ins from a day on (the Weight trend card's lookback).
    public static func weight(from: String, to: String? = nil) -> Endpoint<WeightView> { BodyAPI.weight(from: from, to: to) }
}
