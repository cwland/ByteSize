import Foundation
import Observation

// The chart widgets' data (0.28.0), mirroring frontend/src/types.ts. Optional fields decode with decodeIfPresent
// (the synthesized Codable does), so a newer or older server never breaks a card.

/// below | in | above (the UI says under / in range / above)
public enum StatStatus: String, Codable, Equatable, Sendable { case below, within = "in", above }

public struct StatRange: Codable, Equatable, Sendable {
    public let min: Double
    public let max: Double
    public init(min: Double, max: Double) { self.min = min; self.max = max }
}

public struct NutrientWeek: Codable, Equatable, Sendable {
    public struct Day: Codable, Equatable, Identifiable, Sendable {
        public let day: String
        public let logged: Bool
        public let total: Double
        public let rangeMin: Double?
        public let rangeMax: Double?
        public let status: StatStatus?
        public let isToday: Bool
        /// Limits only: foods that didn't say (counted as 0); nil from an older server
        public let missing: Int?
        public var id: String { day }
    }

    public struct Summary: Codable, Equatable, Sendable {
        public let avgPerLoggedDay: Double?
        public let loggedDays: Int
        public let daysBelow: Int
        public let daysIn: Int
        public let daysAbove: Int
    }

    public struct Available: Codable, Equatable, Identifiable, Sendable {
        public let nutrient: String
        public let avgPerLoggedDay: Double?
        public let status: StatStatus?
        public var id: String { nutrient }
    }

    public let weekStart: String
    public let weekEnd: String
    public let today: String
    public let nutrient: String
    public let moreIsFine: Bool
    public let range: StatRange?
    public let days: [Day]
    public let summary: Summary
    public let available: [Available]
}

public struct CaloriesMonth: Codable, Equatable, Sendable {
    public struct Day: Codable, Equatable, Identifiable, Sendable {
        public let day: String
        public let logged: Bool
        public let total: Double
        public let status: StatStatus?
        public let future: Bool
        public var id: String { day }
    }

    public struct Summary: Codable, Equatable, Sendable {
        public let inRange: Int
        public let under: Int
        public let over: Int
        public let notLogged: Int
        public let daysSoFar: Int
    }

    public let month: String
    public let today: String
    public let days: [Day]
    public let summary: Summary
}

public struct MacroSplit: Codable, Equatable, Sendable {
    public struct Shares: Codable, Equatable, Sendable {
        public let protein: Int
        public let carbs: Int
        public let fat: Int
    }

    public let calories: Double
    public let protein_g: Double
    public let carbs_g: Double
    public let fat_g: Double
    /// Whole percents adding to 100; nil when nothing was eaten
    public let shares: Shares?
    public let loggedDays: Int
}

public struct MacrosStats: Codable, Equatable, Sendable {
    public let day: MacroSplit
    public let thisWeek: MacroSplit
    public let lastWeek: MacroSplit
}

public struct StepsWeek: Codable, Equatable, Sendable {
    public struct Day: Codable, Equatable, Identifiable, Sendable {
        public let day: String
        public let steps: Int?
        public let workoutCalories: Double
        public let workouts: Int
        public let isToday: Bool
        /// Steps reached the exact per-day goal (0.28.0 final review; `goalPerDay` is rounded). Absent from older servers.
        public let hit: Bool?
        public var id: String { day }
    }

    public struct Summary: Codable, Equatable, Sendable {
        public let avgSteps: Double?
        public let daysHit: Int
        public let fullDays: Int
        public let workouts: Int
        public let workoutCalories: Double
    }

    public let weekStart: String
    public let weekEnd: String
    public let today: String
    public let goalPerDay: Double?
    public let days: [Day]
    public let summary: Summary

    public init(weekStart: String, weekEnd: String, today: String, goalPerDay: Double?, days: [Day], summary: Summary) {
        self.weekStart = weekStart; self.weekEnd = weekEnd; self.today = today
        self.goalPerDay = goalPerDay; self.days = days; self.summary = summary
    }

    /// Whether a day's bar shows the goal hit: the server's `hit`, else (an older server) steps against the goal; nil
    /// without a goal or without steps (no state to show).
    public func goalHit(_ d: Day) -> Bool? {
        guard let goal = goalPerDay, let steps = d.steps else { return nil }
        return d.hit ?? (Double(steps) >= goal)
    }
}

public struct StatsGauge: Codable, Equatable, Sendable {
    public let value: Double
    public let min: Double?
    public let max: Double?
}

/// GET /api/stats/today: the figures the Home Screen widgets show.
public struct TodayStats: Codable, Equatable, Sendable {
    public struct Calories: Codable, Equatable, Sendable {
        public let eaten: Double
        public let min: Double?
        public let max: Double?
        public let status: StatStatus?
        public let toGo: Double
        public let over: Double
    }

    /// `inDays` is negative when the shot is overdue
    public struct NextShot: Codable, Equatable, Sendable {
        public let day: String
        public let inDays: Int
    }

    public let day: String
    public let asOf: String
    public let units: String
    public let calories: Calories
    public let protein_g: StatsGauge
    public let fiber_g: StatsGauge
    public let water_ml: StatsGauge
    public let nextShot: NextShot?
}

/// GET /api/trends/weekly: `{ weeks: [...] }`, newest first.
public struct WeeklyTrends: Codable, Equatable, Sendable {
    public let weeks: [WeeklyTrend]
}

public struct WeeklyTrend: Codable, Equatable, Identifiable, Sendable {
    public struct Avg: Codable, Equatable, Sendable {
        public let calories: Double?
        public let protein_g: Double?
        public let fiber_g: Double?
        public let water_ml: Double?
    }

