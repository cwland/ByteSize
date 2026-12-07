import { describe, expect, it } from "vitest";
import { avgPerLogged, compare, shares, weekMealOf, type DayIn } from "../src/lib/caloriesWeek.js";

const day = (i: number, total: number, logged = true): DayIn => ({ day: `2026-11-${String(30 + i).padStart(2, "0")}`, logged, total, status: null });
const week = (totals: (number | null)[]) => totals.map((t, i) => day(i, t ?? 0, t !== null));

describe("weekMealOf", () => {
  it("keeps the four meals and folds supplements and anything else into snacks", () => {
    expect(weekMealOf("dinner")).toBe("dinner");
    expect(weekMealOf("breakfast")).toBe("breakfast");
    expect(weekMealOf("supplements")).toBe("snacks");
    expect(weekMealOf("other")).toBe("snacks");
  });
});

describe("shares", () => {
  it("rounds to whole percents", () => {
    expect(shares({ breakfast: 1560, lunch: 2010, dinner: 3570, snacks: 980 })).toEqual({ breakfast: 19, lunch: 25, dinner: 44, snacks: 12 });
  });
  it("always adds to 100 (largest remainder, ties in meal order)", () => {
    const s = shares({ breakfast: 1, lunch: 1, dinner: 1, snacks: 0 })!;
    expect(s).toEqual({ breakfast: 34, lunch: 33, dinner: 33, snacks: 0 });
    expect(Object.values(s).reduce((a, b) => a + b, 0)).toBe(100);
  });
  it("is null when nothing was eaten", () => {
    expect(shares({ breakfast: 0, lunch: 0, dinner: 0, snacks: 0 })).toBeNull();
  });
});

describe("avgPerLogged", () => {
  it("averages only logged days", () => {
    expect(avgPerLogged(week([1160, 1410, 1740, 2130, 1680, null, null]))).toBe(1624);
  });
  it("is null with nothing logged", () => {
    expect(avgPerLogged(week([null, null, null, null, null, null, null]))).toBeNull();
  });
});

describe("compare", () => {
  const thisWeek = week([1160, 1410, 1740, 2130, 1680, null, null]);
  it("compares the same days so far", () => {
    expect(compare(thisWeek, week([1620, 1880, 1950, 1540, 2240, 1720, 2310]), 4)).toEqual({ thisWeekToDate: 8120, lastWeekToDate: 9230, diff: -1110 });
  });
  it("counts only the days logged in both weeks", () => {
    expect(compare(week([2000, 1900, null]), week([null, 1500, 1800]), 2)).toEqual({ thisWeekToDate: 1900, lastWeekToDate: 1500, diff: 400 });
  });
  it("has no difference when last week has nothing logged in that span", () => {
    expect(compare(thisWeek, week([null, null, null, null, null, 1720, 2310]), 4).diff).toBeNull();
  });
});
