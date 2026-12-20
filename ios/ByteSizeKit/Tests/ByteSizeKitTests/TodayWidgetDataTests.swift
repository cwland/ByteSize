import XCTest
@testable import ByteSizeKit

final class TodayWidgetDataTests: XCTestCase {
    private var defaults: UserDefaults!
    private let denver = TimeZone(identifier: "America/Denver")!
    private let api = APIClient(base: ServerAddress("https://h.test")!, token: { "t" }, session: HTTPStub.session)

    override func setUp() {
        defaults = UserDefaults(suiteName: "TodayWidgetDataTests-\(UUID().uuidString)")
        defaults.set("7", forKey: "accountId")
        defaults.set("https://h.test", forKey: "serverURL")
        defaults.set("America/Denver", forKey: "timeZone")
    }

    private func json(eaten: Double = 1240, min: String = "1500", max: String = "2000", status: String = #""below""#,
                      toGo: Double = 260, over: Double = 0, shot: String = #"{"day":"2026-12-21","inDays":2}"#) -> String {
        """
        {"day":"2026-12-19","asOf":"2026-12-19T18:00:00.000Z","units":"imperial",
         "calories":{"eaten":\(eaten),"min":\(min),"max":\(max),"status":\(status),"toGo":\(toGo),"over":\(over)},
         "protein_g":{"value":92,"min":110,"max":null},"fiber_g":{"value":18,"min":25,"max":null},"water_ml":{"value":1200,"min":null,"max":null},
         "nextShot":\(shot)}
        """
    }

    private func stats(_ text: String? = nil) throws -> TodayStats {
        try JSONDecoder().decode(TodayStats.self, from: Data((text ?? json()).utf8))
    }

    // MARK: loading

    func testSuccessIsFreshAndSavesTheSnapshotForThisAccount() async throws {
        HTTPStub.routes(["/api/stats/today": .json(200, json())])
        let now = Date(timeIntervalSince1970: 1_796_000_000)
        let state = await loadTodayWidget(api: api, now: now, defaults: defaults)
        XCTAssertEqual(state, .fresh(try stats()))
        let saved = try XCTUnwrap(SharedStore.snapshot(in: defaults))
        XCTAssertEqual(saved.0, try stats())
        XCTAssertEqual(saved.1, now)
        XCTAssertEqual(SharedStore.snapshotAccount(in: defaults), "7")
    }

