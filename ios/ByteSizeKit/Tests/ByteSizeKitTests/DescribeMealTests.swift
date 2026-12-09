import XCTest
@testable import ByteSizeKit

/// Describe with several foods (2026-11-22 design): One meal (opens first) or Separate items; amounts change, foods
/// can be removed and added; the changes stay across the switch.
@MainActor
final class DescribeMealTests: XCTestCase {
    /// DayStores made by this test: their refresh after an add (2026-12-09) runs on its own, so it's let finish
    /// before the next test, whose requests it would otherwise land among.
    private var stores: [DayStore] = []
    private func keep(_ days: DayStore) -> DayStore { stores.append(days); return days }
    override func tearDown() async throws {
        for days in stores { await days.refreshing?.value }
        stores = []
        try await super.tearDown()
    }

    private let denver = TimeZone(identifier: "America/Denver")!
    private let api = APIClient(base: ServerAddress("https://h.test")!, token: { "t" }, session: HTTPStub.session)
    private let morning = ISO8601DateFormatter().date(from: "2026-11-19T15:00:00Z")!
    private nonisolated static let meal = #"{"items":[\#(FoodFixtures.egg),\#(FoodFixtures.toast)],"mealName":"Eggs and toast","assumed":false}"#
    private nonisolated static let single = #"{"items":[\#(FoodFixtures.egg)],"mealName":null,"assumed":false}"#
    private nonisolated static let coffee = #"{"items":[{"food":{"name":"Coffee","brand":null,"category":"coffee","icon":"☕️","barcode":null,"servings":[{"label":"1 cup","ml":240}],"nutrients":{"calories":2},"aiFields":["calories"],"imageUrl":null,"override":false,"source":"ai"},"servingIndex":0,"quantity":1}],"mealName":null,"assumed":false}"#

