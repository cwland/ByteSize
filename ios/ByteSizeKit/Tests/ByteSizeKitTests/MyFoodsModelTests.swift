import XCTest
@testable import ByteSizeKit

enum MyFoodFixtures {
    static func food(_ id: Int, _ name: String, kind: String = "custom", calories: Double = 200) -> String {
        #"{"kind":"user_food","id":\#(id),"name":"\#(name)","brand":null,"icon":"🍽️","barcode":null,"servings":[{"label":"1 serving","grams":100}],"nutrients":{"calories":\#(calories)},"aiFields":[],"imageUrl":null,"override":\#(kind == "override"),"source":"mine","foodKind":"\#(kind)"}"#
    }
    static func list(_ foods: String...) -> String { #"{"foods":[\#(foods.joined(separator: ","))]}"# }
    static func item(_ id: Int, _ name: String, calories: Double, quantity: Double = 1, available: Bool = true) -> String {
        #"{"food":{"kind":"cache","id":\#(id)},"foodKind":"custom","name":"\#(name)","brand":null,"icon":"🍳","imageUrl":null,"servingIndex":0,"unit":"serving","quantity":\#(quantity),"fraction":1,"servings":[{"label":"1 serving","grams":50}],"perServing":{"calories":\#(calories)},"nutrients":{"calories":\#(calories * quantity)},"available":\#(available)}"#
    }
    static func meal(_ items: String...) -> String {
        let base = food(90, "Usual breakfast", kind: "quick_meal", calories: 500).dropLast()
        return #"{"food":\#(base),"notes":null,"items":[\#(items.joined(separator: ","))],"recipeServings":null,"servingGrams":null}}"#
    }
    static let entries = #"{"entries":[],"combined":[]}"#
}

@MainActor
final class MyFoodsModelTests: XCTestCase {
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
    private let noon = ISO8601DateFormatter().date(from: "2026-11-19T19:00:00Z")!