    func testServerErrorFallsBackToTheSnapshotWithItsTime() async throws {
        let then = Date(timeIntervalSince1970: 1_795_990_000)
        SharedStore.saveSnapshot(try stats(), at: then, in: defaults)
        HTTPStub.routes(["/api/stats/today": .json(500, #"{"error":"Boom"}"#)])
        let state = await loadTodayWidget(api: api, now: Date(), defaults: defaults)
        XCTAssertEqual(state, .stale(try stats(), asOf: then))
    }

    func testServerErrorWithoutASnapshotIsSignedOut() async {
        HTTPStub.routes(["/api/stats/today": .json(500, #"{"error":"Boom"}"#)])
        let state = await loadTodayWidget(api: api, now: Date(), defaults: defaults)
        XCTAssertEqual(state, .signedOut)
    }

    func testUnreachableServerFallsBackToTheSnapshot() async throws {
        SharedStore.saveSnapshot(try stats(), at: Date(timeIntervalSince1970: 5), in: defaults)
        HTTPStub.routes([:])
        HTTPStub.handler = { _ in .fail(.notConnectedToInternet) }
        let state = await loadTodayWidget(api: api, now: Date(), defaults: defaults)
        XCTAssertEqual(state, .stale(try stats(), asOf: Date(timeIntervalSince1970: 5)))
    }

    func testAnotherPersonsSnapshotIsNeverShownAfterAServerError() async throws {
        SharedStore.saveSnapshot(try stats(), at: Date(), in: defaults) // saved while account 7 is in the group
        defaults.set("8", forKey: "accountId") // switched account, snapshot not cleared yet
        HTTPStub.routes(["/api/stats/today": .json(500, #"{"error":"Boom"}"#)])
        let state = await loadTodayWidget(api: api, now: Date(), defaults: defaults)
        XCTAssertEqual(state, .signedOut)
    }

    func testNoApiAndNoAccountIsSignedOutEvenWithASnapshot() async throws {
        SharedStore.saveSnapshot(try stats(), at: Date(), in: defaults)
        defaults.removeObject(forKey: "accountId")
        let state = await loadTodayWidget(api: nil, now: Date(), defaults: defaults)
        XCTAssertEqual(state, .signedOut)
    }

    func testNoApiAfterSignOutIsSignedOut() async throws {
        SharedStore.saveSnapshot(try stats(), at: Date(), in: defaults)
        SharedStore.clear(in: defaults)
        let state = await loadTodayWidget(api: nil, now: Date(), defaults: defaults)
        XCTAssertEqual(state, .signedOut)
    }

    func testNoApiBeforeFirstUnlockShowsTheSnapshotOfTheCurrentAccount() async throws {
        let then = Date(timeIntervalSince1970: 1_795_990_000)
        SharedStore.saveSnapshot(try stats(), at: then, in: defaults)
        let state = await loadTodayWidget(api: nil, now: Date(), defaults: defaults)
        XCTAssertEqual(state, .stale(try stats(), asOf: then))
    }

    func testNoApiWithAnotherAccountsSnapshotIsSignedOut() async throws {
        SharedStore.saveSnapshot(try stats(), at: Date(), in: defaults)
        defaults.set("8", forKey: "accountId")
        let state = await loadTodayWidget(api: nil, now: Date(), defaults: defaults)
        XCTAssertEqual(state, .signedOut)
    }

    func testNoApiAndNoSnapshotIsSignedOut() async {
        let state = await loadTodayWidget(api: nil, now: Date(), defaults: defaults)
        XCTAssertEqual(state, .signedOut)
    }

    // MARK: building the client from the group

    func testWidgetAPIIsNilWithoutServerAccountOrToken() async {
        let tokens = InMemoryTokenStore("abc")
        XCTAssertNotNil(SharedStore.widgetAPI(defaults: defaults, tokens: tokens))
        XCTAssertNil(SharedStore.widgetAPI(defaults: defaults, tokens: InMemoryTokenStore()))
        defaults.removeObject(forKey: "serverURL")
        XCTAssertNil(SharedStore.widgetAPI(defaults: defaults, tokens: tokens))
        defaults.set("https://h.test", forKey: "serverURL")
        defaults.removeObject(forKey: "accountId")
        XCTAssertNil(SharedStore.widgetAPI(defaults: defaults, tokens: tokens))
    }

    // MARK: calories words

    private func cal(_ text: String) throws -> TodayStats { try stats(text) }

    func testHeadlineToGo() throws {
        let h = caloriesHeadline(try cal(json()))
        XCTAssertEqual(h.big, "260"); XCTAssertEqual(h.small, "to go")
    }

    func testHeadlineInRange() throws {
        let h = caloriesHeadline(try cal(json(eaten: 1700, status: #""in""#, toGo: 0)))
        XCTAssertEqual(h.big, "In range"); XCTAssertEqual(h.small, "")
    }

    func testHeadlineOver() throws {
        let h = caloriesHeadline(try cal(json(eaten: 2120, status: #""above""#, toGo: 0, over: 120)))
        XCTAssertEqual(h.big, "120"); XCTAssertEqual(h.small, "over")
    }

    func testHeadlineNoPlan() throws {
        let h = caloriesHeadline(try cal(json(min: "null", max: "null", status: "null", toGo: 0)))
        XCTAssertEqual(h.big, "1,240"); XCTAssertEqual(h.small, "eaten · no plan")
    }

    func testEatenOfText() throws {
        XCTAssertEqual(eatenOfText(try cal(json())), "1,240 eaten of 1,500+")
        XCTAssertEqual(eatenOfText(try cal(json(min: "null", max: "null", status: "null", toGo: 0))), "1,240 eaten")
    }

    func testGramsOfText() throws {
        XCTAssertEqual(gramsOfText(try stats().protein_g), "92 of 110 g")
        XCTAssertEqual(gramsOfText(StatsGauge(value: 92, min: nil, max: nil)), "92 g")
    }

    // MARK: shot line

    private func shot(_ s: String) throws -> TodayStats.NextShot {
        try XCTUnwrap(stats(json(shot: s)).nextShot)
    }

    func testShotLineDays() throws {
        XCTAssertEqual(shotLine(try shot(#"{"day":"2026-12-21","inDays":2}"#), timeZone: denver), "Shot due Mon · 2 days")
        XCTAssertEqual(shotLine(try shot(#"{"day":"2026-12-22","inDays":1}"#), timeZone: denver), "Shot due Tue · 1 day")
        XCTAssertEqual(shotLine(try shot(#"{"day":"2026-12-20","inDays":0}"#), timeZone: denver), "Shot due today")
        XCTAssertEqual(shotLine(try shot(#"{"day":"2026-12-17","inDays":-2}"#), timeZone: denver), "Shot overdue")
    }

    func testNoShotHasNoLine() throws {
        XCTAssertNil(shotLine(try stats(json(shot: "null")).nextShot, timeZone: denver))
    }

    // MARK: as of

    func testAsOfText() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = denver
        let t = cal.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: 20, minute: 50))!
        XCTAssertEqual(asOfText(t, timeZone: denver), "as of 8:50")
    }

    // MARK: refresh dates

    private func denverDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = denver
        return cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func testNextMidnightFrom2350() {
        let now = denverDate(2026, 12, 19, 23, 50)
        let r = nextRefreshDates(now: now, timeZone: denver)
        XCTAssertEqual(r.midnight, denverDate(2026, 12, 20, 0, 0))
        XCTAssertEqual(r.retry, now.addingTimeInterval(30 * 60))
    }

    func testNextMidnightOnTheDayTheClocksSpringForward() {
        let now = denverDate(2027, 3, 14, 12, 0) // DST starts 2027-03-14 at 02:00
        let r = nextRefreshDates(now: now, timeZone: denver)
        XCTAssertEqual(r.midnight, denverDate(2027, 3, 15, 0, 0))
        XCTAssertEqual(r.midnight.timeIntervalSince(now), 12 * 3600)
    }

    func testNextMidnightOnTheDayTheClocksFallBack() {
        let now = denverDate(2027, 11, 7, 0, 30) // DST ends 2027-11-07 at 02:00: a 25-hour day
        let r = nextRefreshDates(now: now, timeZone: denver)
        XCTAssertEqual(r.midnight, denverDate(2027, 11, 8, 0, 0))
        XCTAssertEqual(r.midnight.timeIntervalSince(now), 24.5 * 3600)
    }
}
