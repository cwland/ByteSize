import XCTest
@testable import ByteSizeKit

/// The chart widgets' data (0.28.0): decoding each route, a card's per-key loading, and the words (the web's strings).
@MainActor
final class StatsModelsTests: XCTestCase {
    private let api = APIClient(base: ServerAddress("https://h.test")!, token: { "t" }, session: HTTPStub.session)

    private func serve(_ table: [String: String]) {
        HTTPStub.requests = []
        HTTPStub.handler = { req in
            table[req.url?.path() ?? ""].map { .json(200, $0) } ?? .json(404, #"{"error":"Not found"}"#)
        }
    }

    private func queries(_ path: String) -> [String] {
        HTTPStub.requests.compactMap { $0.request.url?.path() == path ? $0.request.url?.query() : nil }
    }

    // MARK: decoding

    func testDecodesNutrientWeek() async throws {
        serve(["/api/stats/nutrient-week": #"""
        {"weekStart":"2026-11-30","weekEnd":"2026-12-06","today":"2026-12-04","nutrient":"protein_g","moreIsFine":true,
         "range":{"min":100,"max":140},
         "days":[{"day":"2026-11-30","logged":true,"total":96,"rangeMin":100,"rangeMax":140,"status":"below","isToday":false},
                 {"day":"2026-12-01","logged":true,"total":150,"rangeMin":100,"rangeMax":140,"status":"above","isToday":false},
                 {"day":"2026-12-05","logged":false,"total":0,"rangeMin":null,"rangeMax":null,"status":null,"isToday":false}],
         "summary":{"avgPerLoggedDay":123,"loggedDays":2,"daysBelow":1,"daysIn":0,"daysAbove":1},
         "available":[{"nutrient":"calories","avgPerLoggedDay":1624,"status":"in"},{"nutrient":"protein_g","avgPerLoggedDay":123,"status":"in"}]}
        """#])
        let w = try await api.send(StatsAPI.nutrientWeek(day: "2026-12-04", nutrient: "protein_g"))
        XCTAssertTrue(w.moreIsFine)
        XCTAssertEqual(w.range, StatRange(min: 100, max: 140))
        XCTAssertEqual(w.days[1].status, .above)
        XCTAssertNil(w.days[2].status)
        XCTAssertNil(w.days[2].rangeMin)
        XCTAssertEqual(w.summary.daysAbove, 1)
        XCTAssertEqual(w.available.map(\.nutrient), ["calories", "protein_g"])
        XCTAssertEqual(w.available[0].status, .within)
        XCTAssertEqual(queries("/api/stats/nutrient-week"), ["day=2026-12-04&nutrient=protein_g"])
    }

    func testDecodesCaloriesMonth() async throws {
        serve(["/api/stats/calories-month": #"""
        {"month":"2026-12","today":"2026-12-04","days":[{"day":"2026-12-01","logged":true,"total":1410,"status":"below","future":false},{"day":"2026-12-05","logged":false,"total":0,"status":null,"future":true}],
         "summary":{"inRange":2,"under":1,"over":1,"notLogged":0,"daysSoFar":4}}
        """#])
        let m = try await api.send(StatsAPI.caloriesMonth(month: "2026-12"))
        XCTAssertEqual(m.days.map(\.future), [false, true])
        XCTAssertEqual(m.summary.inRange, 2)
        XCTAssertEqual(queries("/api/stats/calories-month"), ["month=2026-12"])
    }

    func testDecodesMacros() async throws {
        serve(["/api/stats/macros": #"""
        {"day":{"calories":1680,"protein_g":120,"carbs_g":170,"fat_g":58,"shares":{"protein":29,"carbs":41,"fat":30},"loggedDays":1},
         "thisWeek":{"calories":0,"protein_g":0,"carbs_g":0,"fat_g":0,"shares":null,"loggedDays":0},
         "lastWeek":{"calories":9230,"protein_g":600,"carbs_g":900,"fat_g":300,"shares":{"protein":26,"carbs":39,"fat":35},"loggedDays":5}}
        """#])
        let m = try await api.send(StatsAPI.macros(day: "2026-12-04"))
        XCTAssertEqual(m.day.shares, MacroSplit.Shares(protein: 29, carbs: 41, fat: 30))
        XCTAssertNil(m.thisWeek.shares)
        XCTAssertEqual(m.lastWeek.loggedDays, 5)
    }

    func testDecodesStepsWeek() async throws {
        serve(["/api/stats/steps-week": #"""
        {"weekStart":"2026-11-30","weekEnd":"2026-12-06","today":"2026-12-04","goalPerDay":8000,
         "days":[{"day":"2026-11-30","steps":9100,"workoutCalories":220,"workouts":1,"isToday":false},{"day":"2026-12-05","steps":null,"workoutCalories":0,"workouts":0,"isToday":false}],
         "summary":{"avgSteps":7400,"daysHit":3,"fullDays":5,"workouts":2,"workoutCalories":450}}
        """#])
        let w = try await api.send(StatsAPI.stepsWeek(day: "2026-12-04"))
        XCTAssertEqual(w.goalPerDay, 8000)
        XCTAssertEqual(w.days[0].steps, 9100)
        XCTAssertNil(w.days[1].steps)
        XCTAssertEqual(stepsGoalText(w), "Goal 8,000/day · 3 of 5 full days hit")
    }

    /// 0.28.0 final review: the server says whether each day hit the exact per-day goal (a monthly 44,281 is 1,428.4 a
    /// day: 1,428 steps is not a hit though the shown goal reads 1,428); an older server's days carry no `hit`.
    func testStepsHitIsTheServersElseStepsAgainstTheGoal() async throws {
        serve(["/api/stats/steps-week": #"""
        {"weekStart":"2026-11-30","weekEnd":"2026-12-06","today":"2026-12-04","goalPerDay":1428,
         "days":[{"day":"2026-11-30","steps":1428,"workoutCalories":0,"workouts":0,"isToday":false,"hit":false},
                 {"day":"2026-12-01","steps":1429,"workoutCalories":0,"workouts":0,"isToday":false,"hit":true},
                 {"day":"2026-12-02","steps":1500,"workoutCalories":0,"workouts":0,"isToday":false},
                 {"day":"2026-12-03","steps":1000,"workoutCalories":0,"workouts":0,"isToday":false},
                 {"day":"2026-12-05","steps":null,"workoutCalories":0,"workouts":0,"isToday":false,"hit":false}],
         "summary":{"avgSteps":1339,"daysHit":1,"fullDays":4,"workouts":0,"workoutCalories":0}}
        """#])
        let w = try await api.send(StatsAPI.stepsWeek(day: "2026-12-04"))
        XCTAssertEqual(w.days[0].hit, false)
        XCTAssertNil(w.days[2].hit, "an older server")
        XCTAssertEqual(w.days.map { w.goalHit($0) }, [false, true, true, false, nil], "no steps: no hit state")
        let noGoal = StepsWeek(weekStart: w.weekStart, weekEnd: w.weekEnd, today: w.today, goalPerDay: nil, days: w.days, summary: w.summary)
        XCTAssertEqual(noGoal.days.map { noGoal.goalHit($0) }, [nil, nil, nil, nil, nil], "no goal: no hit state")
    }

    func testDecodesTodayWithAnOverdueShot() async throws {
        serve(["/api/stats/today": #"""
        {"day":"2026-12-04","asOf":"2026-12-04T18:00:00.000Z","units":"imperial",
         "calories":{"eaten":1680,"min":1500,"max":2000,"status":"in","toGo":320,"over":0},
         "protein_g":{"value":120,"min":100,"max":140},"fiber_g":{"value":18,"min":25,"max":null},"water_ml":{"value":1200,"min":null,"max":null},
         "nextShot":{"day":"2026-12-02","inDays":-2}}
        """#])
        let t = try await api.send(StatsAPI.today(day: "2026-12-04"))
        XCTAssertEqual(t.calories.status, .within)
        XCTAssertEqual(t.calories.toGo, 320)
        XCTAssertNil(t.fiber_g.max)
        XCTAssertEqual(t.nextShot, TodayStats.NextShot(day: "2026-12-02", inDays: -2))
    }

    func testDecodesWeeklyTrendsWithStatus() async throws {
        serve(["/api/trends/weekly": #"""
        {"weeks":[{"start":"2026-11-30","end":"2026-12-06","daysLogged":5,"caloriesInRange":2,
          "avg":{"calories":1624,"protein_g":118,"fiber_g":21,"water_ml":1800},
          "status":{"calories":"in","protein_g":"in","fiber_g":"below","water_ml":null},"weightChangeKg":-0.4},
         {"start":"2026-11-23","end":"2026-11-29","daysLogged":0,"avg":{"calories":null,"protein_g":null,"fiber_g":null,"water_ml":null},"weightChangeKg":null}]}
        """#])
        let t = try await api.send(StatsAPI.weekly(weeks: 12))
        XCTAssertEqual(t.weeks[0].status?.calories, .within)
        XCTAssertEqual(t.weeks[0].status?.fiber_g, .below)
        XCTAssertEqual(t.weeks[0].weightChangeKg, -0.4)
        XCTAssertNil(t.weeks[1].status, "an older server's week has no status")
        XCTAssertNil(t.weeks[1].caloriesInRange)
        XCTAssertEqual(queries("/api/trends/weekly"), ["weeks=12"])
    }

    /// R12: the weeks end with the week holding the asked day
    func testWeeklyTrendsAskForTheDay() async throws {
        serve(["/api/trends/weekly": #"{"weeks":[]}"#])
        _ = try await api.send(StatsAPI.weekly(weeks: 12, day: "2026-11-07"))
        XCTAssertEqual(queries("/api/trends/weekly"), ["weeks=12&day=2026-11-07"])
    }

    func testDecodesAfterInjection() async throws {
        serve(["/api/glp1/after-injection": #"""
        {"enough":true,"days":[{"offset":0,"avgCalories":1500,"avgProtein":90,"daysCounted":4}],
         "sideEffects":[{"nausea":3},{},{},{},{},{},{"fatigue":1.5}],"nextShot":"2026-12-09"}
        """#])
        let a = try await api.send(StatsAPI.afterInjection())
        XCTAssertEqual(a.sideEffects?.count, 7)
        XCTAssertEqual(a.sideEffects?[0]["nausea"], 3)
        XCTAssertEqual(a.nextShot, "2026-12-09")
        serve(["/api/glp1/after-injection": #"{"enough":false,"days":[]}"#])
        let old = try await api.send(StatsAPI.afterInjection())
        XCTAssertNil(old.sideEffects)
        XCTAssertNil(old.nextShot)
    }

    func testWeightHistoryAsksFromADay() {
        XCTAssertEqual(StatsAPI.weight(from: "2026-08-17").query, [URLQueryItem(name: "from", value: "2026-08-17")])
    }

    // MARK: a card's model

    func testSameKeyMakesNoRequestAndANewWeekDoes() async {
        serve(["/api/stats/steps-week": #"{"weekStart":"2026-11-30","weekEnd":"2026-12-06","today":"2026-12-04","goalPerDay":null,"days":[],"summary":{"avgSteps":null,"daysHit":0,"fullDays":0,"workouts":0,"workoutCalories":0}}"#])
        let m = StatsCardModel<StepsWeek>()
        await m.show(key: "2026-11-30") { try await self.api.send(StatsAPI.stepsWeek(day: "2026-12-04")) }
        XCTAssertEqual(m.state, .loaded)
        await m.show(key: "2026-11-30") { try await self.api.send(StatsAPI.stepsWeek(day: "2026-12-01")) }
        XCTAssertEqual(queries("/api/stats/steps-week").count, 1)
        await m.show(key: "2026-12-07") { try await self.api.send(StatsAPI.stepsWeek(day: "2026-12-08")) }
        XCTAssertEqual(queries("/api/stats/steps-week"), ["day=2026-12-04", "day=2026-12-08"])
        m.invalidate()
        await m.show(key: "2026-12-07") { try await self.api.send(StatsAPI.stepsWeek(day: "2026-12-08")) }
        XCTAssertEqual(queries("/api/stats/steps-week").count, 3, "invalidate loads again")
        XCTAssertNotNil(m.value)
    }

    func testAnOlderServerNeedsAnUpdate() async {
        serve([:])
        let m = StatsCardModel<MacrosStats>()
        await m.show(key: "2026-12-04") { try await self.api.send(StatsAPI.macros(day: "2026-12-04")) }
        XCTAssertEqual(m.state, .needsUpdate)
        XCTAssertNil(m.value)
    }

    func testAFailureCanBeTriedAgain() async {
        HTTPStub.requests = []
        HTTPStub.handler = { _ in .json(500, #"{"error":"Boom"}"#) }
        let m = StatsCardModel<MacrosStats>()
        await m.show(key: "k") { try await self.api.send(StatsAPI.macros(day: "2026-12-04")) }
        guard case .failed = m.state else { return XCTFail("expected a failure, got \(m.state)") }
        await m.show(key: "k") { try await self.api.send(StatsAPI.macros(day: "2026-12-04")) }
        XCTAssertEqual(queries("/api/stats/macros").count, 2)
    }

    func testACancelledLoadIsNotAFailureAndTheNextShowLoadsAgain() async {
        serve(["/api/stats/macros": #"{"day":{"calories":0,"protein_g":0,"carbs_g":0,"fat_g":0,"shares":null,"loggedDays":0},"thisWeek":{"calories":0,"protein_g":0,"carbs_g":0,"fat_g":0,"shares":null,"loggedDays":0},"lastWeek":{"calories":0,"protein_g":0,"carbs_g":0,"fat_g":0,"shares":null,"loggedDays":0}}"#])
        let m = StatsCardModel<MacrosStats>()
        await m.show(key: "k") { throw CancellationError() }
        XCTAssertEqual(m.state, .loading, "a cancel is not a failure")
        XCTAssertNil(m.value)
        await m.show(key: "k") { try await self.api.send(StatsAPI.macros(day: "2026-12-04")) }
        XCTAssertEqual(m.state, .loaded, "the same key loads again after a cancel")
        XCTAssertEqual(queries("/api/stats/macros").count, 1)
    }

    func testAShowForTheKeyRunningTakesOverFromACancelledOne() async {
        serve(["/api/stats/macros": #"{"day":{"calories":0,"protein_g":0,"carbs_g":0,"fat_g":0,"shares":null,"loggedDays":0},"thisWeek":{"calories":0,"protein_g":0,"carbs_g":0,"fat_g":0,"shares":null,"loggedDays":0},"lastWeek":{"calories":0,"protein_g":0,"carbs_g":0,"fat_g":0,"shares":null,"loggedDays":0}}"#])
        let m = StatsCardModel<MacrosStats>()
        // the first load is still running when the same key is asked for again (the view's task was restarted)
        let first = Task { await m.show(key: "k") { try await Task.sleep(for: .milliseconds(200)); throw CancellationError() } }
        try? await Task.sleep(for: .milliseconds(30))
        await m.show(key: "k") { try await self.api.send(StatsAPI.macros(day: "2026-12-04")) }
        await first.value
        XCTAssertEqual(m.state, .loaded)
        XCTAssertNotNil(m.value(for: "k"))
    }

    func testFiguresAreOnlyForTheKeyTheyWereLoadedFor() async {
        serve(["/api/stats/steps-week": #"{"weekStart":"2026-11-30","weekEnd":"2026-12-06","today":"2026-12-04","goalPerDay":null,"days":[],"summary":{"avgSteps":null,"daysHit":0,"fullDays":0,"workouts":0,"workoutCalories":0}}"#])
        let m = StatsCardModel<StepsWeek>()
        await m.show(key: "2026-11-30") { try await self.api.send(StatsAPI.stepsWeek(day: "2026-12-04")) }
        XCTAssertNotNil(m.value(for: "2026-11-30"))
        var during: StepsWeek?? = nil
        await m.show(key: "2026-12-07") {
            during = .some(m.value(for: "2026-12-07"))
            return try await self.api.send(StatsAPI.stepsWeek(day: "2026-12-08"))
        }
        XCTAssertNil(during!, "nothing for the new week while it loads")
        XCTAssertNil(m.value(for: "2026-11-30"), "last week's figures are not this week's")
        XCTAssertNotNil(m.value(for: "2026-12-07"))
    }

    // MARK: words

    func testCountsText() {
        XCTAssertEqual(countsText(inRange: 2, under: 2, above: 1), "2 in range · 2 under · 1 above")
        XCTAssertEqual(countsText(inRange: 0, under: 2, above: 0), "2 under")
        XCTAssertEqual(countsText(inRange: 3, under: 0, above: 1, overWord: "over"), "3 in range · 1 over")
        XCTAssertEqual(countsText(inRange: 0, under: 0, above: 0), "")
    }

    func testStepsGoalText() {
        XCTAssertEqual(stepsGoalText(goal: 8000, daysHit: 3, fullDays: 5), "Goal 8,000/day · 3 of 5 full days hit")
        XCTAssertEqual(stepsGoalText(goal: nil, daysHit: 0, fullDays: 0), "No steps goal")
        XCTAssertEqual(stepsGoalText(goal: 8000, daysHit: 0, fullDays: 0), "Goal 8,000/day")
        XCTAssertEqual(stepsGoalText(goal: 10000, daysHit: 0, fullDays: 2), "Goal 10,000/day · 0 of 2 full days hit")
    }

    func testGoalDateText() {
        XCTAssertEqual(goalDateText(earliest: "2027-04-12", latest: "2027-05-03"), "Apr 12 – May 3, 2027")
        XCTAssertEqual(goalDateText(earliest: "2026-12-20", latest: "2027-01-23"), "Dec 20, 2026 – Jan 23, 2027")
    }
}