    /// Per nutrient; the Eating vs the scale card reads `calories`.
    public struct Status: Codable, Equatable, Sendable {
        public let calories: StatStatus?
        public let protein_g: StatStatus?
        public let fiber_g: StatStatus?
        public let water_ml: StatStatus?

        public init(calories: StatStatus? = nil, protein_g: StatStatus? = nil, fiber_g: StatStatus? = nil, water_ml: StatStatus? = nil) {
            self.calories = calories; self.protein_g = protein_g; self.fiber_g = fiber_g; self.water_ml = water_ml
        }
    }

    public let start: String
    public let end: String
    public let daysLogged: Int
    public let caloriesInRange: Int?
    public let avg: Avg?
    public let status: Status?
    public let weightChangeKg: Double?
    public var id: String { start }
}

/// GET /api/glp1/after-injection
public struct AfterInjection: Codable, Equatable, Sendable {
    public struct Day: Codable, Equatable, Identifiable, Sendable {
        public let offset: Int
        public let avgCalories: Double?
        public let avgProtein: Double?
        public let daysCounted: Int
        public var id: Int { offset }
    }

    public let enough: Bool
    public let days: [Day]
    /// 7 entries (days since the shot): each side effect's average severity (1–3, one decimal) over the check-ins that
    /// day that include it; an effect left out wasn't reported
    public let sideEffects: [[String: Double]]?
    public let nextShot: String?
}

// MARK: - A card's data

/// What a chart card shows: loads when its key (the picked week, month or nutrient) changes, not before. A 404 means the
/// server is from before the widget ("Update your server to use this widget"). `value(for:)` gives the figures only for
/// the key they were loaded for, so a card never labels last week's figures as this week's while this week loads.
@MainActor
@Observable
public final class StatsCardModel<Value: Decodable & Sendable> {
    public enum State: Equatable, Sendable { case loading, loaded, needsUpdate, failed(String) }

    public private(set) var state: State = .loading
    public private(set) var value: Value?
    /// The key `value` was loaded for
    public private(set) var valueKey: String?

    private var key: String?
    private var latest = 0
    /// A load is running for `key` (a new `show` for the same key then takes it over: the task that started it may be
    /// the one being cancelled)
    private var running = false

    public init() {}

    /// The figures for `key`, once they have arrived (nil while that key loads, even if an older key's are in hand).
    public func value(for key: String) -> Value? { valueKey == key ? value : nil }

    /// Load for `key`; the same key again makes no request (a failed one is tried again).
    public func show(key: String, load: () async throws -> Value) async {
        if self.key == key, !running, !isFailed { return }
        self.key = key
        latest += 1
        let mine = latest
        running = true
        defer { if mine == latest { running = false } }
        if value(for: key) == nil { state = .loading }
        do {
            let v = try await load()
            guard mine == latest else { return }
            value = v
            valueKey = key
            state = .loaded
        } catch is CancellationError {
            // The card went away or a newer key took over: not a failure. If nothing newer has started, forget the key so
            // the next `show` loads again.
            if mine == latest { self.key = nil }
        } catch let APIError.server(status, _) where status == 404 {
            guard mine == latest else { return }
            value = nil
            valueKey = nil
            state = .needsUpdate
        } catch {
            guard mine == latest else { return }
            state = .failed((error as? APIError)?.message ?? error.localizedDescription)
        }
    }

    /// Forget the key: the next `show` loads again (the log changed). What's shown stays until then.
    public func invalidate() { key = nil }

    private var isFailed: Bool { if case .failed = state { true } else { false } }
}

// MARK: - Words (as the web: frontend/src/stats.ts, StepsWeek.tsx, WeightTrend.tsx)

/// "2 in range · 2 under · 1 above" (zero parts left out; nothing counted gives ""). `overWord` is "over" for calories.
public func countsText(inRange: Int, under: Int, above: Int, overWord: String = "above") -> String {
    [(inRange, "in range"), (under, "under"), (above, overWord)].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: " · ")
}

public func countsText(_ s: NutrientWeek.Summary, overWord: String = "above") -> String {
    countsText(inRange: s.daysIn, under: s.daysBelow, above: s.daysAbove, overWord: overWord)
}

/// "8,000"
public func groupedText(_ n: Double) -> String {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.locale = Locale(identifier: "en_US_POSIX")
    f.usesGroupingSeparator = true
    f.groupingSeparator = ","
    f.groupingSize = 3
    f.maximumFractionDigits = 0
    return f.string(from: NSNumber(value: n.rounded())) ?? "\(Int(n.rounded()))"
}

/// "Goal 8,000/day · 3 of 5 full days hit"; "Goal 8,000/day" before a full day; "No steps goal" without a goal.
public func stepsGoalText(goal: Double?, daysHit: Int, fullDays: Int) -> String {
    guard let goal else { return "No steps goal" }
    return "Goal \(groupedText(goal))/day" + (fullDays > 0 ? " · \(daysHit) of \(fullDays) full days hit" : "")
}

public func stepsGoalText(_ w: StepsWeek) -> String {
    stepsGoalText(goal: w.goalPerDay, daysHit: w.summary.daysHit, fullDays: w.summary.fullDays)
}

/// "Apr 12 – May 3, 2027": the year once at the end when both days share it, else on both ("Dec 20, 2027 – Jan 23, 2028").
public func goalDateText(earliest: String, latest: String) -> String {
    let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    func parts(_ d: String) -> (y: Int, m: Int, d: Int) {
        let p = d.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? (p[0], p[1], p[2]) : (0, 1, 1)
    }
    let a = parts(earliest), b = parts(latest)
    let from = "\(months[a.m - 1]) \(a.d)", to = "\(months[b.m - 1]) \(b.d), \(b.y)"
    return a.y == b.y ? "\(from) – \(to)" : "\(from), \(a.y) – \(to)"
}
