import Foundation

/// The words for nutrients with targets (as the web: frontend/src/nutrientTargets.ts). Saturated fat, added sugar and
/// sodium are limits: ranges from 0, where only going over counts.
public enum NutrientWords {
    private static let chips = [
        "calories": "Calories", "protein_g": "Protein", "fiber_g": "Fiber", "carbs_g": "Carbs", "fat_g": "Fat",
        "saturated_fat_g": "Sat. fat", "added_sugar_g": "Added sugar", "sodium_mg": "Sodium",
    ]
    private static let limits = ["saturated_fat_g": "saturated fat", "added_sugar_g": "added sugar", "sodium_mg": "sodium"]

    /// The chip's name; nil for a nutrient this version doesn't know.
    public static func chip(_ nutrient: String) -> String? { chips[nutrient] }
    public static func unit(_ nutrient: String) -> String { nutrient == "calories" ? "cal" : nutrient.hasSuffix("_mg") ? "mg" : "g" }
    public static func isLimit(_ nutrient: String) -> Bool { limits[nutrient] != nil }

    /// The nutrient to show: the one picked, or the first available on a day it has no target. The pick itself is kept,
    /// so it's back on the next day that has it.
    public static func shown(chosen: String, available: [String]?) -> String {
        let known = (available ?? []).filter { chips[$0] != nil }
        if let first = known.first, !known.contains(chosen) { return first }
        return chips[chosen] == nil ? "calories" : chosen
    }

    /// "3 foods had no sodium data": they count as 0, so a low figure may be a gap. Nil for none, or not a limit.
    public static func missing(_ nutrient: String, _ count: Int?) -> String? {
        guard let count, count > 0, let name = limits[nutrient] else { return nil }
        return "\(count) \(count == 1 ? "food" : "foods") had no \(name) data"
    }

    /// "Under 2,300 mg" for a limit, "127–226 g" for the others.
    public static func range(_ nutrient: String, _ r: TargetRange) -> String {
        isLimit(nutrient) ? "Under \(whole(r.max)) \(unit(nutrient))" : "\(whole(r.min))–\(whole(r.max)) \(unit(nutrient))"
    }
}

/// One nutrient target on Goals.
public struct NutrientTargetRow: Equatable, Identifiable, Sendable {
    public let name: String
    public let text: String
    public var id: String { name }
}

public extension DayTargets {
    /// Carbs, fat, then the limits; the ones without a target (a plan from before 1.1.0) left out.
    var nutrientRows: [NutrientTargetRow] {
        [("Carbs", "carbs_g", carbs_g), ("Fat", "fat_g", fat_g), ("Saturated fat", "saturated_fat_g", saturated_fat_g),
         ("Added sugar", "added_sugar_g", added_sugar_g), ("Sodium", "sodium_mg", sodium_mg)]
            .compactMap { name, key, r in r.map { NutrientTargetRow(name: name, text: NutrientWords.range(key, $0)) } }
    }
}

public extension NutrientWeek {
    /// How many of the week's foods didn't say this nutrient (limits only; 0 from an older server).
    var missing: Int { days.reduce(0) { $0 + ($1.missing ?? 0) } }
}
