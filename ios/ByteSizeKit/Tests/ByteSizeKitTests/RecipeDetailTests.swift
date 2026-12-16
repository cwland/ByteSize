import XCTest
@testable import ByteSizeKit

/// CR-1 (2026-12-15): a saved recipe's Track screen lists its ingredients (name, amount, calories), has Edit, and
/// always shows Fibre.
@MainActor
final class RecipeDetailTests: XCTestCase {
    private let api = APIClient(base: ServerAddress("https://h.test")!, token: { "t" }, session: HTTPStub.session)

    private nonisolated static func item(_ id: Int, _ name: String, unit: String, quantity: Double, servings: String, perServing: String) -> String {
        #"{"food":{"kind":"cache","id":\#(id)},"foodKind":"custom","name":"\#(name)","brand":null,"icon":"🥣","imageUrl":null,"servingIndex":0,"unit":"\#(unit)","quantity":\#(quantity),"fraction":1,"servings":\#(servings),"perServing":\#(perServing),"nutrients":{},"available":true}"#
    }
    private nonisolated static let granolaBowl = #"{"food":{"kind":"user_food","id":32,"name":"Granola with Yoghurt","brand":null,"icon":"🥣","barcode":null,"servings":[{"label":"1 serving"}],"nutrients":{"calories":279},"aiFields":[],"source":"mine","foodKind":"recipe","notes":null,"items":[\#(item(1, "Greek yogurt", unit: "g", quantity: 100, servings: #"[{"label":"1 cup","grams":245}]"#, perServing: #"{"calories":144.55}"#)),\#(item(2, "Granola", unit: "g", quantity: 48, servings: #"[{"label":"1/2 cup","grams":60}]"#, perServing: #"{"calories":275}"#)),\#(item(3, "Blueberries", unit: "serving", quantity: 2, servings: #"[{"label":"1 cup","grams":148}]"#, perServing: #"{"calories":84}"#))],"recipeServings":1,"servingGrams":null}}"#

    private func serve() {
        HTTPStub.requests = []
        HTTPStub.handler = { req in
            switch (req.httpMethod ?? "", req.url?.path() ?? "") {
            case ("GET", "/api/my-foods/32"): return .json(200, RecipeDetailTests.granolaBowl)
            default: return .json(404, #"{"error":"Not found"}"#)
            }
        }
    }

    private func food(_ json: String) throws -> Food { try JSONDecoder().decode(Food.self, from: Data(json.utf8)) }

    func testARecipesIngredientsLoadWithTheirAmountsAndCalories() async {
        serve()
        let m = RecipeDetailModel(api: api, id: 32)
        XCTAssertNil(m.items)
        await m.load()
        XCTAssertEqual(m.items?.map(\.name), ["Greek yogurt", "Granola", "Blueberries"])
        XCTAssertEqual(m.items?.map(\.amountText), ["100 g", "48 g", "2 × 1 cup"])
        XCTAssertEqual(m.items?.map(\.calories), [59, 220, 168])
        XCTAssertNil(m.message)
        XCTAssertEqual(m.food?.nutrients["calories"], 279, "the saved recipe itself, for its Track screen after an edit")
    }

    func testAFailedLoadSaysWhy() async {
        HTTPStub.requests = []
        HTTPStub.handler = { _ in .json(500, #"{"error":"The database is down"}"#) }
        let m = RecipeDetailModel(api: api, id: 32)
        await m.load()
        XCTAssertNil(m.items)
        XCTAssertEqual(m.message, "The database is down")
    }

    func testOnlyYourOwnSavedRecipesGetTheRecipeScreen() throws {
        XCTAssertTrue(try food(MyFoodFixtures.food(32, "Chili", kind: "recipe")).isOwnRecipe)
        XCTAssertFalse(try food(MyFoodFixtures.food(5, "Oat bars")).isOwnRecipe)
        XCTAssertFalse(try food(MyFoodFixtures.food(90, "Usual breakfast", kind: "quick_meal")).isOwnRecipe)
        let recipeHub = #"{"kind":"culury","id":12,"name":"Lasagne","brand":null,"icon":"🍝","barcode":null,"servings":[{"label":"1 serving"}],"nutrients":{"calories":500},"aiFields":[],"source":"culury","foodKind":"recipe"}"#
        XCTAssertFalse(try food(recipeHub).isOwnRecipe)
    }

    func testARecipesNutritionAlwaysShowsTheFiveIncludingFibre() throws {
        let chili = try food(MyFoodFixtures.food(32, "Chili", kind: "recipe", calories: 400))
        let p = PortionModel(food: chili, meal: .dinner)
        XCTAssertEqual(p.facts.map(\.label), ["Calories", "Protein", "Fiber", "Carbs", "Fat"])
        XCTAssertEqual(p.facts.first { $0.key == "fiber_g" }?.value, 0, "unsaid counts 0, as the editor's totals")
    }

    func testOtherFoodsShowOnlyWhatTheySay() throws {
        let bars = try food(MyFoodFixtures.food(5, "Oat bars", calories: 200))
        XCTAssertEqual(PortionModel(food: bars, meal: .snacks).facts.map(\.label), ["Calories"])
    }
}
