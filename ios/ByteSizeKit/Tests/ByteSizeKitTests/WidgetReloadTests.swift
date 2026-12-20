import XCTest
@testable import ByteSizeKit

/// Counts the widget reloads the app asks for.
final class FakeWidgetReloader: WidgetReloader, @unchecked Sendable {
    private(set) var count = 0
    func reloadTimelines() { count += 1 }
    func reset() { count = 0 }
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

    nonisolated private static let settingsJSON = #"{"mealWindows":{"breakfast":"10:30","lunch":"14:30","snacks":"17:00","dinner":"21:00"},"waterButtonsMl":[237,473],"weekStart":0,"dateFormat":"weekday-long-month-short","glp1On":true}"#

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
            case ("POST", "/api/log"): return .json(200, #"{"entry":{"id":99,"day":"2026-11-19","meal":"supplements","name":"Water","brand":null,"icon":"💧","servingIndex":0,"unit":"ml","quantity":237,"fraction":1,"servings":[],"nutrients":{"water_ml":237},"aiEstimated":false,"source":"water"}}"#)
            case ("GET", "/api/glp1"): return .json(200, #"{"settings":null,"lastShot":{"day":"2026-11-13","medication":"Zepbound","doseMg":5,"site":"abdomen_left"},"nextDue":"2026-11-20","status":"upcoming","overdueDays":0,"suggestedSite":"abdomen_right"}"#)
            case ("PUT", _) where path.hasPrefix("/api/glp1/shots/"): return .json(200, #"{"ok":true}"#)
            case ("PUT", _) where path.hasPrefix("/api/steps/"): return .json(200, #"{"day":"x","steps":1,"stepsSource":"health"}"#)
            case ("GET", "/api/settings/me"): return .json(200, WidgetReloadTests.settingsJSON)
            case ("PUT", "/api/settings/me"):
                let body = HTTPStub.requests.last?.body ?? Data()
                var json = (try? JSONSerialization.jsonObject(with: body) as? [String: Any]) ?? [:]
                json["glp1On"] = false
                return .json(200, String(decoding: (try? JSONSerialization.data(withJSONObject: json)) ?? Data(), as: UTF8.self))
            case ("PATCH", "/api/profile"):
                return .json(200, #"{"user":\#(AuthServiceTests.userJSON.replacingOccurrences(of: #""units":"imperial""#, with: #""units":"metric""#))}"#)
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

    private func restoringStore(_ defaults: UserDefaults, shared: UserDefaults, userJSON: String = AuthServiceTests.userJSON) -> SessionStore {
        HTTPStub.routes(["/api/auth/me": .json(200, #"{"user":\#(userJSON)}"#)])
        return SessionStore(tokens: { let t = InMemoryTokenStore(); t.write("abc"); return t }(), defaults: defaults, shared: shared, session: HTTPStub.session, widgets: fake)
    }

    func testFirstRestoreAfterAnUpdateReloadsOnceThenQuietUntilSomethingChanges() async {
        let defaults = UserDefaults(suiteName: "WidgetReload-\(UUID().uuidString)")!
        defaults.set("https://h.test", forKey: "serverAddress")
        let shared = UserDefaults(suiteName: "WidgetReload-shared-\(UUID().uuidString)")!
        await restoringStore(defaults, shared: shared).restore() // 0.28.0 -> 1.0.0: the group is empty
        XCTAssertEqual(fake.count, 1, "a widget added before the first launch can sign in now")
        await restoringStore(defaults, shared: shared).restore()
        XCTAssertEqual(fake.count, 1, "an unchanged launch isn't a change")
        let newYork = AuthServiceTests.userJSON.replacingOccurrences(of: "America/Denver", with: "America/New_York")
        await restoringStore(defaults, shared: shared, userJSON: newYork).restore() // changed on the web
        XCTAssertEqual(fake.count, 2)
        XCTAssertEqual(shared.string(forKey: "timeZone"), "America/New_York")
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

    func testSameStepsAgainDoNotReloadButChangedStepsDo() async {
        serveEverything()
        let store = FakeHealthStore()
        store.steps = ["2026-11-18": 8123, "2026-11-19": 2400]
        let defaults = UserDefaults(suiteName: "WidgetReload-steps-\(UUID().uuidString)")!
        let now = iso("2026-11-19T19:00:00Z")
        let sync = HealthSync(api: api, dayStore: days { now }, store: store, defaults: defaults, account: "h|1", now: { now }, widgets: fake)
        await sync.setOn(.steps, true)
        XCTAssertEqual(fake.count, 1)
        await sync.syncNow() // every foreground resends the same totals
        await sync.syncNow()
        XCTAssertEqual(fake.count, 1, "the same steps again changed nothing")
        store.steps["2026-11-19"] = 3100
        await sync.syncNow()
        XCTAssertEqual(fake.count, 2, "today's steps moved")
        await sync.syncNow()
        XCTAssertEqual(fake.count, 2)
    }

    func testStepsAlreadySentBeforeALaunchAreRemembered() async {
        serveEverything()
        let store = FakeHealthStore()
        store.steps = ["2026-11-19": 2400]
        let defaults = UserDefaults(suiteName: "WidgetReload-steps2-\(UUID().uuidString)")!
        let now = iso("2026-11-19T19:00:00Z")
        let first = HealthSync(api: api, dayStore: days { now }, store: store, defaults: defaults, account: "h|1", now: { now }, widgets: fake)
        await first.setOn(.steps, true)
        XCTAssertEqual(fake.count, 1)
        let relaunched = HealthSync(api: api, dayStore: days { now }, store: store, defaults: defaults, account: "h|1", now: { now }, widgets: fake)
        await relaunched.syncNow()
        XCTAssertEqual(fake.count, 1)
    }

    // MARK: water, shots, settings

    private func dashboard(_ s: DayStore) -> DashboardModel { DashboardModel(api: api, dayStore: s, units: .imperial) }

    func testWaterReloadsOnceWhenItWorks() async {
        serveEverything()
        let s = days { self.iso("2026-11-19T19:00:00Z") }
        await dashboard(s).addWater(ml: 237)
        await s.refreshing?.value
        XCTAssertEqual(fake.count, 1)
    }

    func testAFailedWaterAddDoesNotReload() async {
        serveEverything()
        let base = HTTPStub.handler
        HTTPStub.handler = { req in req.httpMethod == "POST" && req.url?.path() == "/api/log" ? .json(500, #"{"error":"Something went wrong"}"#) : base(req) }
        let s = days { self.iso("2026-11-19T19:00:00Z") }
        await dashboard(s).addWater(ml: 237)
        XCTAssertEqual(fake.count, 0)
    }

    func testAShotReloadsOnceWhenItWorks() async throws {
        serveEverything()
        let s = days { self.iso("2026-11-19T19:00:00Z") }
        let m = dashboard(s)
        await m.load()
        let form = ShotForm(view: try XCTUnwrap(m.glp1), today: s.today)
        form.site = "abdomen_right"
        try await m.logShot(form)
        XCTAssertEqual(fake.count, 1)
    }

    func testAFailedShotDoesNotReload() async throws {
        serveEverything()
        let s = days { self.iso("2026-11-19T19:00:00Z") }
        let m = dashboard(s)
        await m.load()
        let form = ShotForm(view: try XCTUnwrap(m.glp1), today: s.today)
        let base = HTTPStub.handler
        HTTPStub.handler = { req in req.httpMethod == "PUT" && (req.url?.path() ?? "").hasPrefix("/api/glp1/shots/") ? .json(500, #"{"error":"Something went wrong"}"#) : base(req) }
        _ = try? await m.logShot(form)
        XCTAssertEqual(fake.count, 0)
    }

    private func settingsModel(_ s: DayStore) async throws -> (AccountSettingsModel, SessionStore) {
        HTTPStub.routes(["/api/auth/login": .json(200, #"{"token":"abc","user":\#(AuthServiceTests.userJSON)}"#)])
        let account = session()
        try await account.signIn(server: server, username: "alex", password: "pw")
        serveEverything()
        let m = AccountSettingsModel(api: api, dayStore: s, session: account)
        await m.load()
        fake.reset()
        return (m, account)
    }

    func testSavingASettingReloadsOnce() async throws {
        let s = days { self.iso("2026-11-19T19:00:00Z") }
        let (m, _) = try await settingsModel(s)
        await m.setWeekStart(1)
        XCTAssertEqual(fake.count, 1)
    }

    func testAFailedSettingSaveDoesNotReload() async throws {
        let s = days { self.iso("2026-11-19T19:00:00Z") }
        let (m, _) = try await settingsModel(s)
        let base = HTTPStub.handler
        HTTPStub.handler = { req in req.httpMethod == "PUT" ? .json(400, #"{"error":"No"}"#) : base(req) }
        await m.setWeekStart(1)
        XCTAssertEqual(fake.count, 0)
    }

    func testSavingUnitsReloadsOnce() async throws {
        let s = days { self.iso("2026-11-19T19:00:00Z") }
        let (m, _) = try await settingsModel(s)
        await m.setUnits(.metric)
        XCTAssertEqual(fake.count, 1, "the widgets show water and weight in the account's units")
    }

    func testSettingsChangedOnTheWebReloadWhenTheAppComesBack() async throws {
        let s = days { self.iso("2026-11-19T19:00:00Z") }
        let (m, _) = try await settingsModel(s)
        await m.load()
        XCTAssertEqual(fake.count, 0, "nothing changed")
        let base = HTTPStub.handler
        HTTPStub.handler = { req in req.httpMethod == "GET" && req.url?.path() == "/api/settings/me" ? .json(200, WidgetReloadTests.settingsJSON.replacingOccurrences(of: #""weekStart":0"#, with: #""weekStart":1"#)) : base(req) }
        await m.load()
        XCTAssertEqual(fake.count, 1)
    }

    func testAnAccountChangedOnTheWebReloads() async throws {
        let s = days { self.iso("2026-11-19T19:00:00Z") }
        let (m, session) = try await settingsModel(s)
        let base = HTTPStub.handler
        let moved = AuthServiceTests.userJSON.replacingOccurrences(of: #""America/Denver""#, with: #""America/New_York""#)
        HTTPStub.handler = { req in req.url?.path() == "/api/auth/me" ? .json(200, #"{"user":\#(moved)}"#) : base(req) }
        await m.refresh()
        XCTAssertEqual(fake.count, 1, "the time zone moves the widgets' day")
        _ = session
    }
}
