import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { setupTestApp, type TestApp } from "./helpers.js";
import { targets } from "../src/db/schema.js";

// The weekly calorie widgets' call (2026-12-04 design). Today is Friday 2026-12-04 in Denver.
let t: TestApp;
let userId: number;
let foodId: number;
beforeAll(async () => (t = await setupTestApp()));
beforeEach(async () => {
  await t.reset();
  userId = (await t.login()).id;
  t.clock.date = new Date("2026-12-04T19:00:00Z");
  // 1 serving = 10 calories, so quantity = calories / 10
  foodId = (await t.api("POST", "/api/my-foods", { name: "Ten", servings: [{ label: "1 piece", grams: 10 }], nutrients: { calories: 10 } })).body.food.id;
});
afterAll(async () => t.close());

const setWeekStart = async (weekStart: number) => {
  const me = (await t.api("GET", "/api/settings/me")).body;
  expect((await t.api("PUT", "/api/settings/me", { mealWindows: me.mealWindows, waterButtonsMl: me.waterButtonsMl, weekStart })).status).toBe(200);
};
const log = async (day: string, meal: string, calories: number) => {
  const r = await t.api("POST", "/api/log", { day, meal, food: { kind: "user_food", id: foodId }, servingIndex: 0, unit: "serving", quantity: calories / 10, fraction: 1 });
  expect(r.status).toBe(200);
};
const plan = (from = "2026-11-01", min = 1500, max = 2000) =>
  t.db.insert(targets).values({ userId, plan: null, effectiveFrom: from, caloriesMin: min, caloriesMax: max, proteinMin: 100, proteinMax: 130, fiberMin: 25, fiberMax: 35, waterMin: 2000, waterMax: 3000 });
const get = async (q = "") => (await t.api("GET", `/api/stats/calories-week${q}`)).body;

// The mockup week, Mon Nov 30 – Fri Dec 4: [breakfast, lunch, dinner, snacks]
const THIS_WEEK: [string, number[]][] = [
  ["2026-11-30", [320, 180, 520, 140]],
  ["2026-12-01", [290, 210, 820, 90]],
  ["2026-12-02", [340, 460, 560, 380]],
  ["2026-12-03", [300, 520, 1060, 250]],
  ["2026-12-04", [310, 640, 610, 120]],
];
const LAST_WEEK: [string, number][] = [
  ["2026-11-23", 1620], ["2026-11-24", 1880], ["2026-11-25", 1950], ["2026-11-26", 1540], ["2026-11-27", 2240], ["2026-11-28", 1720], ["2026-11-29", 2310],
];
const logMockup = async () => {
  for (const [day, [b, l, d, s]] of THIS_WEEK) {
    await log(day, "breakfast", b);
    await log(day, "lunch", l);
    await log(day, "dinner", d);
    // Tuesday's snack calories are a supplement: they count as Snacks/Other
    await log(day, day === "2026-12-01" ? "supplements" : "snacks", s);
  }
  for (const [day, cal] of LAST_WEEK) await log(day, "dinner", cal);
};

