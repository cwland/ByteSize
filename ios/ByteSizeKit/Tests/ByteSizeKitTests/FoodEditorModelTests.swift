import XCTest
@testable import ByteSizeKit

@MainActor
final class FoodEditorModelTests: XCTestCase {
    private let api = APIClient(base: ServerAddress("https://h.test")!, token: { "t" }, session: HTTPStub.session)
    private nonisolated static let saved = #"{"food":\#(MyFoodFixtures.food(7, "Granola"))}"#

    private func serve(save: HTTPStub.Reply = .json(200, FoodEditorModelTests.saved), fill: HTTPStub.Reply = .json(200, #"{"nutrients":{"protein_g":4,"fat_g":6,"calories":999},"aiFields":["protein_g","fat_g","calories"]}"#)) {
        HTTPStub.requests = []
        HTTPStub.handler = { req in
            switch (req.httpMethod ?? "", req.url?.path() ?? "") {
            case ("POST", "/api/my-foods"), ("PATCH", "/api/my-foods/7"), ("PATCH", "/api/my-foods/8"): return save
            case ("POST", "/api/ai/fill-gaps"): return fill
            default: return .json(404, #"{"error":"Not found"}"#)
            }
        }
    }

    private func sent(_ method: String) -> [String: Any]? {
        HTTPStub.requests.last { $0.request.httpMethod == method }?.json
    }

    private func food(_ id: Int = 7, kind: String = "custom", ai: [String] = []) -> Food {
        let json = #"{"kind":"user_food","id":\#(id),"name":"Oat bars","brand":"Acme","icon":"🍪","barcode":"0012345678905","servings":[{"label":"1 bar","grams":40},{"label":"1 box","grams":240,"ml":300,"approx":true}],"nutrients":{"calories":190,"protein_g":3},"aiFields":\#(ai),"source":"mine","foodKind":"\#(kind)"}"#
        return try! JSONDecoder().decode(Food.self, from: Data(json.utf8))
    }

    func testNewFoodPosts() async throws {
        serve()
        let m = FoodEditorModel(api: api, food: nil)
        XCTAssertEqual(m.servings.map(\.label), ["1 serving"])
        m.name = " Granola "
        m.servings[0].label = "1 cup"
        m.servings[0].grams = "60"
        m.setValue("calories", "200")
        let out = await m.save()
        XCTAssertEqual(out?.name, "Granola")
        let body = try XCTUnwrap(sent("POST"))
        XCTAssertEqual(body["name"] as? String, "Granola")
        XCTAssertTrue(body["brand"] is NSNull)
        XCTAssertEqual((body["servings"] as? [[String: Any]])?.first?["label"] as? String, "1 cup")
        XCTAssertEqual((body["servings"] as? [[String: Any]])?.first?["grams"] as? Double, 60)
        XCTAssertEqual((body["nutrients"] as? [String: Double]), ["calories": 200])
    }

    func testEditingPatches() async throws {
        serve()
        let m = FoodEditorModel(api: api, food: food())
        XCTAssertEqual(m.name, "Oat bars")
        XCTAssertEqual(m.brand, "Acme")
        XCTAssertEqual(m.barcode, "0012345678905")
        XCTAssertEqual(m.servings.map(\.label), ["1 bar", "1 box"])
        XCTAssertEqual(m.servings[1].ml, "", "an estimated volume isn't shown as a measured one")
        XCTAssertEqual(m.values["calories"], "190")
        XCTAssertEqual(m.values["fat_g"], "")
        m.name = "Oat bars (big)"
        _ = await m.save()
        XCTAssertNil(sent("POST"))
        let body = try XCTUnwrap(sent("PATCH"))
        XCTAssertEqual(body["name"] as? String, "Oat bars (big)")
        XCTAssertEqual(body["barcode"] as? String, "0012345678905")
    }

    func testEditingAnOverridePatches() async {
        serve()
        let m = FoodEditorModel(api: api, food: food(8, kind: "override"))
        _ = await m.save()
        XCTAssertEqual(HTTPStub.requests.last?.request.url?.path(), "/api/my-foods/8")
        XCTAssertEqual(HTTPStub.requests.last?.request.httpMethod, "PATCH")
    }

    func testNameRequired() async {
        serve()
        let m = FoodEditorModel(api: api, food: nil)
        m.name = "  "
        var out = await m.save()
        XCTAssertNil(out)
        XCTAssertEqual(m.message, "Give the food a name")
        XCTAssertTrue(HTTPStub.requests.isEmpty)
    }

    // Only a name is needed (2026-12-14): a blank serving size is sent blank and the server names it "1 serving"
    func testNameAloneSaves() async throws {
        serve()
        let m = FoodEditorModel(api: api, food: nil)
        m.name = "Plain bar"
        m.servings[0].label = " "
        let out = await m.save()
        XCTAssertNotNil(out)
        XCTAssertNil(m.message)
        let body = try XCTUnwrap(sent("POST"))
        XCTAssertEqual((body["servings"] as? [[String: Any]])?.first?["label"] as? String, "")
    }

    // New food › Photo (2026-12-14): a nutrition label fills the form; what was typed and the label lacks is kept
    private nonisolated static let label = #"{"photoIds":["p-1"],"draft":{"name":"Protein Bar","brand":null,"icon":"🍫","category":"Snacks","barcode":null,"servings":[{"label":"1 bar","grams":45}],"nutrients":{"calories":190,"protein_g":20,"fiber_g":5},"aiFields":["calories","protein_g","fiber_g"],"photoId":"p-1"},"errors":[],"labelReading":true}"#

    private func serveLabel(_ reply: HTTPStub.Reply) {
        serve()
        let saving = HTTPStub.handler
        HTTPStub.handler = { req in
            (req.httpMethod, req.url?.path()) == ("POST", "/api/photos/analyze") ? reply : saving(req)
        }
    }

    func testLabelPhotoFillsTheForm() async throws {
        serveLabel(.json(200, Self.label))
        let m = FoodEditorModel(api: api, food: nil)
        await m.readLabel(jpeg: Data([1, 2, 3]))
        XCTAssertEqual(m.name, "Protein Bar")
        XCTAssertEqual(m.servings.map(\.label), ["1 bar"])
        XCTAssertEqual(m.servings[0].grams, "45")
        XCTAssertEqual(m.values["calories"], "190")
        XCTAssertEqual(m.values["protein_g"], "20")
        XCTAssertEqual(m.values["fat_g"], "", "not on the label: left blank")
        XCTAssertTrue(m.aiFields.contains("calories"))
        XCTAssertNil(m.message)
        XCTAssertFalse(m.reading)
        m.name = "Protein Bar"
        _ = await m.save()
        let body = try XCTUnwrap(sent("POST"))
        XCTAssertEqual(body["photoId"] as? String, "p-1", "the photo becomes the food's picture")
        XCTAssertEqual(body["category"] as? String, "Snacks")
    }

    func testLabelPhotoKeepsWhatWasTyped() async throws {
        serveLabel(.json(200, Self.label))
        let m = FoodEditorModel(api: api, food: nil)
        m.name = "My bar"
        m.brand = "Tesco"
        m.barcode = "5000128331814"
        m.setValue("potassium_mg", "120")
        m.setValue("calories", "150")
        await m.readLabel(jpeg: Data([1]))
        XCTAssertEqual(m.name, "My bar")
        XCTAssertEqual(m.brand, "Tesco")
        XCTAssertEqual(m.barcode, "5000128331814")
        XCTAssertEqual(m.values["potassium_mg"], "120", "the label doesn't show it: what was typed stays")
        XCTAssertEqual(m.values["calories"], "190", "the label's value wins")
    }

    func testLabelPhotoThatCantBeReadChangesNothing() async throws {
        serveLabel(.json(200, #"{"photoIds":["p-1"],"errors":[{"source":"ai","message":"The AI couldn't read a nutrition label in that photo."}],"labelReading":true}"#))
        let m = FoodEditorModel(api: api, food: nil)
        m.name = "My bar"
        await m.readLabel(jpeg: Data([1]))
        XCTAssertEqual(m.message, "The AI couldn't read a nutrition label in that photo.")
        XCTAssertEqual(m.name, "My bar")
        XCTAssertEqual(m.values["calories"], "")
        serveLabel(.json(200, #"{"photoIds":["p-1"],"errors":[],"labelReading":false}"#))
        await m.readLabel(jpeg: Data([1]))
        XCTAssertEqual(m.message, ScanModel.needsPhotoAI)
    }

    func testBlankNutrientsAndServingsAreNotSent() async throws {
        serve()
        let m = FoodEditorModel(api: api, food: food())
        m.setValue("protein_g", "")
        m.addServing()
        XCTAssertEqual(m.servings.count, 3)
        _ = await m.save()
        let body = try XCTUnwrap(sent("PATCH"))
        XCTAssertEqual((body["nutrients"] as? [String: Double]), ["calories": 190])
        XCTAssertEqual((body["servings"] as? [Any])?.count, 2, "an empty extra serving row is dropped")
        m.removeServing(at: 0)
        XCTAssertEqual(m.servings.count, 3, "the first serving stays")
        m.removeServing(at: 2)
        XCTAssertEqual(m.servings.count, 2)
    }

    func testEditingClearsTheAIMark() {
        serve()
        let m = FoodEditorModel(api: api, food: food(ai: ["calories", "protein_g"]))
        XCTAssertEqual(m.aiFields, ["calories", "protein_g"])
        m.setValue("calories", "180")
        XCTAssertEqual(m.aiFields, ["protein_g"])
    }

    func testFillGapsFillsOnlyBlanks() async throws {
        serve()
        let m = FoodEditorModel(api: api, food: food())
        XCTAssertTrue(m.canFillGaps)
        await m.fillGaps()
        XCTAssertEqual(m.values["protein_g"], "3", "a value already there stays")
        XCTAssertEqual(m.values["fat_g"], "6")
        XCTAssertEqual(m.values["calories"], "190")
        XCTAssertEqual(m.aiFields, ["fat_g"])
        let body = try XCTUnwrap(sent("POST"))
        XCTAssertEqual((body["food"] as? [String: Any])?["kind"] as? String, "user_food")
        XCTAssertEqual((body["food"] as? [String: Any])?["id"] as? Int, 7)
        XCTAssertFalse(FoodEditorModel(api: api, food: nil).canFillGaps, "a new food can't ask yet")
    }

    func testServerErrorStaysOnTheForm() async {
        serve(save: .json(400, #"{"error":"Add at least one serving"}"#))
        let m = FoodEditorModel(api: api, food: food())
        let out = await m.save()
        XCTAssertNil(out)
        XCTAssertEqual(m.message, "Add at least one serving")
        XCTAssertFalse(m.busy)
    }

    func testNutrientKeysInTheWebsitesOrder() {
        XCTAssertEqual(Nutrients.keys.count, 13)
        XCTAssertEqual(Nutrients.keys.first?.label, "Calories")
        XCTAssertEqual(Nutrients.keys.last?.key, "water_ml")
    }
}
