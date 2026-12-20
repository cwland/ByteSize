import XCTest
@testable import ByteSizeKit

/// Counts the widget reloads the app asks for.
final class FakeWidgetReloader: WidgetReloader, @unchecked Sendable {
    private(set) var count = 0
    func reloadTimelines() { count += 1 }
}

/// Task 5: the widgets reload once per successful log write, after a Health sync that brought something in, on
/// sign-in and sign-out, and when the app finds a new day in the account's time zone.
@MainActor
final class WidgetReloadTests: XCTestCase {
    private let denver = TimeZone(identifier: "America/Denver")!
    private let server = ServerAddress("https://h.test")!
    private let api = APIClient(base: ServerAddress("https://h.test")!, token: { "t" }, session: HTTPStub.session)
    private let fake = FakeWidgetReloader()
    private var stores: [DayStore] = []

    override func tearDown() async throws {
        for days in stores { await days.refreshing?.value }
        stores = []
        try await super.tearDown()
    }

    private func iso(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    private func serveEverything() {
        HTTPStub.requests = []
        HTTPStub.handler = { req in
            let path = req.url?.path() ?? ""
            switch (req.httpMethod ?? "", path) {
            case ("GET", _) where path.hasPrefix("/api/day/"): return .json(200, Fixtures.day)
            case ("GET", "/api/days/logged"): return .json(200, #"{"days":[]}"#)
            case ("DELETE", "/api/log/11"): return .raw(204, contentType: "", body: "")
            case ("PUT", _) where path.hasPrefix("/api/weigh-ins/"):
                return .json(200, #"{"weighIn":{"day":"2026-11-18","weightKg":80,"note":null},"skipped":false}"#)
            case ("GET", "/api/weight"):
                return .json(200, #"{"weighIns":[],"start":null,"latest":null,"goalKg":null,"trendKg":null,"lostKg":null}"#)
            case ("POST", "/api/weigh-ins/health-match"): return .json(200, #"{"matched":0}"#)
            default: return .json(404, #"{"error":"Not found"}"#)
            }
        }
    }

    private func days(now: @escaping () -> Date) -> DayStore {
        let d = DayStore(api: api, timeZone: denver, now: now, widgets: fake)
        stores.append(d)
        return d
    }

    // MARK: new day

    func testNewDayInTheAccountsZoneReloadsOnce() async {
        serveEverything()
        let clock = Clock(iso("2026-11-19T06:00:00Z")) // Nov 18, 11 pm in Denver (already Nov 19 in UTC)
        let s = days { clock.now }
        clock.now = iso("2026-11-19T08:00:00Z") // Nov 19, 1 am in Denver: new day
        await s.dayMayHaveChanged()
        XCTAssertEqual(fake.count, 1)
        await s.dayMayHaveChanged()
        XCTAssertEqual(fake.count, 1, "the same day again isn't a reason")
    }

    func testForegroundOnTheSameDayDoesNotReload() async {
        serveEverything()
        let clock = Clock(iso("2026-11-19T06:00:00Z")) // Nov 18, 11 pm in Denver
        let s = days { clock.now }
        clock.now = iso("2026-11-19T06:50:00Z") // still Nov 18 in Denver, though 00:50 UTC is past UTC midnight
        await s.dayMayHaveChanged()
        XCTAssertEqual(fake.count, 0)
    }

    // MARK: log writes

    func testEditingTheLogReloadsOncePerWrite() async throws {
        serveEverything()
        let s = days { self.iso("2026-11-19T19:00:00Z") }
        await s.select("2026-11-19")
        let log = FoodLogModel(api: api, dayStore: s)
        let entry = try XCTUnwrap(s.day?.entries.first { $0.id == 11 })
        await log.delete(entry)
        XCTAssertEqual(fake.count, 1)
        await s.refreshing?.value
        XCTAssertEqual(fake.count, 1, "the day reloading after the write isn't a second write")
    }

    func testAFailedWriteDoesNotReload() async throws {
        serveEverything()
        let s = days { self.iso("2026-11-19T19:00:00Z") }
        await s.select("2026-11-19")
        let log = FoodLogModel(api: api, dayStore: s)
        let entry = try XCTUnwrap(s.day?.entries.first { $0.id == 11 })
        let base = HTTPStub.handler
        HTTPStub.handler = { req in req.httpMethod == "DELETE" ? .json(404, #"{"error":"Entry not found"}"#) : base(req) }
        await log.delete(entry)
        XCTAssertEqual(fake.count, 0)
    }

    func testPullToRefreshDoesNotReload() async {
        serveEverything()
        let s = days { self.iso("2026-11-19T19:00:00Z") }
        await s.select("2026-11-19")
        await s.reload()
        XCTAssertEqual(fake.count, 0)
    }

    func testAddingFoodReloadsOnce() async throws {
        serveEverything()
        let base = HTTPStub.handler
        HTTPStub.handler = { req in
            if req.httpMethod == "POST", req.url?.path() == "/api/log" {
                return .json(200, #"{"entry":{"id":30,"day":"2026-11-19","meal":"breakfast","name":"Banana","brand":null,"icon":"🍌","servingIndex":0,"unit":"serving","quantity":1,"fraction":1,"servings":[{"label":"1 medium","grams":118}],"nutrients":{"calories":105},"aiEstimated":false,"source":"cache"}}"#)
            }
            return base(req)
        }
        let s = days { self.iso("2026-11-19T15:00:00Z") }
        let m = TrackFoodModel(api: api, dayStore: s, now: { self.iso("2026-11-19T15:00:00Z") })
        let food = try JSONDecoder().decode(Food.self, from: Data(FoodFixtures.banana.utf8))
        let ok = await m.log(food, portion: PortionModel(food: food, meal: .breakfast))
        XCTAssertTrue(ok)
        await s.refreshing?.value
        XCTAssertEqual(fake.count, 1)
    }

    // MARK: sign-in / sign-out

    private func session() -> SessionStore {
        SessionStore(tokens: InMemoryTokenStore(), defaults: UserDefaults(suiteName: "WidgetReload-\(UUID().uuidString)")!,
                     shared: UserDefaults(suiteName: "WidgetReload-shared-\(UUID().uuidString)")!, session: HTTPStub.session, widgets: fake)
    }

    func testSignInAndSignOutReload() async throws {
        HTTPStub.routes(["/api/auth/login": .json(200, #"{"token":"abc","user":\#(AuthServiceTests.userJSON)}"#), "/api/auth/logout": .json(200, "{}")])
        let s = session()
        try await s.signIn(server: server, username: "alex", password: "pw")
        XCTAssertEqual(fake.count, 1)
        await s.signOut()
        XCTAssertEqual(fake.count, 2)
    }

    func testARevokedLoginReloadsSoTheWidgetsDropTheNumbers() async throws {
        HTTPStub.routes(["/api/auth/login": .json(200, #"{"token":"abc","user":\#(AuthServiceTests.userJSON)}"#)])
        let s = session()
        try await s.signIn(server: server, username: "alex", password: "pw")
        HTTPStub.routes(["/api/day/2026-11-19": .json(401, #"{"error":"Not logged in"}"#)])
        _ = try? await s.api?.send(Endpoint<Empty>("GET", "/api/day/2026-11-19"))
        XCTAssertEqual(fake.count, 2)
    }

    func testRestoringASavedLoginDoesNotReload() async {
        HTTPStub.routes(["/api/auth/me": .json(200, #"{"user":\#(AuthServiceTests.userJSON)}"#)])
        let defaults = UserDefaults(suiteName: "WidgetReload-\(UUID().uuidString)")!
        defaults.set("https://h.test", forKey: "serverAddress")
        let tokens = InMemoryTokenStore()
        tokens.write("abc")
        let s = SessionStore(tokens: tokens, defaults: defaults, shared: nil, session: HTTPStub.session, widgets: fake)
        await s.restore()
        XCTAssertEqual(fake.count, 0, "every launch isn't a change")
    }

    // MARK: Health

    func testAHealthSyncThatBroughtSomethingInReloads() async {
        serveEverything()
        let store = FakeHealthStore()
        store.weightList = [HealthWeight(date: iso("2026-11-18T14:10:00Z"), kg: 82.4, fromByteSize: false)]
        let defaults = UserDefaults(suiteName: "WidgetReload-health-\(UUID().uuidString)")!
        let now = iso("2026-11-19T19:00:00Z")
        let sync = HealthSync(api: api, dayStore: days { now }, store: store, defaults: defaults, account: "h|1", now: { now }, widgets: fake)
        await sync.setOn(.weight, true) // syncs once
        XCTAssertEqual(fake.count, 1)
        store.weightList = []
        await sync.syncNow()
        XCTAssertEqual(fake.count, 1, "an up-to-date sync (every foreground) changes nothing")
    }
}
