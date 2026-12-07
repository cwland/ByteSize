import XCTest
@testable import ByteSizeKit

/// The weekly calorie widgets (2026-12-04): GET /api/stats/calories-week, worded and kept per week.
@MainActor
final class CaloriesWeekModelTests: XCTestCase {
    private let api = APIClient(base: ServerAddress("https://h.test")!, token: { "t" }, session: HTTPStub.session)

    /// The mockup week (Mon Nov 30 – Sun Dec 6, today Friday Dec 4), as the server sends it.
    static let week = #"""
    {"weekStart":"2026-11-30","weekEnd":"2026-12-06","today":"2026-12-04","compareThrough":"2026-12-04",
     "range":{"min":1500,"max":2000},
     "thisWeek":[
      {"day":"2026-11-30","logged":true,"total":1160,"status":"below","byMeal":{"breakfast":320,"lunch":180,"dinner":520,"snacks":140},"rangeMin":1500,"rangeMax":2000},
      {"day":"2026-12-01","logged":true,"total":1410,"status":"below","byMeal":{"breakfast":290,"lunch":210,"dinner":820,"snacks":90},"rangeMin":1500,"rangeMax":2000},
      {"day":"2026-12-02","logged":true,"total":1740,"status":"in","byMeal":{"breakfast":340,"lunch":460,"dinner":560,"snacks":380},"rangeMin":1500,"rangeMax":2000},
      {"day":"2026-12-03","logged":true,"total":2130,"status":"above","byMeal":{"breakfast":300,"lunch":520,"dinner":1060,"snacks":250},"rangeMin":1500,"rangeMax":2000},
      {"day":"2026-12-04","logged":true,"total":1680,"status":"in","byMeal":{"breakfast":310,"lunch":640,"dinner":610,"snacks":120},"rangeMin":1500,"rangeMax":2000},
      {"day":"2026-12-05","logged":false,"total":0,"status":null,"byMeal":{"breakfast":0,"lunch":0,"dinner":0,"snacks":0},"rangeMin":null,"rangeMax":null},
      {"day":"2026-12-06","logged":false,"total":0,"status":null,"byMeal":{"breakfast":0,"lunch":0,"dinner":0,"snacks":0},"rangeMin":null,"rangeMax":null}],
     "lastWeek":[{"day":"2026-11-23","logged":true,"total":1620},{"day":"2026-11-24","logged":true,"total":1880},{"day":"2026-11-25","logged":true,"total":1950},{"day":"2026-11-26","logged":true,"total":1540},{"day":"2026-11-27","logged":true,"total":2240},{"day":"2026-11-28","logged":true,"total":1720},{"day":"2026-11-29","logged":true,"total":2310}],
     "summary":{"total":8120,"avgPerLoggedDay":1624,"loggedDays":5,"thisWeekToDate":8120,"lastWeekToDate":9230,"diff":-1110,
      "daysUnder":2,"daysInRange":2,"daysOver":1,"lastWeekAvg":1846,
      "meals":[{"meal":"breakfast","total":1560,"avgPerLoggedDay":312,"share":19},{"meal":"lunch","total":2010,"avgPerLoggedDay":402,"share":25},
               {"meal":"dinner","total":3570,"avgPerLoggedDay":714,"share":44},{"meal":"snacks","total":980,"avgPerLoggedDay":196,"share":12}]}}
    """#

    private func serve(_ status: Int = 200, _ body: String = CaloriesWeekModelTests.week) {
        HTTPStub.requests = []
        HTTPStub.handler = { req in
            req.url?.path() == "/api/stats/calories-week" ? .json(status, body) : .json(404, #"{"error":"Not found"}"#)
        }
    }

    private var weekRequests: [String] {
        HTTPStub.requests.compactMap { r in r.request.url?.path() == "/api/stats/calories-week" ? r.request.url?.query() : nil }
    }

    func testDecodesTheWeek() async throws {
        serve()
        let w = try await api.send(CaloriesWeekAPI.week(day: "2026-12-04"))
        XCTAssertEqual(w.summary.total, 8120)
        XCTAssertEqual(w.summary.avgPerLoggedDay, 1624)
        XCTAssertEqual(w.thisWeek[2].status, .within)
        XCTAssertEqual(w.thisWeek[3].status, .above)
        XCTAssertNil(w.thisWeek[5].status)
        XCTAssertEqual(w.thisWeek[1].byMeal.dinner, 820)
        XCTAssertEqual(w.summary.meals.map(\.share), [19, 25, 44, 12])
        XCTAssertEqual(w.range, TargetRange(min: 1500, max: 2000))
        XCTAssertEqual(weekRequests, ["day=2026-12-04"])
    }

    func testCompareText() throws {
        let w = try JSONDecoder().decode(CaloriesWeek.self, from: Data(Self.week.utf8))
        XCTAssertEqual(compareText(w), "1,110 less than last week by Friday")
        XCTAssertEqual(compareText(w.with(diff: 240)), "240 more than last week by Friday")
        XCTAssertEqual(compareText(w.with(diff: 0)), "Same as last week by Friday")
    }

    func testWithNothingToCompareItSaysWhy() throws {
        func text(_ json: String) throws -> String { compareText(try JSONDecoder().decode(CaloriesWeek.self, from: Data(json.utf8)).with(diff: nil)) }
        func on(_ today: String, _ json: String = CaloriesWeekModelTests.week) -> String { json.replacingOccurrences(of: #""today":"2026-12-04""#, with: "\"today\":\"\(today)\"") }
        XCTAssertEqual(try text(on("2026-11-30")), "First day of the week. Comparison starts tomorrow.")
        XCTAssertEqual(try text(Self.week), "No matching days to compare yet")
        XCTAssertEqual(try text(on("2026-12-20")), "No matching days to compare") // a past week
        let firstUnlogged = Self.week.replacingOccurrences(of: #""logged":true,"total":1620}"#, with: #""logged":false,"total":0}"#)
        XCTAssertEqual(try text(on("2026-11-30", firstUnlogged)), "No matching days to compare yet")
        let empty = Self.week.replacingOccurrences(of: #""logged":true,"total":(1620|1880|1950|1540|2240|1720|2310)\}"#, with: #""logged":false,"total":0}"#, options: .regularExpression)
        XCTAssertEqual(try text(on("2026-11-30", empty)), "No food logged last week to compare with")
    }

    func testChartTopLeavesRoomAboveTheRangeAndEveryBar() {
        XCTAssertEqual(weekScaleTop([1160, 2130, 2310], range: TargetRange(min: 1500, max: 2000)), 2500)
        XCTAssertEqual(weekScaleTop([0, 0], range: nil), 1500) // at least 1,000 with room
        XCTAssertEqual(weekScaleTop([3100], range: TargetRange(min: 1500, max: 2000)), 3500)
    }

    func testWeekDates() throws {
        let w = try JSONDecoder().decode(CaloriesWeek.self, from: Data(Self.week.utf8))
        XCTAssertEqual(weekRangeText(w), "Nov 30 – Dec 6")
        XCTAssertEqual(weekRangeText(start: "2026-12-07", end: "2026-12-13"), "Dec 7 – 13")
    }

    func testTheBiggestMeal() throws {
        let w = try JSONDecoder().decode(CaloriesWeek.self, from: Data(Self.week.utf8))
        XCTAssertEqual(w.summary.biggestMeal, "dinner")
    }

    func testMovingWithinTheWeekKeepsIt() async {
        serve()
        let m = CaloriesWeekModel(api: api)
        await m.show(day: "2026-12-04", dayTotal: 1680)
        XCTAssertEqual(m.state, .loaded)
        await m.show(day: "2026-12-01", dayTotal: 1410)
        XCTAssertEqual(weekRequests.count, 1, "the same week isn't asked for again")
        await m.show(day: "2026-12-08", dayTotal: nil)
        XCTAssertEqual(weekRequests, ["day=2026-12-04", "day=2026-12-08"], "another week is")
    }

    func testAChangedDayReloadsTheWeek() async {
        serve()
        let m = CaloriesWeekModel(api: api)
        await m.show(day: "2026-12-04", dayTotal: 1680)
        await m.show(day: "2026-12-04", dayTotal: 1930) // food was logged
        XCTAssertEqual(weekRequests.count, 2)
    }

    func testAnOlderServerAsksForAnUpdate() async {
        serve(404, #"{"error":"Not found"}"#)
        let m = CaloriesWeekModel(api: api)
        await m.show(day: "2026-12-04", dayTotal: nil)
        XCTAssertEqual(m.state, .needsUpdate)
        XCTAssertNil(m.week)
    }
}

extension CaloriesWeek {
    /// The same week with another difference from last week (for wording tests).
    func with(diff: Int?) -> CaloriesWeek {
        var copy = self
        copy.summary.diff = diff
        return copy
    }
}