    private func serve(_ reply: @escaping @Sendable (URLRequest) -> HTTPStub.Reply) {
        HTTPStub.requests = []
        HTTPStub.handler = { req in
            switch (req.httpMethod ?? "", req.url?.path() ?? "") {
            case ("GET", "/api/my-foods"): return reply(req)
            case ("POST", "/api/log"): return .json(200, #"{"entry":{"id":5,"day":"2026-11-21","meal":"lunch","name":"Oat bars","brand":null,"icon":"🍽️","servingIndex":0,"unit":"serving","quantity":1,"fraction":1,"servings":[],"nutrients":{"calories":200},"aiEstimated":false,"source":"user_food"}}"#)
            case ("GET", _) where req.url!.path().hasPrefix("/api/day/"): return .json(200, Fixtures.day)
            case ("GET", "/api/days/logged"): return .json(200, #"{"days":[]}"#)
            default: return .json(404, #"{"error":"Not found"}"#)
            }
        }
    }

    private func model() -> (MyFoodsModel, DayStore) {
        let days = keep(DayStore(api: api, timeZone: denver, now: { self.noon }))
        return (MyFoodsModel(api: api, dayStore: days, now: { self.noon }), days)
    }

    private func query(of i: Int) -> [String: String] {
        let lists = HTTPStub.requests.filter { $0.request.url?.path() == "/api/my-foods" }
        let items = URLComponents(url: lists[i].request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    func testFiltersMapToTheServer() async {
        serve { _ in .json(200, MyFoodFixtures.list()) }
        let (m, _) = model()
        let expected: [(MyFoodsModel.Filter, String)] = [(.all, "all"), (.foods, "foods"), (.edits, "foods"), (.recipes, "recipes"), (.meals, "meals")]
        for (i, (filter, kind)) in expected.enumerated() {
            m.filter = filter
            await m.load()
            XCTAssertEqual(query(of: i)["kind"], kind, "\(filter)")
        }
        m.sort = .used
        await m.load()
        XCTAssertEqual(query(of: 5)["sort"], "used")
        XCTAssertNil(query(of: 5)["q"])
        XCTAssertEqual(MyFoodsModel.Filter.allCases.map(\.title), ["All", "Favorites", "Foods", "My edits", "Recipes", "Quick meals"])
        XCTAssertEqual(MyFoodsModel.Sort.allCases.map(\.title), ["Recent", "Most used", "A–Z"])
    }

    func testFavoritesFilterShowsEveryStarredFoodAToZ() async {
        HTTPStub.requests = []
        HTTPStub.handler = { req in
            switch (req.httpMethod ?? "", req.url?.path() ?? "") {
            case ("GET", "/api/foods/favorites"): return .json(200, MyFoodFixtures.list(MyFoodFixtures.food(2, "Oat bars"), FoodFixtures.banana))
            case ("DELETE", _): return .json(200, #"{"refs":[]}"#)
            default: return .json(404, #"{"error":"Not found"}"#)
            }
        }
        let (m, _) = model()
        m.filter = .favorites
        await m.load()
        XCTAssertEqual(m.foods.map(\.name), ["Banana", "Oat bars"], "a database food too")
        await m.toggleFavorite(m.foods[1])
        XCTAssertEqual(m.foods.map(\.name), ["Banana"], "taken off: gone from the list")
        m.query = "oat"
        await m.load()
        XCTAssertEqual(m.foods.map(\.name), ["Oat bars"])
        XCTAssertNil(m.message)
    }

    func testMyEditsListsCorrectionsAndTheFoodsYouCreated() async {
        serve { _ in .json(200, MyFoodFixtures.list(MyFoodFixtures.food(1, "Oat bars"), MyFoodFixtures.food(2, "Banana (mine)", kind: "override"))) }
        let (m, _) = model()
        m.filter = .foods
        await m.load()
        XCTAssertEqual(m.foods.map(\.name), ["Oat bars"], "Foods: the foods you created, not corrections")
        m.filter = .edits
        await m.load()
        XCTAssertEqual(m.foods.map(\.name), ["Oat bars", "Banana (mine)"], "My edits: a food you created (CR-4 R4.2) and a correction")
        m.filter = .all
        await m.load()
        XCTAssertEqual(m.foods.count, 2)
    }

    func testEmptyText() async {
        final class Box: @unchecked Sendable { var body = MyFoodFixtures.list() }
        let box = Box()
        serve { _ in .json(200, box.body) }
        let (m, _) = model()
        await m.load()
        XCTAssertEqual(m.emptyText, "Foods you create, correct or save as recipes on the web show up here")
        m.query = "zz"
        await m.load()
        XCTAssertEqual(m.emptyText, "No matches")
        XCTAssertEqual(query(of: 1)["q"], "zz")
        box.body = MyFoodFixtures.list(MyFoodFixtures.food(1, "Oat bars"))
        await m.load()
        XCTAssertNil(m.emptyText)
    }

    func testANewerSearchWins() async {
        serve { req in
            let q = URLComponents(url: req.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value
            return q == "ch"
                ? .delayed(0.4, .json(200, MyFoodFixtures.list(MyFoodFixtures.food(1, "Cherries"))))
                : .json(200, MyFoodFixtures.list(MyFoodFixtures.food(2, "Chicken")))
        }
        let (m, _) = model()
        m.query = "ch"
        async let slow: Void = m.load()
        try? await Task.sleep(for: .milliseconds(50))
        m.query = "chicken"
        await m.load()
        await slow
        XCTAssertEqual(m.foods.map(\.name), ["Chicken"])
    }

    func testTheMealFollowsTheTimeOfDay() throws {
        let clock = Clock(ISO8601DateFormatter().date(from: "2026-11-19T15:00:00Z")!) // 8 am in Denver
        let days = keep(DayStore(api: api, timeZone: denver, now: { clock.now }))
        let m = MyFoodsModel(api: api, dayStore: days, now: { clock.now })
        XCTAssertEqual(m.meal, .breakfast)
        clock.now = ISO8601DateFormatter().date(from: "2026-11-20T02:00:00Z")! // 7 pm in Denver
        XCTAssertEqual(m.meal, .dinner, "worked out when used, not once at sign-in")
        let food = try JSONDecoder().decode(Food.self, from: Data(MyFoodFixtures.food(90, "Usual breakfast", kind: "quick_meal").utf8))
        XCTAssertEqual(m.quickMeal(food).meal, .dinner)
    }

    func testLogSendsTheSelectedDay() async throws {
        serve { _ in .json(200, MyFoodFixtures.list()) }
        let (m, days) = model()
        await days.select("2026-11-17")
        let food = try JSONDecoder().decode(Food.self, from: Data(MyFoodFixtures.food(1, "Oat bars").utf8))
        let ok = await m.log(food, portion: PortionModel(food: food, meal: .lunch))
        XCTAssertTrue(ok)
        let post = HTTPStub.requests.first { $0.request.httpMethod == "POST" && $0.request.url?.path() == "/api/log" }
        XCTAssertEqual(post?.json?["day"] as? String, "2026-11-17")
        XCTAssertEqual(post?.json?["meal"] as? String, "lunch")
    }

    /// 2026-12-01: the + on a My foods row adds its starting amount to the meal of the moment, on the day shown.
    func testQuickLogSendsTheStartingAmount() async throws {
        serve { _ in .json(200, MyFoodFixtures.list()) }
        let (m, days) = model()
        await days.select("2026-11-17")
        let food = try JSONDecoder().decode(Food.self, from: Data(MyFoodFixtures.food(1, "Oat bars").utf8))
        let ok = await m.quickLog(food)
        XCTAssertTrue(ok)
        let post = try XCTUnwrap(HTTPStub.requests.first { $0.request.httpMethod == "POST" && $0.request.url?.path() == "/api/log" }?.json)
        XCTAssertEqual(post["day"] as? String, "2026-11-17")
        XCTAssertEqual(post["meal"] as? String, m.meal.rawValue)
        XCTAssertEqual(post["quantity"] as? Double, 1)
        XCTAssertEqual(post["unit"] as? String, "serving")
    }

    /// 2026-12-09: My foods' + and Add answer as soon as the server has it; the day reloads after.
    func testAddsAnswerBeforeTheDayReloads() async throws {
        serve { _ in .json(200, MyFoodFixtures.list()) }
        let (m, days) = model()
        await days.select("2026-11-17")
        let food = try JSONDecoder().decode(Food.self, from: Data(MyFoodFixtures.food(1, "Oat bars").utf8))
        let dayGets = { HTTPStub.requests.filter { $0.request.httpMethod == "GET" && $0.request.url?.path() == "/api/day/2026-11-17" }.count }
        let before = dayGets()
        _ = await m.quickLog(food)
        XCTAssertEqual(dayGets(), before)
        await days.refreshing?.value
        XCTAssertEqual(dayGets(), before + 1)
        _ = await m.log(food, portion: PortionModel(food: food, meal: .lunch))
        XCTAssertEqual(dayGets(), before + 1)
        await days.refreshing?.value
        XCTAssertEqual(dayGets(), before + 2)
    }
}

@MainActor
final class QuickMealModelTests: XCTestCase {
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
    private let noon = ISO8601DateFormatter().date(from: "2026-11-19T19:00:00Z")!
    private static let three = MyFoodFixtures.meal(
        MyFoodFixtures.item(1, "Eggs", calories: 72, quantity: 2),
        MyFoodFixtures.item(2, "Toast", calories: 80),
        MyFoodFixtures.item(3, "Coffee", calories: 5)
    )

    private func serve(detail: String = three, log: HTTPStub.Reply = .json(200, MyFoodFixtures.entries), put: HTTPStub.Reply = .json(200, #"{"food":\#(MyFoodFixtures.food(90, "Usual breakfast", kind: "quick_meal"))}"#)) {
        HTTPStub.requests = []
        HTTPStub.handler = { req in
            switch (req.httpMethod ?? "", req.url?.path() ?? "") {
            case ("GET", "/api/my-foods/90"): return .json(200, detail)
            case ("PUT", "/api/my-foods/meals/90"): return put
            case ("DELETE", "/api/my-foods/90"): return .json(200, #"{"archived":true}"#)
            case ("POST", "/api/my-foods/override"): return .json(200, #"{"food":\#(MyFoodFixtures.food(77, "Better toast", kind: "override"))}"#)
            case ("POST", "/api/log/meal"): return log
            case ("GET", _) where req.url!.path().hasPrefix("/api/day/"): return .json(200, Fixtures.day)
            case ("GET", "/api/days/logged"): return .json(200, #"{"days":[]}"#)
            default: return .json(404, #"{"error":"Not found"}"#)
            }
        }
    }

    private func model() throws -> QuickMealModel {
        let days = keep(DayStore(api: api, timeZone: denver, now: { self.noon }))
        let food = try JSONDecoder().decode(Food.self, from: Data(MyFoodFixtures.food(90, "Usual breakfast", kind: "quick_meal", calories: 229).utf8))
        return QuickMealModel(api: api, dayStore: days, food: food, meal: .breakfast)
    }

    private func modelAndDays() throws -> (QuickMealModel, DayStore) {
        let days = keep(DayStore(api: api, timeZone: denver, now: { self.noon }))
        let food = try JSONDecoder().decode(Food.self, from: Data(MyFoodFixtures.food(90, "Usual breakfast", kind: "quick_meal", calories: 229).utf8))
        return (QuickMealModel(api: api, dayStore: days, food: food, meal: .breakfast), days)
    }

    /// 2026-12-09: Log all answers as soon as the server has it; the day reloads after.
    func testLogAllAnswersBeforeTheDayReloads() async throws {
        serve()
        let (m, days) = try modelAndDays()
        await m.load()
        HTTPStub.requests = []
        let ok = await m.logAll()
        XCTAssertTrue(ok)
        XCTAssertFalse(HTTPStub.requests.contains { $0.request.url?.path().hasPrefix("/api/day/") == true })
        await days.refreshing?.value
        XCTAssertTrue(HTTPStub.requests.contains { $0.request.url?.path().hasPrefix("/api/day/") == true })
    }

    private var sent: [String: Any]? {
        HTTPStub.requests.first { $0.request.url?.path() == "/api/log/meal" }?.json
    }

    private func puts() -> [[String: Any]] {
        HTTPStub.requests.filter { $0.request.httpMethod == "PUT" }.compactMap(\.json)
    }
    private func ids(_ body: [String: Any]) -> [Int] {
        (body["items"] as? [[String: Any]] ?? []).compactMap { ($0["food"] as? [String: Any])?["id"] as? Int }
    }

    func testLoadsItsFoodsAndLogsThemAll() async throws {
        serve()
        let m = try model()
        XCTAssertFalse(m.canLog)
        await m.load()
        XCTAssertEqual(m.items.map(\.name), ["Eggs", "Toast", "Coffee"])
        XCTAssertEqual(m.totalCalories, 144 + 80 + 5)
        let ok = await m.logAll()
        XCTAssertTrue(ok)
        let body = try XCTUnwrap(sent)
        XCTAssertEqual(body["foodId"] as? Int, 90)
        XCTAssertEqual(body["day"] as? String, "2026-11-19")
        XCTAssertEqual(body["meal"] as? String, "breakfast")
        XCTAssertEqual(ids(body), [1, 2, 3])
        XCTAssertTrue(puts().isEmpty, "logging doesn't change the quick meal")
    }

    func testDeletingAFoodSavesTheQuickMeal() async throws {
        serve()
        let m = try model()
        await m.load()
        let ok = await m.delete(m.items[1].id)
        XCTAssertTrue(ok)
        XCTAssertEqual(m.items.map(\.name), ["Eggs", "Coffee"])
        XCTAssertEqual(m.totalCalories, 149)
        XCTAssertEqual(ids(try XCTUnwrap(puts().first)), [1, 3])
        XCTAssertEqual(puts().first?["name"] as? String, "Usual breakfast")
    }

    func testTheLastFoodStays() async throws {
        serve(detail: MyFoodFixtures.meal(MyFoodFixtures.item(1, "Eggs", calories: 72)))
        let m = try model()
        await m.load()
        let ok = await m.delete(m.items[0].id)
        XCTAssertFalse(ok)
        XCTAssertEqual(m.items.count, 1)
        XCTAssertEqual(m.message, QuickMealModel.lastFood)
        XCTAssertTrue(puts().isEmpty)
    }

    func testARefusedChangeIsPutBack() async throws {
        serve(put: .json(500, #"{"error":"Database is down"}"#))
        let m = try model()
        await m.load()
        let ok = await m.delete(m.items[1].id)
        XCTAssertFalse(ok)
        XCTAssertEqual(m.items.map(\.name), ["Eggs", "Toast", "Coffee"])
        XCTAssertNotNil(m.message)
    }

    func testAnAmountAFoodAndTheNameAreSaved() async throws {
        serve()
        let m = try model()
        await m.load()
        await m.setPortion(m.items[1].id, servingIndex: 0, unit: "serving", quantity: 2)
        XCTAssertEqual((puts().last?["items"] as? [[String: Any]])?[1]["quantity"] as? Double, 2)
        let banana = try JSONDecoder().decode(Food.self, from: Data(FoodFixtures.banana.utf8))
        await m.add(EditItem(food: banana, portion: PortionModel(food: banana, meal: .snacks)))
        XCTAssertEqual(ids(try XCTUnwrap(puts().last)), [1, 2, 3, 41])
        await m.rename("  Big breakfast ")
        XCTAssertEqual(puts().last?["name"] as? String, "Big breakfast")
        XCTAssertEqual(m.name, "Big breakfast")
        await m.rename("  ")
        XCTAssertEqual(puts().count, 3, "a blank name changes nothing")
    }

    /// Editing a database food makes the person's own copy; the meal then uses the copy.
    func testEditingADatabaseFoodPointsTheMealAtTheCopy() async throws {
        serve()
        let m = try model()
        await m.load()
        let toast = m.items[1]
        guard case .food(let food)? = await m.editor(for: toast) else { return XCTFail("no editor") }
        let editor = m.foodEditor(food)
        XCTAssertTrue(editor.isDatabaseFood)
        editor.name = "Better toast"
        let out = await editor.save()
        let saved = try XCTUnwrap(out)
        let sent = try XCTUnwrap(HTTPStub.requests.first { $0.request.url?.path() == "/api/my-foods/override" }?.json)
        XCTAssertEqual(sent["cacheId"] as? Int, 2)
        XCTAssertEqual(sent["name"] as? String, "Better toast")
        await m.edited(toast.id, as: saved)
        let put = try XCTUnwrap(puts().last)
        XCTAssertEqual(ids(put), [1, 77, 3])
        XCTAssertEqual(((put["items"] as? [[String: Any]])?[1]["food"] as? [String: Any])?["kind"] as? String, "user_food")
    }

    func testDeletingTheQuickMeal() async throws {
        serve()
        let m = try model()
        await m.load()
        let ok = await m.deleteMeal()
        XCTAssertTrue(ok)
        XCTAssertTrue(HTTPStub.requests.contains { $0.request.httpMethod == "DELETE" && $0.request.url?.path() == "/api/my-foods/90" })
    }

    func testAnArchivedItemStillLogs() async throws {
        serve(detail: MyFoodFixtures.meal(MyFoodFixtures.item(4, "Old granola", calories: 190, available: false)))
        let m = try model()
        await m.load()
        XCTAssertEqual(m.items.count, 1)
        XCTAssertFalse(m.items[0].available)
        _ = await m.logAll()
        let items = try XCTUnwrap(sent?["items"] as? [[String: Any]])
        XCTAssertEqual(items.count, 1)
    }

    func testServerErrorShowsMessage() async throws {
        serve(log: .json(400, #"{"error":"That meal has no foods left to log"}"#))
        let m = try model()
        await m.load()
        let ok = await m.logAll()
        XCTAssertFalse(ok)
        XCTAssertEqual(m.message, "That meal has no foods left to log")
    }

    func testUntouchedAmountsAreSentAsSaved() async throws {
        serve(detail: MyFoodFixtures.meal(
            MyFoodFixtures.item(1, "Rice", calories: 200, quantity: 0.4),
            MyFoodFixtures.item(2, "Salt", calories: 0, quantity: 0.05)
        ))
        let m = try model()
        await m.load()
        XCTAssertTrue(m.canLog, "a tiny saved amount still logs")
        _ = await m.logAll()
        let items = try XCTUnwrap(sent?["items"] as? [[String: Any]])
        XCTAssertEqual(items[0]["quantity"] as? Double, 0.4)
        XCTAssertEqual(items[1]["quantity"] as? Double, 0.05)
    }

    // MARK: - R2 delete

    private func serveDelete(_ reply: HTTPStub.Reply, list: [String]) {
        let state = DeleteState(list: list)
        HTTPStub.requests = []
        HTTPStub.handler = { req in
            switch (req.httpMethod ?? "", req.url?.path() ?? "") {
            case ("GET", "/api/my-foods"): return .json(200, #"{"foods":[\#(state.current.joined(separator: ","))]}"#)
            case ("DELETE", "/api/my-foods/7"):
                if case .json(200, _) = reply { state.current = Array(state.current.dropFirst()) }
                return reply
            default: return .json(404, #"{"error":"Not found"}"#)
            }
        }
    }

    private func myFoods() -> MyFoodsModel {
        MyFoodsModel(api: api, dayStore: keep(DayStore(api: api, timeZone: denver, now: { self.noon })), now: { self.noon })
    }

    final class DeleteState: @unchecked Sendable {
        var current: [String]
        init(list: [String]) { current = list }
    }

    func testDeleteRemovesAndSaysRemoved() async throws {
        serveDelete(.json(200, #"{"archived":false}"#), list: [MyFoodFixtures.food(7, "Oat bars"), MyFoodFixtures.food(8, "Granola")])
        let m = myFoods()
        await m.load()
        await m.delete(m.foods[0])
        XCTAssertEqual(HTTPStub.requests.filter { $0.request.httpMethod == "DELETE" }.count, 1)
        XCTAssertEqual(m.notice, "Removed")
        XCTAssertEqual(m.foods.map(\.name), ["Granola"])
        XCTAssertNil(m.message)
        m.clearNotice()
        XCTAssertNil(m.notice)
    }

    func testDeleteInUseSaysHidden() async {
        serveDelete(.json(200, #"{"archived":true}"#), list: [MyFoodFixtures.food(7, "Oat bars")])
        let m = myFoods()
        await m.load()
        await m.delete(m.foods[0])
        XCTAssertEqual(m.notice, "Hidden (it's in use)")
        XCTAssertEqual(m.foods, [])
    }

    func testDeleteFailureShowsTheError() async {
        serveDelete(.json(500, #"{"error":"Something went wrong"}"#), list: [MyFoodFixtures.food(7, "Oat bars")])
        let m = myFoods()
        await m.load()
        await m.delete(m.foods[0])
        XCTAssertNil(m.notice)
        XCTAssertEqual(m.message, "Something went wrong")
        XCTAssertEqual(m.foods.count, 1)
    }

    func testSavedSaysSavedAndReloads() async {
        serveDelete(.json(200, #"{"archived":false}"#), list: [MyFoodFixtures.food(8, "Granola")])
        let m = myFoods()
        await m.saved()
        XCTAssertEqual(m.notice, "Saved")
        XCTAssertEqual(m.foods.map(\.name), ["Granola"])
    }
}