    private func serve(_ answers: [String]) {
        HTTPStub.requests = []
        let queue = Queue(answers)
        HTTPStub.handler = { req in
            let path = req.url?.path() ?? ""
            switch (req.httpMethod ?? "", path) {
            case ("GET", _) where path.hasPrefix("/api/day/"): return .json(200, Fixtures.day)
            case ("GET", "/api/days/logged"): return .json(200, #"{"days":[]}"#)
            case ("POST", "/api/ai/estimate-items"): return .json(200, queue.next())
            case ("POST", "/api/log/estimates"): return .json(200, #"{"entries":[]}"#)
            default: return .json(404, #"{"error":"Not found"}"#)
            }
        }
    }

    private final class Queue: @unchecked Sendable {
        private var list: [String]
        private let lock = NSLock()
        init(_ list: [String]) { self.list = list }
        func next() -> String {
            lock.lock()
            defer { lock.unlock() }
            return list.count > 1 ? list.removeFirst() : list[0]
        }
    }

    private func logged() throws -> [String: Any] {
        try XCTUnwrap(HTTPStub.requests.last { $0.request.httpMethod == "POST" && $0.request.url?.path() == "/api/log/estimates" }?.json)
    }

    private func described(_ answers: [String] = [DescribeMealTests.meal]) async -> EstimateModel {
        serve(answers)
        let days = keep(DayStore(api: api, timeZone: denver, now: { self.morning }))
        let m = EstimateModel(api: api, dayStore: days, now: { self.morning })
        m.text = "2 eggs and toast"
        await m.describe()
        return m
    }

    // 2026-11-23: several foods open on Separate items, all checked (each its own entry); One meal is a tap away
    func testSeveralFoodsOpenOnSeparateItemsAllCheckedWithTheirName() async {
        let m = await described()
        XCTAssertTrue(m.showsSwitch)
        XCTAssertEqual(m.mode, .items)
        XCTAssertEqual(m.selected, [true, true])
        XCTAssertEqual(m.mealName, "Eggs and toast")
        XCTAssertFalse(m.saveToMyFoods)
        XCTAssertEqual(m.totalCalories, 224)
    }

    func testOneFoodHasNoSwitch() async {
        let m = await described([Self.single])
        XCTAssertFalse(m.showsSwitch)
        XCTAssertEqual(m.mode, .items)
    }

    func testOneMealLogsEveryFoodAsOneEntry() async throws {
        let m = await described()
        m.mode = .meal
        m.toggle(at: 1) // a check only counts in Separate items
        XCTAssertEqual(m.totalCalories, 224)
        XCTAssertTrue(m.canLog)
        let ok = await m.logSelected()
        XCTAssertTrue(ok)
        let body = try logged()
        XCTAssertEqual((body["items"] as? [[String: Any]])?.count, 2)
        let combine = try XCTUnwrap(body["combine"] as? [String: Any])
        XCTAssertEqual(combine["name"] as? String, "Eggs and toast")
        XCTAssertEqual(combine["save"] as? Bool, false)
    }

    // Log selected straight away: every food, each as its own entry (not one combined one)
    func testLogSelectedLogsEachFoodAsItsOwnEntry() async throws {
        let m = await described()
        let ok = await m.logSelected()
        XCTAssertTrue(ok)
        let body = try logged()
        XCTAssertNil(body["combine"], "not one combined entry")
        XCTAssertEqual((body["items"] as? [[String: Any]])?.map { $0["name"] as? String }, ["Egg, large", "Toast"])
    }

    func testSeparateItemsLogsOnlyTheCheckedOnes() async throws {
        let m = await described()
        m.mode = .items
        m.toggle(at: 1)
        XCTAssertEqual(m.totalCalories, 144)
        _ = await m.logSelected()
        let body = try logged()
        XCTAssertNil(body["combine"])
        XCTAssertEqual((body["items"] as? [[String: Any]])?.map { $0["name"] as? String }, ["Egg, large"])
    }

    func testANewNameAndSaveGoWithTheMeal() async throws {
        let m = await described()
        m.mode = .meal
        m.mealName = "  "
        XCTAssertFalse(m.canLog, "One meal needs a name")
        m.mealName = "My breakfast"
        m.saveToMyFoods = true
        _ = await m.logSelected()
        let combine = try XCTUnwrap(try logged()["combine"] as? [String: Any])
        XCTAssertEqual(combine["name"] as? String, "My breakfast")
        XCTAssertEqual(combine["save"] as? Bool, true)
    }

    func testRemovingAndAmountsStayAcrossTheSwitch() async {
        let m = await described()
        m.setPortion(servingIndex: 0, quantity: 3, at: 0)
        m.remove(at: 1)
        XCTAssertEqual(m.items.map(\.food.name), ["Egg, large"])
        XCTAssertEqual(m.totalCalories, 216)
        m.mode = .items
        XCTAssertEqual(m.items[0].quantity, 3)
        XCTAssertEqual(m.totalCalories, 216)
        m.mode = .meal
        XCTAssertEqual(m.totalCalories, 216)
    }

    func testAddAFoodAsksTheAIAndAddsIt() async {
        let m = await described([Self.meal, Self.coffee])
        m.addText = "a black coffee"
        await m.addFood()
        XCTAssertEqual(m.items.map(\.food.name), ["Egg, large", "Toast", "Coffee"])
        XCTAssertEqual(m.addText, "")
        XCTAssertEqual(m.totalCalories, 226)
        XCTAssertEqual(HTTPStub.requests.last { $0.request.url?.path() == "/api/ai/estimate-items" }?.json?["text"] as? String, "a black coffee")
        XCTAssertTrue(m.showsSwitch, "the switch stays for the meal")
    }

    /// 2026-12-08: each lookup that worked gets a fresh box; one that failed keeps the words, to try again.
    func testAFreshAddBoxAfterEachLookupThatWorked() async {
        let m = await described([Self.meal, Self.coffee])
        XCTAssertEqual(m.addBox, 0)
        m.addText = "a black coffee"
        await m.addFood()
        XCTAssertEqual(m.addBox, 1)
        HTTPStub.routes(["/api/ai/estimate-items": .json(502, #"{"error":"The AI didn't answer"}"#)])
        m.addText = "tea"
        await m.addFood()
        XCTAssertEqual(m.addBox, 1)
        XCTAssertEqual(m.addText, "tea")
    }
}
