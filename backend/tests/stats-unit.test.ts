import { describe, expect, it } from "vitest";
import { averageSideEffects, macroShares, meanOf, monthDays, roundStat, statusOf, stepsGoalPerDay } from "../src/lib/stats.js";

describe("statusOf", () => {
  it("compares a value with its range", () => {
    expect(statusOf(105, { min: 110, max: 130 })).toBe("below");
    expect(statusOf(110, { min: 110, max: 130 })).toBe("in");
    expect(statusOf(130, { min: 110, max: 130 })).toBe("in");
    expect(statusOf(131, { min: 110, max: 130 })).toBe("above");
  });
  it("is null without a range", () => {
    expect(statusOf(120, null)).toBeNull();
  });
});

describe("macroShares", () => {
  it("gives whole percents of macro calories (4/4/9 per gram)", () => {
    expect(macroShares({ protein: 134, carbs: 127, fat: 41 })).toEqual({ protein: 38, carbs: 36, fat: 26 });
  });
  it("is null with no calories", () => {
    expect(macroShares({ protein: 0, carbs: 0, fat: 0 })).toBeNull();
  });
  it("always adds to 100", () => {
    for (const g of [{ protein: 1, carbs: 1, fat: 1 }, { protein: 33, carbs: 33, fat: 34 }, { protein: 7, carbs: 90, fat: 3 }]) {
      const s = macroShares(g)!;
      expect(s.protein + s.carbs + s.fat).toBe(100);
    }
  });
});

describe("stepsGoalPerDay", () => {
  it("returns an average target as it is", () => {
    expect(stepsGoalPerDay({ target: 8000, period: "week", measure: "avg" }, "2026-12-19")).toBe(8000);
  });
  it("divides a weekly total by 7", () => {
    expect(stepsGoalPerDay({ target: 56000, period: "week", measure: "total" }, "2026-12-19")).toBe(8000);
  });
  it("divides a monthly total by that month's days", () => {
    expect(stepsGoalPerDay({ target: 248000, period: "month", measure: "total" }, "2026-12-19")).toBe(8000);
    expect(stepsGoalPerDay({ target: 224000, period: "month", measure: "total" }, "2026-02-10")).toBe(8000);
  });
  it("is null with no goal, or a total over all time", () => {
    expect(stepsGoalPerDay(null, "2026-12-19")).toBeNull();
    expect(stepsGoalPerDay({ target: 1000000, period: "all", measure: "total" }, "2026-12-19")).toBeNull();
  });
  it("treats an average over all time as the per-day target", () => {
    expect(stepsGoalPerDay({ target: 7000, period: "all", measure: "avg" }, "2026-12-19")).toBe(7000);
  });
});

describe("averageSideEffects", () => {
  const shots = ["2026-12-07", "2026-12-14"];
  it("averages each effect by days since the latest shot", () => {
    const out = averageSideEffects(shots, [{ day: "2026-12-08", effects: { nausea: 2 } }, { day: "2026-12-15", effects: { nausea: 1 } }], "2026-12-19");
    expect(out).toHaveLength(7);
    expect(out[1].nausea).toBe(1.5);
    expect(out[0]).toEqual({});
  });
  it("averages only the check-ins that include the effect, to 1 decimal", () => {
    const out = averageSideEffects(
      ["2026-12-01"],
      [{ day: "2026-12-03", effects: { nausea: 1, fatigue: 3 } }, { day: "2026-12-03", effects: { nausea: 2 } }, { day: "2026-12-03", effects: { nausea: 2 } }],
      "2026-12-19",
    );
    expect(out[2]).toEqual({ nausea: 1.7, fatigue: 3 });
  });
  it("ignores day 7 onwards", () => {
    const out = averageSideEffects(["2026-12-07"], [{ day: "2026-12-14", effects: { nausea: 5 } }], "2026-12-19");
    expect(out.every((o) => Object.keys(o).length === 0)).toBe(true);
  });
  it("ignores check-ins before the first shot and after today", () => {
    const out = averageSideEffects(["2026-12-07"], [{ day: "2026-12-06", effects: { nausea: 5 } }, { day: "2026-12-09", effects: { nausea: 4 } }], "2026-12-08");
    expect(out.every((o) => Object.keys(o).length === 0)).toBe(true);
  });
});

describe("monthDays", () => {
  it("lists every day of the month", () => {
    expect(monthDays("2026-02")).toHaveLength(28);
    expect(monthDays("2028-02")).toHaveLength(29);
    expect(monthDays("2026-12")[0]).toBe("2026-12-01");
    expect(monthDays("2026-12")[30]).toBe("2026-12-31");
  });
});

describe("meanOf and roundStat", () => {
  it("averages, with null (not NaN) for nothing", () => {
    expect(meanOf([100, 200, 300])).toBe(200);
    expect(meanOf([])).toBeNull();
  });
  it("rounds calories whole and grams to one decimal", () => {
    expect(roundStat("calories", 1234.5)).toBe(1235);
    expect(roundStat("protein_g", 95.46)).toBe(95.5);
  });
});
