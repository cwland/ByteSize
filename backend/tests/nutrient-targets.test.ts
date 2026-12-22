import { describe, expect, it } from "vitest";
import { nutrientTargets } from "../src/lib/plans.js";

// 1.1.0: carbs, fat and the three limits, worked out from a plan's calories and protein (USDA 2025-2030 for the limits)
describe("nutrientTargets", () => {
  it("steady (1,937-2,037 calories, 162-180 g protein)", () => {
    expect(nutrientTargets({ min: 1937, max: 2037 }, { min: 162, max: 180 })).toEqual({
      carbs_g: { min: 127, max: 226 },
      fat_g: { min: 54, max: 79 },
      saturated_fat_g: { min: 0, max: 23 },
      added_sugar_g: { min: 0, max: 51 },
      sodium_mg: { min: 0, max: 2300 },
    });
  });
  it("carbs never go negative or upside down when protein takes all the calories", () => {
    expect(nutrientTargets({ min: 800, max: 900 }, { min: 250, max: 300 }).carbs_g).toEqual({ min: 0, max: 0 });
  });
});
