import XCTest
@testable import ByteSizeKit

@MainActor
final class DashboardModelTests: XCTestCase {
    private let denver = TimeZone(identifier: "America/Denver")!
    private let api = APIClient(base: ServerAddress("https://h.test")!, token: { "t" }, session: HTTPStub.session)
    private let noon = ISO8601DateFormatter().date(from: "2026-11-19T19:00:00Z")!

    /// A small server: settings, layout, weight, GLP-1, badges, a day, and the writes.
    private func serve(layout: String = #"{"layout":null}"#, glp1On: Bool = true, weightError: Bool = false, extraSettings: String = "") {
        HTTPStub.requests = []
        HTTPStub.handler = { req in
            switch (req.httpMethod ?? "", req.url?.path() ?? "") {
            case ("GET", "/api/settings/me"): return .json(200, #"{\#(extraSettings)"waterButtonsMl":[237,473],"weekStart":0,"glp1On":\#(glp1On)}"#)
            case ("GET", "/api/layouts/ios"): return .json(200, layout)
            case ("PUT", "/api/layouts/ios"): return .json(200, #"{"layout":{"version":1,"columns":[[]]}}"#)
            case ("GET", "/api/weight"): return .json(200, #"{"weighIns":[{"day":"2026-11-12","weightKg":83.0,"trendKg":83.1},{"day":"2026-11-19","weightKg":82.28,"trendKg":82.6}],"latest":{"day":"2026-11-19","weightKg":82.28},"goalKg":75}"#)
            case ("PUT", _) where req.url!.path().hasPrefix("/api/weigh-ins/"):
                return weightError ? .json(400, #"{"error":"Invalid request","details":[{"path":"weightKg","message":"Enter a weight between 30 and 350 kg"}]}"#) : .json(200, #"{"weighIn":{}}"#)
            case ("GET", "/api/glp1"): return .json(200, #"{"settings":null,"lastShot":{"day":"2026-11-13","medication":"Zepbound","doseMg":5,"site":"abdomen_left"},"nextDue":"2026-11-20","status":"upcoming","overdueDays":0,"suggestedSite":"abdomen_right"}"#)
            case ("PUT", _) where req.url!.path().hasPrefix("/api/glp1/shots/"): return .json(200, #"{"ok":true}"#)
            case ("GET", "/api/badges"): return .json(200, #"{"badges":[{"id":"first_weigh_in","earnedOn":"2026-11-02"},{"id":"lost_5","earnedOn":"2026-11-15"},{"id":"halfway","earnedOn":null},{"id":"streak_7","earnedOn":"2026-11-10"},{"id":"streak_14","earnedOn":"2026-11-17"},{"id":"streak_30","earnedOn":"2026-11-18"}]}"#)
            case ("GET", "/api/days/logged"): return .json(200, #"{"days":[]}"#)
            case ("GET", _) where req.url!.path().hasPrefix("/api/day/"): return .json(200, Fixtures.day)
            case ("POST", "/api/log"): return .json(200, #"{"entry":{"id":99,"day":"2026-11-19","meal":"supplements","name":"Water","brand":null,"icon":"💧","servingIndex":0,"unit":"ml","quantity":237,"fraction":1,"servings":[],"nutrients":{"water_ml":237},"aiEstimated":false,"source":"water"}}"#)
            default: return .json(404, #"{"error":"Not found"}"#)
            }
        }
    }

    private func model(units: Units = .imperial) -> (DashboardModel, DayStore) {
        let days = DayStore(api: api, timeZone: denver, now: { self.noon })
        return (DashboardModel(api: api, dayStore: days, units: units), days)
    }

    private func requests(_ method: String, _ path: String) -> [HTTPStub.Recorded] {
        HTTPStub.requests.filter { $0.request.httpMethod == method && $0.request.url?.path() == path }
    }

    private let chartWidgets: [DashboardWidget] = [.nutrientWeek, .weightTrend, .eatingVsScale, .shotCycle, .caloriesMonth, .macroSplit, .stepsWeek]

    /// 0.27.0's weekly trends already carry caloriesInRange and status (and ignore `day`), so Eating vs the scale works
    /// there; its after-injection view has no side effects: "Update your server"
    func testAnOlderServerNeedsAnUpdateForShotCycleButNotEatingVsScale() async {
        HTTPStub.requests = []
        HTTPStub.handler = { req in
            switch req.url?.path() ?? "" {
            case "/api/trends/weekly": return .json(200, #"{"weeks":[{"start":"2026-11-15","end":"2026-11-21","daysLogged":3,"caloriesInRange":2,"avg":{"calories":1700,"protein_g":100,"fiber_g":20,"water_ml":1500},"status":{"calories":"in","protein_g":"below","fiber_g":"in","water_ml":null},"weightChangeKg":null}]}"#)
            case "/api/weight": return .json(200, #"{"weighIns":[],"latest":null,"goalKg":null}"#)
            case "/api/glp1/after-injection": return .json(200, #"{"enough":true,"days":[]}"#)
            default: return .json(404, #"{"error":"Not found"}"#)
            }
        }
        let (m, _) = model()
        await m.showEatingVsScale()
        await m.showShotCycle()
        XCTAssertEqual(m.eatingVsScale.state, .loaded)
        XCTAssertEqual(m.eatingVsScale.value?.weeks.first?.status?.calories, .within)
        XCTAssertEqual(m.shotCycle.state, .needsUpdate)
        await m.showMacros()
        XCTAssertEqual(m.macros.state, .needsUpdate, "a 404")
    }

    func testEatingVsScaleListsTheWeeksOldestFirst() async {
        HTTPStub.requests = []
        HTTPStub.handler = { req in
            switch req.url?.path() ?? "" {
            case "/api/trends/weekly": return .json(200, #"{"weeks":[{"start":"2026-11-15","end":"2026-11-21","daysLogged":3,"caloriesInRange":1,"avg":{"calories":1700,"protein_g":100,"fiber_g":20,"water_ml":1500},"status":{"calories":"in"},"weightChangeKg":null},{"start":"2026-11-08","end":"2026-11-14","daysLogged":0,"caloriesInRange":0,"avg":{"calories":null,"protein_g":null,"fiber_g":null,"water_ml":null},"status":{},"weightChangeKg":null}]}"#)
            case "/api/weight": return .json(200, #"{"weighIns":[{"day":"2026-11-10","weightKg":84,"trendKg":84}],"latest":null,"goalKg":null}"#)
            default: return .json(404, #"{"error":"Not found"}"#)
            }
        }
        let (m, _) = model()
        await m.showEatingVsScale()
        XCTAssertEqual(m.eatingVsScale.value?.weeks.map(\.start), ["2026-11-08", "2026-11-15"])
        XCTAssertEqual(m.eatingVsScale.value?.weighIns.count, 1)
        XCTAssertNil(m.eatingNewestLabel(m.eatingVsScale.value!.weeks.last!), "this week: \"This wk\"")
    }

    /// R12: the card shows the 12 weeks up to the selected day, with the weigh-ins of exactly those weeks, and loads
    /// again for another day
    func testEatingVsScaleFollowsTheSelectedDay() async {
        serve()
        let base = HTTPStub.handler
        HTTPStub.handler = { req in
            req.url?.path() == "/api/trends/weekly"
                ? .json(200, #"{"weeks":[{"start":"2026-11-01","end":"2026-11-07","daysLogged":1,"caloriesInRange":1,"avg":{"calories":1700,"protein_g":100,"fiber_g":20,"water_ml":1500},"status":{"calories":"in"},"weightChangeKg":null},{"start":"2026-08-16","end":"2026-08-22","daysLogged":0,"caloriesInRange":0,"avg":{"calories":null,"protein_g":null,"fiber_g":null,"water_ml":null},"status":{},"weightChangeKg":null}]}"#)
                : base(req)
        }
        let (m, days) = model()
        await days.select("2026-11-05")
        await m.showEatingVsScale()
        XCTAssertEqual(m.eatingVsScaleKey, "2026-11-05")
        XCTAssertNotNil(m.eatingVsScale.value(for: "2026-11-05"))
        let trends = requests("GET", "/api/trends/weekly").compactMap { $0.request.url?.query() }
        XCTAssertEqual(trends, ["weeks=12&day=2026-11-05"])
        XCTAssertEqual(requests("GET", "/api/weight").last?.request.url?.query(), "from=2026-08-16&to=2026-11-07")
        await days.select("2026-11-19")
        await m.showEatingVsScale()
        XCTAssertEqual(requests("GET", "/api/trends/weekly").last?.request.url?.query(), "weeks=12&day=2026-11-19")
        XCTAssertNotNil(m.eatingVsScale.value(for: "2026-11-19"), "keyed on the new day")
        XCTAssertNil(m.eatingVsScale.value(for: "2026-11-05"))
        let newest = m.eatingVsScale.value(for: "2026-11-19")!.weeks.last!
        XCTAssertEqual(m.eatingNewestLabel(newest), "2026-11-01", "a week that ended before today is named by its start")
    }

    /// A write to the log (the day reloads) makes every chart card load again at its next show
    func testALogWriteMakesTheChartsLoadAgain() async {
        serve()
        HTTPStub.requests = []
        let base = HTTPStub.handler
        HTTPStub.handler = { req in
            req.url?.path() == "/api/stats/macros" ? .json(200, #"{"day":{"calories":0,"protein_g":0,"carbs_g":0,"fat_g":0,"shares":null,"loggedDays":0},"thisWeek":{"calories":0,"protein_g":0,"carbs_g":0,"fat_g":0,"shares":null,"loggedDays":0},"lastWeek":{"calories":0,"protein_g":0,"carbs_g":0,"fat_g":0,"shares":null,"loggedDays":0}}"#) : base(req)
        }
        let (m, days) = model()
        await m.showMacros()
        await m.showMacros()
        XCTAssertEqual(requests("GET", "/api/stats/macros").count, 1)
        await days.reload()
        await m.showMacros()
        XCTAssertEqual(requests("GET", "/api/stats/macros").count, 2, "the day was reloaded after a write")
        days.invalidate("2026-11-18") // a copy or move into another day
        await m.showMacros()
        XCTAssertEqual(requests("GET", "/api/stats/macros").count, 3)
    }

    /// Loading the same weight and shots again (launch, pull to refresh) doesn't restart the chart cards; a change does
    func testChartsRestartOnlyWhenWeightOrShotsReallyChanged() async {
        serve()
        let (m, _) = model()
        await m.load()
        let first = m.chartRevision
        await m.load()
        XCTAssertEqual(m.chartRevision, first, "the same figures again are not a change")
        let base = HTTPStub.handler
        HTTPStub.handler = { req in
            req.url?.path() == "/api/weight" ? .json(200, #"{"weighIns":[{"day":"2026-11-19","weightKg":81.0,"trendKg":81.5}],"latest":{"day":"2026-11-19","weightKg":81.0},"goalKg":75}"#) : base(req)
        }
        await m.reloadWeight()
        XCTAssertEqual(m.chartRevision, first + 1, "a new weigh-in is")
    }

    func testChartWidgetIdsAndHeadings() {
        XCTAssertEqual(chartWidgets.map(\.rawValue), ["nutrient-week", "weight-trend", "eating-vs-scale", "shot-cycle", "calories-month", "macro-split", "steps-week"])
        XCTAssertEqual(chartWidgets.map(\.section), ["Nutrients", "Weight", "Weight", "GLP-1", "Consistency", "Macros", "Activity"])
        XCTAssertTrue(chartWidgets.allSatisfy { !DashboardWidget.defaults.contains($0) })
    }

    func testDefaultLayout() async {
        serve()
        let (m, _) = model()
        await m.load()
        XCTAssertEqual(m.widgets, DashboardWidget.defaults)
        XCTAssertFalse(m.widgets.contains(.caloriesWeekCompare), "the weekly calorie widgets are opt-in")
        XCTAssertEqual(m.hidden, [.caloriesWeekCompare, .caloriesWeekByMeal, .nutrientWeek, .weightTrend, .eatingVsScale, .shotCycle, .caloriesMonth, .macroSplit, .stepsWeek])
        XCTAssertTrue(chartWidgets.allSatisfy { !m.widgets.contains($0) }, "the chart widgets are opt-in")
        XCTAssertEqual(m.waterButtonsMl, [237, 473])
        XCTAssertEqual(m.weight?.latest?.weightKg, 82.28)
        XCTAssertEqual(m.glp1?.suggestedSite, "abdomen_right")
    }

    func testShotsHiddenByDefaultWithoutGlp1() async {
        serve(glp1On: false)
        let (m, _) = model()
        await m.load()
        XCTAssertFalse(m.widgets.contains(.shots))
        XCTAssertEqual(m.hidden, [.shots, .caloriesWeekCompare, .caloriesWeekByMeal, .nutrientWeek, .weightTrend, .eatingVsScale, .shotCycle, .caloriesMonth, .macroSplit, .stepsWeek])
        XCTAssertNil(m.glp1)
    }

    func testSavedLayoutDropsUnknownIds() async {
        serve(layout: #"{"layout":{"version":1,"columns":[["water","overview","food"]]}}"#)
        let (m, _) = model()
        await m.load()
        XCTAssertEqual(m.widgets, [.water, .overview])
        XCTAssertEqual(m.hidden, [.calendar, .weight, .streak, .badges, .shots, .caloriesWeekCompare, .caloriesWeekByMeal, .nutrientWeek, .weightTrend, .eatingVsScale, .shotCycle, .caloriesMonth, .macroSplit, .stepsWeek])
    }

    func testEditAndSave() async throws {
        serve()
        let (m, _) = model()
        await m.load()
        m.startEditing()
        XCTAssertTrue(m.editing)
        m.remove(.badges)
        m.move(from: IndexSet(integer: 1), to: 0) // overview to the top
        m.add(.badges)
        await m.finishEditing()
        XCTAssertFalse(m.editing)
        XCTAssertEqual(m.widgets, [.overview, .calendar, .water, .weight, .streak, .shots, .badges])
        let put = try XCTUnwrap(requests("PUT", "/api/layouts/ios").last)
        XCTAssertEqual(put.json?["version"] as? Int, 1)
        XCTAssertEqual(put.json?["columns"] as? [[String]], [["overview", "calendar", "water", "weight", "streak", "shots", "badges"]])
    }

    func testCancelEditing() async {
        serve()
        let (m, _) = model()
        await m.load()
        m.startEditing()
        m.remove(.water)
        m.cancelEditing()
        XCTAssertEqual(m.widgets, DashboardWidget.defaults)
        XCTAssertTrue(requests("PUT", "/api/layouts/ios").isEmpty)
    }

    func testAddWaterLogsToTheSelectedDayAndReloads() async throws {
        serve()
        let (m, days) = model()
        await days.select("2026-11-18")
        HTTPStub.requests = []
        await m.addWater(ml: 237)
        let post = try XCTUnwrap(requests("POST", "/api/log").first)
        XCTAssertEqual(post.json?["water_ml"] as? Int, 237)
        XCTAssertEqual(post.json?["day"] as? String, "2026-11-18")
        XCTAssertFalse(requests("GET", "/api/day/2026-11-18").isEmpty, "the day reloads")
    }

    func testLogWeightConvertsFromPounds() async throws {
        serve()
        let (m, _) = model(units: .imperial)
        try await m.logWeight(display: 181.4)
        let put = try XCTUnwrap(requests("PUT", "/api/weigh-ins/2026-11-19").first)
        XCTAssertEqual(try XCTUnwrap(put.json?["weightKg"] as? Double), 82.28, accuracy: 0.01)
        XCTAssertFalse(requests("GET", "/api/weight").isEmpty, "weight reloads")
    }

    func testLogWeightErrorIsShown() async {
        serve(weightError: true)
        let (m, _) = model()
        do {
            try await m.logWeight(display: 10)
            XCTFail("should throw")
        } catch {
            XCTAssertEqual((error as? APIError)?.message, "Enter a weight between 30 and 350 kg")
        }
    }

    func testLogShotOnTodayAndReload() async throws {
        serve()
        let (m, days) = model()
        await m.load()
        await days.select("2026-11-17") // looking at another day: the shot is still today's
        HTTPStub.requests = []
        let view = try XCTUnwrap(m.glp1)
        let form = ShotForm(view: view, today: days.today)
        form.site = "abdomen_right"
        try await m.logShot(form)
        let put = try XCTUnwrap(requests("PUT", "/api/glp1/shots/2026-11-19").first)
        XCTAssertEqual(put.json?["site"] as? String, "abdomen_right")
        XCTAssertFalse(requests("GET", "/api/glp1").isEmpty)
    }

    func testBadgesNewestEarnedFirstAtMostFour() async {
        serve()
        let (m, _) = model()
        await m.load()
        XCTAssertEqual(m.badges.map(\.id), ["streak_30", "streak_14", "lost_5", "streak_7"])
    }

    func testNoWaterOnAFutureDay() async {
        serve()
        let (m, days) = model()
        await days.select("2026-11-20")
        HTTPStub.requests = []
        await m.addWater(ml: 237)
        XCTAssertTrue(requests("POST", "/api/log").isEmpty)
    }

    func testLoadAppliesMealWindowsToTheDayStore() async {
        serve(extraSettings: #""mealWindows":{"breakfast":"09:00","lunch":"13:00","snacks":"16:30","dinner":"20:00"},"#)
        let (m, days) = model()
        await m.load()
        XCTAssertEqual(days.mealWindows, MealWindows(breakfast: "09:00", lunch: "13:00", snacks: "16:30", dinner: "20:00"))
    }

    func testLoadAppliesDateFormatToTheDayStore() async {
        serve(extraSettings: #""dateFormat":"dmy-dot","#)
        let (m, days) = model()
        await m.load()
        XCTAssertEqual(days.dateFormat, .dmyDot)
    }
}
