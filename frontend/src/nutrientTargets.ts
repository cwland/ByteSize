import type { ExtraNutrient, LimitNutrient, Range } from "./types";
import { fmt } from "./units";

// The nutrient targets added in 1.1.0, in the order they're listed. A limit is a range from 0, written "under N"; the
// USDA Dietary Guidelines for Americans 2025–2030 give a number for each of them.
export const EXTRA_ROWS: { key: ExtraNutrient; label: string; unit: "g" | "mg" }[] = [
  { key: "carbs_g", label: "Carbs", unit: "g" },
  { key: "fat_g", label: "Fat", unit: "g" },
  { key: "saturated_fat_g", label: "Saturated fat", unit: "g" },
  { key: "added_sugar_g", label: "Added sugar", unit: "g" },
  { key: "sodium_mg", label: "Sodium", unit: "mg" },
];
export const LIMITS: LimitNutrient[] = ["saturated_fat_g", "added_sugar_g", "sodium_mg"];
export const isLimit = (k: string): k is LimitNutrient => (LIMITS as string[]).includes(k);
const rowOf = (k: string) => EXTRA_ROWS.find((r) => r.key === k)!;

/** "under 2,300 mg" for a limit, "127–226 g" for the others. */
export const rangeText = (key: ExtraNutrient, r: Range) => (isLimit(key) ? `under ${fmt(r.max)} ${rowOf(key).unit}` : `${fmt(r.min)}–${fmt(r.max)} ${rowOf(key).unit}`);

/** The guideline as a number for a day of up to `calories`; null when it needs calories and there are none yet. */
export function guidelineMax(key: LimitNutrient, calories: number): number | null {
  if (key === "sodium_mg") return 2300;
  if (!(calories > 0)) return null;
  return Math.round(calories / (key === "added_sugar_g" ? 40 : 90)); // 10% of calories, at 4 or 9 a gram
}

export function guidelineText(key: LimitNutrient, calories: number): string {
  const max = guidelineMax(key, calories);
  if (key === "sodium_mg") return `USDA: under ${fmt(max!)} mg`;
  return `USDA: under 10% of calories${max === null ? "" : ` (about ${fmt(max)} g)`}`;
}

export const foodsWithout = (n: number) => `${n} ${n === 1 ? "food" : "foods"} had no`;

/** "3 foods had no sodium data": those foods count as 0, so a low figure may be a gap. Null for none, or not a limit. */
export const missingText = (key: string, n: number | undefined): string | null => (n && isLimit(key) ? `${foodsWithout(n)} ${rowOf(key).label.toLowerCase()} data` : null);
