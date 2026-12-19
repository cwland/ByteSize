import Foundation

/// What the Eating vs the scale card draws: the weekly trends (oldest first) and the weigh-ins to average per week.
public struct EatingScale: Decodable, Sendable {
    public let weeks: [WeeklyTrend]
    public let weighIns: [WeighIn]
}

/// Loading for the seven chart cards (0.28.0). Each card asks for what the selected day needs; the key says when that
/// is already in hand. An older server (0.27.0) answers with a 404, or with weekly trends that carry no status: both
/// are "Update your server to use this widget".
extension DashboardModel {
    public static let weightTrendWeeks = 16
    public static let eatingWeeks = 12

    // MARK: keys (what a card compares with `value(for:)`)

    /// The first day of the week holding the selected day, from the person's week start
    public var selectedWeekStart: String { dayStore.week(containing: dayStore.selected)[0] }
    public func nutrientWeekKey(_ nutrient: String) -> String { "\(selectedWeekStart)|\(nutrient)" }
    public var caloriesMonthKey: String { String(dayStore.selected.prefix(7)) }
    public var macrosKey: String { dayStore.selected }
    public var stepsWeekKey: String { selectedWeekStart }
    public var weightTrendKey: String { dayStore.selected }
    public var eatingVsScaleKey: String { dayStore.today }
    public var shotCycleKey: String { "cycle" }

    /// Changes whenever the charts' data may be out of date; a card keys its load task on it
    public var chartRevision: Int { dayStore.changes + extraChanges }

    /// Make every chart card load again at its next `show…` (the log, a weigh-in or a shot changed).
    func syncCharts() {
        guard chartRevision != seenChanges else { return }
        seenChanges = chartRevision
        nutrientWeek.invalidate()
        caloriesMonth.invalidate()
        macros.invalidate()
        stepsWeek.invalidate()
        weightTrend.invalidate()
        eatingVsScale.invalidate()
        shotCycle.invalidate()
    }

    // MARK: loads

    public func showNutrientWeek(nutrient: String) async {
        syncCharts()
        let day = dayStore.selected
        await nutrientWeek.show(key: nutrientWeekKey(nutrient)) { try await api.send(StatsAPI.nutrientWeek(day: day, nutrient: nutrient)) }
    }

    public func showCaloriesMonth() async {
        syncCharts()
        let month = caloriesMonthKey
        await caloriesMonth.show(key: month) { try await api.send(StatsAPI.caloriesMonth(month: month)) }
    }

    public func showMacros() async {
        syncCharts()
        let day = dayStore.selected
        await macros.show(key: macrosKey) { try await api.send(StatsAPI.macros(day: day)) }
    }

    public func showStepsWeek() async {
        syncCharts()
        let day = dayStore.selected
        await stepsWeek.show(key: stepsWeekKey) { try await api.send(StatsAPI.stepsWeek(day: day)) }
    }

    public func showWeightTrend() async {
        syncCharts()
        let from = DayMath.add(-7 * Self.weightTrendWeeks, to: dayStore.selected)
        await weightTrend.show(key: weightTrendKey) { try await api.send(StatsAPI.weight(from: from)) }
    }

    public func showEatingVsScale() async {
        syncCharts()
        let from = DayMath.add(-7 * Self.eatingWeeks, to: dayStore.today)
        await eatingVsScale.show(key: eatingVsScaleKey) {
            let trends = try await api.send(StatsAPI.weekly(weeks: Self.eatingWeeks))
            // 0.27.0's weekly trends have no status: the bars couldn't be coloured
            if trends.weeks.contains(where: { $0.status == nil }) { throw APIError.server(status: 404, message: "Update your server") }
            let weight = try await api.send(StatsAPI.weight(from: from))
            return EatingScale(weeks: trends.weeks.sorted { $0.start < $1.start }, weighIns: weight.weighIns)
        }
    }

    public func showShotCycle() async {
        syncCharts()
        await shotCycle.show(key: shotCycleKey) {
            let a = try await api.send(StatsAPI.afterInjection())
            // 0.27.0's after-injection view has no side effects (or next shot)
            if a.sideEffects == nil { throw APIError.server(status: 404, message: "Update your server") }
            return a
        }
    }
}
