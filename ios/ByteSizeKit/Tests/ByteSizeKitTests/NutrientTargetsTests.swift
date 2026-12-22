import XCTest
@testable import ByteSizeKit

/// 1.1.0: targets for carbs, fat and the limits (saturated fat, added sugar, sodium), and their words.
@MainActor
final class NutrientTargetsTests: XCTestCase {
    private static let five = #","carbs_g":{"min":127,"max":226},"fat_g":{"min":54,"max":79},"saturated_fat_g":{"min":0,"max":23},"added_sugar_g":{"min":0,"max":51},"sodium_mg":{"min":0,"max":2300}"#
    private static let old = #"{"calories":{"min":1500,"max":2000},"protein_g":{"min":110,"max":130},"fiber_g":{"min":25,"max":35},"water_ml":{"min":2000,"max":3000}EXTRA}"#

    private func targets(_ extra: String) throws -> DayTargets {
        try JSONDecoder().decode(DayTargets.self, from: Data(Self.old.replacingOccurrences(of: "EXTRA", with: extra).utf8))
    }

    func testDecodesWithWithoutAndNull() throws {
        XCTAssertEqual(try targets(Self.five).sodium_mg, TargetRange(min: 0, max: 2300))
        XCTAssertNil(try targets("").sodium_mg, "an older server")
        XCTAssertNil(try targets(#","carbs_g":null,"sodium_mg":null"#).carbs_g, "a plan from before")
    }

    func testRowsForGoals() throws {
        XCTAssertEqual(try targets(Self.five).nutrientRows.map { "\($0.name) \($0.text)" },
                       ["Carbs 127–226 g", "Fat 54–79 g", "Saturated fat Under 23 g", "Added sugar Under 51 g", "Sodium Under 2,300 mg"])
        XCTAssertEqual(try targets("").nutrientRows.count, 0)
    }

    func testDailyTotalsShowTheTargets() throws {
        let day = Fixtures.day.replacingOccurrences(of: #""fiber_g":{"min":25,"max":35}"#, with: #""fiber_g":{"min":25,"max":35}"# + Self.five)
        let rows = dailyTotals(try Fixtures.decodeDay(day), units: .imperial)
        XCTAssertEqual(rows.map(\.name), ["Calories", "Protein", "Carbs", "Fat", "Saturated fat", "Fiber", "Sugar", "Added sugar", "Sodium", "Water"])
        XCTAssertEqual(rows[2].target, "127–226 g")
        XCTAssertEqual(rows[4].target, "Under 23 g")
        XCTAssertEqual(rows[6].target, "—", "total sugar has no target")
        let foods = try Fixtures.decodeDay(day).entries.filter { !$0.isWater }
        let silent = foods.filter { $0.nutrients.values["sodium_mg"] == nil }.count
        XCTAssertGreaterThan(silent, 0, "the fixture has a food with no sodium data")
        XCTAssertEqual(rows[8], TotalRow(name: "Sodium", amount: "0 mg", target: "Under 2,300 mg", note: "\(silent) \(silent == 1 ? "food" : "foods") had no sodium data"))
        XCTAssertNil(rows[2].note, "only the limits say so")
    }

    func testMissingText() {
        XCTAssertEqual(NutrientWords.missing("sodium_mg", 1), "1 food had no sodium data")
        XCTAssertEqual(NutrientWords.missing("added_sugar_g", 3), "3 foods had no added sugar data")
        XCTAssertNil(NutrientWords.missing("sodium_mg", 0))
        XCTAssertNil(NutrientWords.missing("sodium_mg", nil))
        XCTAssertNil(NutrientWords.missing("carbs_g", 2))
    }

    func testChipNamesAndUnits() {
        XCTAssertEqual(["calories", "protein_g", "saturated_fat_g", "sodium_mg"].map(NutrientWords.chip), ["Calories", "Protein", "Sat. fat", "Sodium"])
        XCTAssertEqual(["calories", "carbs_g", "sodium_mg"].map(NutrientWords.unit), ["cal", "g", "mg"])
        XCTAssertNil(NutrientWords.chip("potassium_mg"), "a nutrient this app doesn't know gets no chip")
    }

    func testShownNutrientKeepsTheChoice() {
        XCTAssertEqual(NutrientWords.shown(chosen: "sodium_mg", available: nil), "sodium_mg", "before anything loaded")
        XCTAssertEqual(NutrientWords.shown(chosen: "sodium_mg", available: ["calories", "sodium_mg"]), "sodium_mg")
        XCTAssertEqual(NutrientWords.shown(chosen: "sodium_mg", available: ["calories", "protein_g"]), "calories", "a day from before the target")
        XCTAssertEqual(NutrientWords.shown(chosen: "sodium_mg", available: []), "sodium_mg", "no plan")
        XCTAssertEqual(NutrientWords.shown(chosen: "zinc_mg", available: nil), "calories")
    }

    func testWeekDecodesMissing() throws {
        let json = { (missing: String) in Data(#"""
        {"weekStart":"2026-12-14","weekEnd":"2026-12-20","today":"2026-12-19","nutrient":"sodium_mg","moreIsFine":false,"range":{"min":0,"max":2300},
         "days":[{"day":"2026-12-14","logged":true,"total":0,"rangeMin":0,"rangeMax":2300,"status":"in","isToday":false\#(missing)},{"day":"2026-12-15","logged":true,"total":90,"rangeMin":0,"rangeMax":2300,"status":"in","isToday":false\#(missing)}],
         "summary":{"avgPerLoggedDay":45,"loggedDays":2,"daysBelow":0,"daysIn":2,"daysAbove":0},"available":[]}
        """#.utf8) }
        XCTAssertEqual(try JSONDecoder().decode(NutrientWeek.self, from: json(#","missing":2"#)).missing, 4)
        XCTAssertEqual(try JSONDecoder().decode(NutrientWeek.self, from: json("")).missing, 0, "an older server")
    }
}
