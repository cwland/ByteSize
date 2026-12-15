import XCTest
@testable import ByteSizeKit

/// CR-3 (2026-12-15): Add ingredient works like Track Food. What can go in, a quick meal adding its foods, and
/// Describe's foods saved as the person's own foods and added at their amounts. Nothing is logged to the day.
@MainActor
final class IngredientPickerTests: XCTestCase {
    private var stores: [DayStore] = []
    override func tearDown() async throws {
        for days in stores { await days.refreshing?.value }
        stores = []
        try await super.tearDown()
    }

    private let denver = TimeZone(identifier: "America/Denver")!
    private let api = APIClient(base: ServerAddress("https://h.test")!, token: { "t" }, session: HTTPStub.session)
    private let morning = ISO8601DateFormatter().date(from: "2026-11-19T15:00:00Z")!
    private nonisolated static let twoItems = #"{"items":[\#(FoodFixtures.egg),\#(FoodFixtures.toast)],"assumed":false}"#

    private final class Box: @unchecked Sendable { var nextId = 300 }

    private func serve() {
        HTTPStub.requests = []
        let box = Box()
        HTTPStub.handler = { req in
            let path = req.url?.path() ?? ""
            switch (req.httpMethod ?? "", path) {
            case ("GET", _) where path.hasPrefix("/api/day/"): return .json(200, Fixtures.day)
            case ("GET", "/api/days/logged"): return .json(200, #"{"days":[]}"#)
            case ("GET", "/api/my-foods/90"):
                return .json(200, MyFoodFixtures.meal(
                    MyFoodFixtures.item(1, "Eggs", calories: 72, quantity: 2),
                    MyFoodFixtures.item(2, "Old granola", calories: 190, available: false),
                    MyFoodFixtures.item(3, "Toast", calories: 80)))
            case ("POST", "/api/ai/estimate-items"): return .json(200, IngredientPickerTests.twoItems)
            case ("POST", "/api/my-foods"):
                let body = (try? JSONSerialization.jsonObject(with: req.httpBody ?? HTTPStub.requests.last?.body ?? Data())) as? [String: Any]
                let name = body?["name"] as? String ?? "?"
                box.nextId += 1
                return .json(200, #"{"food":{"kind":"user_food","id":\#(box.nextId),"name":"\#(name)","brand":null,"icon":"🍽️","barcode":null,"servings":[{"label":"1 serving","grams":50}],"nutrients":{"calories":72},"aiFields":["calories"],"source":"mine","foodKind":"custom"}}"#)
            default: return .json(404, #"{"error":"Not found"}"#)
            }
        }
    }

    private func requests(_ method: String, _ path: String) -> [HTTPStub.Recorded] {
        HTTPStub.requests.filter { $0.request.httpMethod == method && $0.request.url?.path() == path }
    }

    /// A picker for the recipe with id 77; what it adds lands in `added`.
    private func picker() -> (IngredientPicker, () -> [[EditItem]]) {
        final class Added { var batches: [[EditItem]] = [] }
        let added = Added()
        let days = DayStore(api: api, timeZone: denver, now: { self.morning })
        stores.append(days)
        let p = IngredientPicker(api: api, dayStore: days, allows: { food in food.foodKind != "quick_meal" && !(food.kind == "user_food" && food.id == 77) }) { added.batches.append($0) }
        return (p, { added.batches })
    }

    private func food(_ json: String) throws -> Food { try JSONDecoder().decode(Food.self, from: Data(json.utf8)) }

    func testOnlyWhatARecipeCanHoldCanBePicked() throws {
        serve()
        let (p, _) = picker()
        XCTAssertTrue(p.canUse(try food(TrackFoodQuickTests.prunes)), "a database food")
        XCTAssertTrue(p.canUse(try food(MyFoodFixtures.food(5, "Oat bars"))), "a food of yours")
        XCTAssertTrue(p.canUse(try food(MyFoodFixtures.food(6, "Chili", kind: "recipe"))), "another recipe")
        XCTAssertTrue(p.canUse(try food(MyFoodFixtures.food(90, "Usual breakfast", kind: "quick_meal"))), "a quick meal: its foods go in")
        XCTAssertFalse(p.canUse(try food(MyFoodFixtures.food(77, "This recipe", kind: "recipe"))), "not the recipe being edited")
        let recipeHub = #"{"kind":"culury","id":12,"name":"Lasagne","brand":null,"icon":"🍝","barcode":null,"servings":[{"label":"1 serving"}],"nutrients":{"calories":500},"aiFields":[],"source":"culury","foodKind":"recipe"}"#
        XCTAssertFalse(p.canUse(try food(recipeHub)), "a RecipeHub recipe isn't a saved food")
    }

    func testAFoodIsAddedAtTheAmountChosen() throws {
        serve()
        let (p, added) = picker()
        let prunes = try food(TrackFoodQuickTests.prunes)
        let portion = PortionModel(food: prunes, meal: .snacks)
        p.add(EditItem(food: prunes, portion: portion))
        XCTAssertEqual(added().map { $0.map(\.name) }, [["Prunes"]])
        XCTAssertTrue(HTTPStub.requests.isEmpty, "nothing logged or saved")
    }

    func testAQuickMealAddsItsFoodsAtTheirSavedAmounts() async throws {
        serve()
        let (p, added) = picker()
        let ok = await p.addMeal(try food(MyFoodFixtures.food(90, "Usual breakfast", kind: "quick_meal")))
        XCTAssertTrue(ok)
        let items = try XCTUnwrap(added().first)
        XCTAssertEqual(items.map(\.name), ["Eggs", "Toast"], "a food that's gone is left out")
        XCTAssertEqual(items.map(\.quantity), [2, 1])
        XCTAssertTrue(requests("POST", "/api/log/meal").isEmpty, "not logged")
    }

    func testDescribedFoodsAreSavedAsYourFoodsAndAddedAtTheirAmounts() async throws {
        serve()
        let (p, added) = picker()
        p.estimate.text = "2 eggs and toast"
        await p.estimate.describe()
        XCTAssertEqual(p.estimate.items.count, 2)
        let ok = await p.addEstimates()
        XCTAssertTrue(ok)
        let saves = requests("POST", "/api/my-foods")
        XCTAssertEqual(saves.count, 2, "each saved as a food of yours")
        let first = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(saves[0].body)) as? [String: Any])
        XCTAssertEqual(first["name"] as? String, "Egg, large")
        XCTAssertEqual(first["aiFields"] as? [String], ["calories", "protein_g"], "marked as the AI's numbers")
        let items = try XCTUnwrap(added().first)
        XCTAssertEqual(items.map(\.name), ["Egg, large", "Toast"])
        XCTAssertEqual(items.map(\.food.kind), ["user_food", "user_food"])
        XCTAssertEqual(items.map(\.food.id), [301, 302])
        XCTAssertEqual(items.map(\.quantity), [2, 1], "at the amounts set in the list")
        XCTAssertTrue(requests("POST", "/api/log/estimates").isEmpty, "nothing logged to the day")
        XCTAssertTrue(p.estimate.items.isEmpty, "the list is done with")
    }

    func testOnlyTheCheckedFoodsGoIn() async throws {
        serve()
        let (p, added) = picker()
        p.estimate.text = "2 eggs and toast"
        await p.estimate.describe()
        p.estimate.toggle(at: 1)
        _ = await p.addEstimates()
        XCTAssertEqual(added().first?.map(\.name), ["Egg, large"])
        XCTAssertEqual(requests("POST", "/api/my-foods").count, 1)
    }
}
