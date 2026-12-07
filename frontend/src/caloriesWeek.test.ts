import { describe, expect, it } from "vitest";
import { compareText } from "./caloriesWeek";
import { caloriesWeekJson } from "./test/caloriesWeekFixtures";

describe("compareText", () => {
  const w = caloriesWeekJson();
  it("less than last week, by the last day compared", () => {
    expect(compareText(w)).toBe("1,110 less than last week by Friday");
  });
  it("more than last week", () => {
    expect(compareText({ ...w, summary: { ...w.summary, diff: 240 } })).toBe("240 more than last week by Friday");
  });
  it("the same", () => {
    expect(compareText({ ...w, summary: { ...w.summary, diff: 0 } })).toBe("Same as last week by Friday");
  });
  describe("with nothing to compare, says why", () => {
    const none = { ...w, summary: { ...w.summary, diff: null } };
    const unlogged = (days: string[]) => w.lastWeek.map((d) => (days.includes(d.day) ? { ...d, logged: false, total: 0 } : d));
    it("the first day of the week", () => {
      expect(compareText({ ...none, today: "2026-11-30" })).toBe("First day of the week. Comparison starts tomorrow.");
    });
    it("the first day, when last week's first day wasn't logged: tomorrow won't have a comparison either", () => {
      expect(compareText({ ...none, today: "2026-11-30", lastWeek: unlogged(["2026-11-23"]) })).toBe("No matching days to compare yet");
    });
    it("later in the week, no finished day logged in both weeks", () => {
      expect(compareText(none)).toBe("No matching days to compare yet");
    });
    it("a past week has no yet", () => {
      expect(compareText({ ...none, today: "2026-12-20" })).toBe("No matching days to compare");
    });
    it("last week is empty, whatever day it is", () => {
      const lastWeek = unlogged(w.lastWeek.map((d) => d.day));
      expect(compareText({ ...none, lastWeek })).toBe("No food logged last week to compare with");
      expect(compareText({ ...none, lastWeek, today: "2026-11-30" })).toBe("No food logged last week to compare with");
    });
  });
  it("a past week runs to its last day", () => {
    expect(compareText({ ...w, compareThrough: "2026-12-06", summary: { ...w.summary, diff: 50 } })).toBe("50 more than last week by Sunday");
  });
});
