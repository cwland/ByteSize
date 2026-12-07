import Foundation
import Observation

/// The weekly calorie widgets' week (2026-12-04): the week holding the selected day. Moving to another day of the
/// same week keeps it; another week loads; so does the shown day's total no longer matching the week's (food was
/// logged, edited or removed). Both Dashboard cards share it.
@MainActor
@Observable
public final class CaloriesWeekModel {
    public enum State: Equatable, Sendable { case loading, loaded, needsUpdate, failed(String) }

    public private(set) var week: CaloriesWeek?
    public private(set) var state: State = .loading

    private let api: APIClient
    private var latest = 0
    /// The day a load is running for (a second card asking for the same week waits for it instead)
    private var loadingDay: String?

    public init(api: APIClient) { self.api = api }

    /// Show the week holding `day`; `dayTotal` is that day's calories as the Dashboard has them (nil: unknown).
    public func show(day: String, dayTotal: Double?) async {
        if let w = week, day >= w.weekStart, day <= w.weekEnd {
            let shown = w.thisWeek.first { $0.day == day }?.total
            if dayTotal == nil || shown == nil || Int(dayTotal!.rounded()) == shown! { return }
        }
        if loadingDay == day { return }
        latest += 1
        let mine = latest
        loadingDay = day
        defer { if mine == latest { loadingDay = nil } }
        if week == nil { state = .loading }
        do {
            let w = try await api.send(CaloriesWeekAPI.week(day: day))
            guard mine == latest else { return }
            week = w
            state = .loaded
        } catch let APIError.server(status, _) where status == 404 {
            guard mine == latest else { return }
            week = nil
            state = .needsUpdate // a server from before 0.23.0
        } catch {
            guard mine == latest else { return }
            state = .failed((error as? APIError)?.message ?? error.localizedDescription)
        }
    }
}

/// The comparison line shows with a difference, or to say last week is empty; not while there's no finished day logged
/// in both weeks (the first day of the week). The same rule as the web app.
public func hasCompareLine(_ w: CaloriesWeek) -> Bool { w.summary.diff != nil || !w.lastWeek.contains { $0.logged } }

/// "1,110 less than last week by Friday" (the same finished days); "Nothing logged last week to compare".
/// The same words as the web app (frontend/src/caloriesWeek.ts).
public func compareText(_ w: CaloriesWeek) -> String {
    guard let diff = w.summary.diff else { return "Nothing logged last week to compare" }
    let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    let by = "by \(names[DayMath.weekday(w.compareThrough)])"
    if diff == 0 { return "Same as last week \(by)" }
    return "\(caloriesText(abs(diff))) \(diff < 0 ? "less" : "more") than last week \(by)"
}

/// "1,110"
public func caloriesText(_ n: Int) -> String {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.locale = Locale(identifier: "en_US")
    return f.string(from: NSNumber(value: n)) ?? "\(n)"
}

/// The chart's top (as the web's WeekBars): at least the range and every bar, with a little room, rounded up to 500.
public func weekScaleTop(_ values: [Int], range: TargetRange?) -> Int {
    let most = max(1000, Int((range?.max ?? 0).rounded()), values.max() ?? 0)
    return Int((Double(most) * 1.08 / 500).rounded(.up)) * 500
}

/// "Nov 30 – Dec 6", "Dec 7 – 13"
public func weekRangeText(_ w: CaloriesWeek) -> String { weekRangeText(start: w.weekStart, end: w.weekEnd) }

public func weekRangeText(start: String, end: String) -> String {
    let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    func parts(_ d: String) -> (Int, Int) {
        let p = d.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? (p[1], p[2]) : (1, 1)
    }
    let (m1, d1) = parts(start)
    let (m2, d2) = parts(end)
    return m1 == m2 ? "\(months[m1 - 1]) \(d1) – \(d2)" : "\(months[m1 - 1]) \(d1) – \(months[m2 - 1]) \(d2)"
}
