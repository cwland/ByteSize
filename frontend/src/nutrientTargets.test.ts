import { describe, expect, it } from "vitest";
import { guidelineMax, guidelineText, missingText, rangeText } from "./nutrientTargets";

describe("nutrient target wording", () => {
  it("a limit reads as under its number; a range as both ends", () => {
    expect(rangeText("sodium_mg", { min: 0, max: 2300 })).toBe("under 2,300 mg");
    expect(rangeText("carbs_g", { min: 0, max: 180 })).toBe("0–180 g");
  });
  it("USDA 2025-2030 guidelines, from the calories", () => {
    expect([guidelineMax("sodium_mg", 0), guidelineMax("added_sugar_g", 2037), guidelineMax("saturated_fat_g", 2037)]).toEqual([2300, 51, 23]);
    expect(guidelineMax("added_sugar_g", 0)).toBeNull();
    expect(guidelineText("sodium_mg", 0)).toBe("USDA: under 2,300 mg");
    expect(guidelineText("added_sugar_g", 2037)).toBe("USDA: under 10% of calories (about 51 g)");
    expect(guidelineText("added_sugar_g", 0)).toBe("USDA: under 10% of calories");
  });
  it("says how many foods had no data, nothing for none", () => {
    expect(missingText("sodium_mg", 1)).toBe("1 food had no sodium data");
    expect(missingText("added_sugar_g", 3)).toBe("3 foods had no added sugar data");
    expect(missingText("saturated_fat_g", 0)).toBeNull();
    expect(missingText("saturated_fat_g", undefined)).toBeNull();
    expect(missingText("carbs_g", 4)).toBeNull();
  });
});
