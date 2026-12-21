// Pure maths for the chart widgets (0.28.0): range status, macro shares, steps goal per day, side effects by day since the shot.
import { addDays, daysBetween } from "./days.js";
import { largestRemainderPercents } from "./caloriesWeek.js";

export type RangeStatus = "below" | "in" | "above" | null;

/** Where a value sits against a min..max range (both ends are "in"); null without a range. */
export function statusOf(value: number, range: { min: number; max: number } | null): RangeStatus {
  if (!range) return null;
  return value < range.min ? "below" : value > range.max ? "above" : "in";
}

/** Whole percents of the calories from protein (4 cal/g), carbs (4) and fat (9) that add to 100; null when there are none. */
export function macroShares(g: { protein: number; carbs: number; fat: number }): { protein: number; carbs: number; fat: number } | null {
  const out = largestRemainderPercents([g.protein * 4, g.carbs * 4, g.fat * 9]);
  return out && { protein: out[0], carbs: out[1], fat: out[2] };
}

/** Days in a YYYY-MM month. */
function daysInMonth(day: string): number {
  const [y, m] = day.split("-").map(Number);
  return new Date(Date.UTC(y, m, 0)).getUTCDate();
}

/**
 * The steps goal as a per-day figure: an average is the target as it is; a weekly total is target / 7; a monthly total is
 * target / the days in `day`'s month. No goal, or a total over "all" (no per-day figure), gives null.
 */
export function stepsGoalPerDay(
  goal: { target: number; period: "week" | "month" | "all"; measure: "total" | "avg" } | null,
  day: string,
): number | null {
  if (!goal) return null;
  if (goal.measure === "avg") return goal.target;
  if (goal.period === "week") return goal.target / 7;
  if (goal.period === "month") return goal.target / daysInMonth(day);
  return null;
}

/**
 * Side effects by days since the latest shot (index 0-6): each check-in on/before `today` and on/after the first shot counts
 * at its days-since-shot; an effect is averaged over the check-ins at that index that include it, to 1 decimal.
 */
export function averageSideEffects(
  shotDays: string[],
  effects: { day: string; effects: Record<string, number> }[],
  today: string,
): Record<string, number>[] {
  const shots = [...shotDays].sort();
  const sums: Record<string, { total: number; n: number }>[] = Array.from({ length: 7 }, () => ({}));
  for (const c of effects) {
    if (c.day > today) continue;
    const latest = shots.filter((s) => s <= c.day).pop();
    if (!latest) continue;
    const i = daysBetween(latest, c.day);
    if (i > 6) continue;
    for (const [k, v] of Object.entries(c.effects)) {
      const cell = (sums[i][k] ??= { total: 0, n: 0 });
      cell.total += v;
      cell.n++;
    }
  }
  return sums.map((byEffect) => Object.fromEntries(Object.entries(byEffect).map(([k, { total, n }]) => [k, Math.round((total / n) * 10) / 10])));
}

/** Every day (YYYY-MM-DD) of a YYYY-MM month. */
export function monthDays(month: string): string[] {
  const first = `${month}-01`;
  return Array.from({ length: daysInMonth(first) }, (_, i) => addDays(first, i));
}

/** The nutrients the "Nutrients this week" widget can show, in the order its chips run. */
export const STAT_NUTRIENTS = ["calories", "protein_g", "fiber_g", "carbs_g", "fat_g", "saturated_fat_g", "added_sugar_g", "sodium_mg"] as const;
export type StatNutrient = (typeof STAT_NUTRIENTS)[number];

/** Protein and fibre: going over the range is fine (info, not a warning). */
export const MORE_IS_FINE: Record<StatNutrient, boolean> = {
  calories: false, protein_g: true, fiber_g: true, carbs_g: false, fat_g: false, saturated_fat_g: false, added_sugar_g: false, sodium_mg: false,
};

/** Calories and sodium (mg) whole, grams to 1 decimal. */
export const roundStat = (nutrient: string, v: number): number => (nutrient === "calories" || nutrient === "sodium_mg" ? Math.round(v) : Math.round(v * 10) / 10);

/** The mean of the values; null with none (never NaN). */
export const meanOf = (values: readonly number[]): number | null => (values.length ? values.reduce((a, v) => a + v, 0) / values.length : null);