describe("GET /api/stats/calories-week", () => {
  it("adds up the week by day and meal, averaging finished logged days only (today is still going)", async () => {
    await setWeekStart(1);
    await plan();
    await logMockup();
    const w = await get();
    expect(w.weekStart).toBe("2026-11-30");
    expect(w.weekEnd).toBe("2026-12-06");
    expect(w.today).toBe("2026-12-04");
    expect(w.range).toEqual({ min: 1500, max: 2000 });
    expect(w.thisWeek.map((d: { total: number }) => d.total)).toEqual([1160, 1410, 1740, 2130, 1680, 0, 0]);
    expect(w.thisWeek.map((d: { logged: boolean }) => d.logged)).toEqual([true, true, true, true, true, false, false]);
    expect(w.thisWeek[1].byMeal).toEqual({ breakfast: 290, lunch: 210, dinner: 820, snacks: 90 });
    expect(w.summary.total).toBe(8120);
    expect(w.summary.loggedDays).toBe(5);
    expect(w.summary.avgPerLoggedDay).toBe(1610); // Mon–Thu
    expect(w.summary.meals).toEqual([
      { meal: "breakfast", total: 1560, avgPerLoggedDay: 313, share: 20 },
      { meal: "lunch", total: 2010, avgPerLoggedDay: 343, share: 21 },
      { meal: "dinner", total: 3570, avgPerLoggedDay: 740, share: 46 },
      { meal: "snacks", total: 980, avgPerLoggedDay: 215, share: 13 },
    ]);
  });

  it("compares with last week over the same finished days, and averages all of last week", async () => {
    await setWeekStart(1);
    await plan();
    await logMockup();
    const { compareThrough, lastWeek, summary } = await get();
    expect(compareThrough).toBe("2026-12-03");
    expect(lastWeek.map((d: { total: number }) => d.total)).toEqual([1620, 1880, 1950, 1540, 2240, 1720, 2310]);
    expect(summary.thisWeekToDate).toBe(6440);
    expect(summary.lastWeekToDate).toBe(6990);
    expect(summary.diff).toBe(-550);
    expect(summary.lastWeekAvg).toBe(1894);
  });

  it("judges each logged day against its range; today is not counted as under or in range yet", async () => {
    await setWeekStart(1);
    await plan();
    await logMockup();
    const w = await get();
    expect(w.thisWeek.map((d: { status: string | null }) => d.status)).toEqual(["below", "below", "in", "above", "in", null, null]);
    expect([w.summary.daysUnder, w.summary.daysInRange, w.summary.daysOver]).toEqual([2, 1, 1]);
  });

  it("today counts as over as soon as it passes the limit", async () => {
    await setWeekStart(1);
    await plan();
    await log("2026-12-04", "breakfast", 2100);
    const { summary: s } = await get();
    expect([s.daysUnder, s.daysInRange, s.daysOver]).toEqual([0, 0, 1]);
  });

  it("breakfast this morning doesn't pull the average down, and an unlogged day last week isn't compared as 0", async () => {
    await setWeekStart(4); // Thursday, so today (Friday) is the week's second day
    await plan();
    await log("2026-11-27", "dinner", 1060); // last week's Friday: the first day ever logged
    await log("2026-11-28", "dinner", 2100);
    await log("2026-12-03", "dinner", 2000);
    await log("2026-12-04", "breakfast", 730);
    const { summary: s } = await get();
    expect(s.total).toBe(2730);
    expect(s.avgPerLoggedDay).toBe(2000);
    expect(s.diff).toBeNull();
    expect(s.lastWeekAvg).toBe(1580);
    expect([s.daysUnder, s.daysInRange, s.daysOver]).toEqual([0, 1, 0]);
    expect(s.meals[0]).toEqual({ meal: "breakfast", total: 730, avgPerLoggedDay: 0, share: 0 });
  });

  it("on the first day of the week there is no average yet (it would only repeat the total), and nothing to compare; meals show today so far", async () => {
    await setWeekStart(5); // Friday = today
    await log("2026-11-27", "dinner", 1800);
    await log("2026-12-04", "breakfast", 700);
    const { summary: s } = await get();
    expect(s.total).toBe(700);
    expect(s.avgPerLoggedDay).toBeNull();
    expect(s.meals[0]).toEqual({ meal: "breakfast", total: 700, avgPerLoggedDay: 700, share: 100 });
    expect(s.diff).toBeNull();
    expect(s.lastWeekAvg).toBe(1800);
  });

  it("a day in a past week compares the whole week", async () => {
    await setWeekStart(1);
    await logMockup();
    const w = await get("?day=2026-11-25");
    expect(w.weekStart).toBe("2026-11-23");
    expect(w.compareThrough).toBe("2026-11-29");
    expect(w.summary.total).toBe(13260);
    expect(w.summary.diff).toBeNull(); // nothing logged the week before
  });

  it("a day in next week (picked ahead) shows an empty week and last week, without a comparison", async () => {
    await setWeekStart(1);
    await logMockup();
    const w = await get("?day=2026-12-08");
    expect(w.weekStart).toBe("2026-12-07");
    expect(w.summary.loggedDays).toBe(0);
    expect(w.lastWeek[0].total).toBe(1160);
    expect(w.summary.diff).toBeNull();
  });

  it("follows the person's week start", async () => {
    await setWeekStart(0);
    await logMockup();
    const w = await get();
    expect(w.weekStart).toBe("2026-11-29");
    expect(w.weekEnd).toBe("2026-12-05");
    expect(w.thisWeek[0].total).toBe(2310); // Sunday Nov 29
  });

  it("with no plan: no range and no day judged", async () => {
    await setWeekStart(1);
    await logMockup();
    const w = await get();
    expect(w.range).toBeNull();
    expect(w.thisWeek.every((d: { status: unknown }) => d.status === null)).toBe(true);
    expect([w.summary.daysUnder, w.summary.daysInRange, w.summary.daysOver]).toEqual([0, 0, 0]);
  });

  it("an empty week has no average and no shares", async () => {
    const w = await get();
    expect(w.summary.total).toBe(0);
    expect(w.summary.avgPerLoggedDay).toBeNull();
    expect(w.summary.lastWeekAvg).toBeNull();
    expect(w.summary.meals.every((m: { share: unknown; avgPerLoggedDay: unknown }) => m.share === null && m.avgPerLoggedDay === null)).toBe(true);
  });

  it("a day with only water isn't a logged day", async () => {
    await setWeekStart(1);
    expect((await t.api("POST", "/api/log", { day: "2026-12-02", meal: "supplements", water_ml: 500 })).status).toBe(200);
    const w = await get();
    expect(w.thisWeek[2]).toMatchObject({ logged: false, total: 0 });
    expect(w.summary.loggedDays).toBe(0);
  });

  it("only counts the signed-in person's food", async () => {
    await setWeekStart(1);
    await log("2026-12-01", "lunch", 500);
    const other = await t.createUser("sam");
    t.setToken(other.token);
    expect((await get()).summary.total).toBe(0);
  });

  it("needs sign-in and a real date", async () => {
    expect((await t.api("GET", "/api/stats/calories-week?day=2026-13-40")).status).toBe(400);
    t.setToken("");
    expect((await t.api("GET", "/api/stats/calories-week")).status).toBe(401);
  });
});
