import { describe, expect, it } from "vitest";
import { compareText, weekRangeText } from "./caloriesWeek";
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
  it("nothing to compare with", () => {
    expect(compareText({ ...w, summary: { ...w.summary, diff: null } })).toBe("Nothing logged last week to compare");
  });
  it("a past week runs to its last day", () => {
    expect(compareText({ ...w, compareThrough: "2026-12-06", summary: { ...w.summary, diff: 50 } })).toBe("50 more than last week by Sunday");
  });
});

describe("weekRangeText", () => {
  it("names the week's first and last days", () => {
    expect(weekRangeText(caloriesWeekJson())).toBe("Nov 30 – Dec 6");
  });
  it("one month written once", () => {
    expect(weekRangeText(caloriesWeekJson({ weekStart: "2026-12-07", weekEnd: "2026-12-13" }))).toBe("Dec 7 – 13");
  });
});
