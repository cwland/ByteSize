import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { setupTestApp, type TestApp } from "./helpers.js";
import { goals, targets, userBody } from "../src/db/schema.js";

// The chart widgets' calls (0.28.0 design). Today is Saturday 2026-12-19, noon in Denver; weeks start Monday unless said.
let t: TestApp;
let userId: number;
let n = 0;
beforeAll(async () => (t = await setupTestApp()));
// A brand-new account (alex) on Saturday noon in Denver, weeks starting Monday
const fresh = async () => {
  await t.reset();
  userId = (await t.login()).id;
  t.clock.date = new Date("2026-12-19T19:00:00Z");
  await setWeekStart(1);
};
beforeEach(fresh);
afterAll(async () => t.close());

const setWeekStart = async (weekStart: number) => {
  const me = (await t.api("GET", "/api/settings/me")).body;
  expect((await t.api("PUT", "/api/settings/me", { mealWindows: me.mealWindows, waterButtonsMl: me.waterButtonsMl, weekStart })).status).toBe(200);
};
// One entry on `day` holding exactly these nutrients
const eat = async (day: string, nutrients: Record<string, number>, meal = "lunch") => {
  const f = await t.api("POST", "/api/my-foods", { name: `Food ${++n}`, servings: [{ label: "1 piece", grams: 10 }], nutrients });
  const r = await t.api("POST", "/api/log", { day, meal, food: { kind: "user_food", id: f.body.food.id }, servingIndex: 0, unit: "serving", quantity: 1, fraction: 1 });
  expect(r.status).toBe(200);
};
const plan = (from = "2026-11-01", over: Partial<typeof targets.$inferInsert> = {}) =>
  t.db.insert(targets).values({ userId, plan: null, effectiveFrom: from, caloriesMin: 1500, caloriesMax: 2000, proteinMin: 110, proteinMax: 130, fiberMin: 25, fiberMax: 35, waterMin: 2000, waterMax: 3000, ...over });
const get = async (path: string, q = "") => (await t.api("GET", `/api/stats/${path}${q}`)).body;
const PROTEIN: [string, number][] = [["2026-12-14", 124], ["2026-12-15", 98], ["2026-12-16", 131], ["2026-12-17", 115], ["2026-12-18", 108], ["2026-12-19", 72]];
const logProtein = async () => {
  for (const [d, p] of PROTEIN) await eat(d, { calories: 100, protein_g: p });
};

describe("GET /api/stats/nutrient-week", () => {
  it("judges each day, counts finished logged days only, and averages every logged day", async () => {
    await plan();
    await logProtein();
    const w = await get("nutrient-week", "?nutrient=protein_g");
    expect(w).toMatchObject({ weekStart: "2026-12-14", weekEnd: "2026-12-20", today: "2026-12-19", nutrient: "protein_g", moreIsFine: true, range: { min: 110, max: 130 } });
    expect(w.days).toHaveLength(7);
    expect(w.days.map((d: any) => d.status)).toEqual(["in", "below", "above", "in", "below", "below", null]);
    expect(w.days.map((d: any) => d.total)).toEqual([124, 98, 131, 115, 108, 72, 0]);
    expect(w.days.map((d: any) => d.isToday)).toEqual([false, false, false, false, false, true, false]);
    expect(w.days[6]).toMatchObject({ day: "2026-12-20", logged: false, total: 0, status: null });
    expect(w.days[0]).toMatchObject({ rangeMin: 110, rangeMax: 130, logged: true });
    expect(w.summary).toEqual({ avgPerLoggedDay: 108, loggedDays: 5, daysBelow: 2, daysIn: 2, daysAbove: 1 });
  });

  it("starts the week on Sunday when the person does", async () => {
    await setWeekStart(0);
    await plan();
    await logProtein();
    const w = await get("nutrient-week", "?nutrient=protein_g");
    expect(w.weekStart).toBe("2026-12-13");
    expect(w.weekEnd).toBe("2026-12-19");
    expect(w.days.map((d: any) => d.logged)).toEqual([false, true, true, true, true, true, true]);
  });

  it("judges each day against the plan in force that day", async () => {
    await plan();
    await plan("2026-12-17", { proteinMin: 120, proteinMax: 140 });
    await logProtein();
    const w = await get("nutrient-week", "?nutrient=protein_g");
    expect(w.days[2]).toMatchObject({ rangeMin: 110, status: "above" });
    expect(w.days[3]).toMatchObject({ rangeMin: 120, rangeMax: 140, total: 115, status: "below" });
    expect(w.range).toEqual({ min: 120, max: 140 });
    expect((await get("nutrient-week", "?nutrient=protein_g&day=2026-12-15")).range).toEqual({ min: 110, max: 130 });
  });

  it("calories: over is not fine, and judges as the calorie days do", async () => {
    await plan();
    await eat("2026-12-14", { calories: 2300 });
    await eat("2026-12-15", { calories: 1800 });
    const w = await get("nutrient-week");
    expect(w).toMatchObject({ nutrient: "calories", moreIsFine: false, range: { min: 1500, max: 2000 } });
    expect(w.days.slice(0, 3).map((d: any) => d.status)).toEqual(["above", "in", null]);
    expect(w.summary).toEqual({ avgPerLoggedDay: 2050, loggedDays: 2, daysBelow: 0, daysIn: 1, daysAbove: 1 });
  });

  it("lists the nutrients with a range and their averages", async () => {
    await plan();
    await eat("2026-12-14", { calories: 1800, protein_g: 120, fiber_g: 20.5 });
    await eat("2026-12-15", { calories: 1700, protein_g: 140, fiber_g: 30 });
    const w = await get("nutrient-week");
    expect(w.available).toEqual([
      { nutrient: "calories", avgPerLoggedDay: 1750, status: "in", missing: 0 },
      { nutrient: "protein_g", avgPerLoggedDay: 130, status: "in", missing: 0 },
      { nutrient: "fiber_g", avgPerLoggedDay: 25.3, status: "in", missing: 0 },
    ]);
  });

  const LIMITS = { carbsMin: 150, carbsMax: 200, fatMin: 40, fatMax: 70, saturatedFatMin: 0, saturatedFatMax: 20, addedSugarMin: 0, addedSugarMax: 50, sodiumMin: 0, sodiumMax: 2300 };
  it("judges a limit from 0: under it is in range, over it is over, and says which foods had no data", async () => {
    await plan("2026-11-01", LIMITS);
    await eat("2026-12-14", { calories: 500, sodium_mg: 2400.4 });
    await eat("2026-12-15", { calories: 500, sodium_mg: 0 });
    await eat("2026-12-15", { calories: 500 });
    await eat("2026-12-15", { calories: 500 });
    await eat("2026-12-19", { calories: 500 }); // today
    const w = await get("nutrient-week", "?nutrient=sodium_mg");
    expect(w).toMatchObject({ moreIsFine: false, range: { min: 0, max: 2300 } });
    expect(w.days.slice(0, 3).map((d: any) => [d.total, d.status, d.missing])).toEqual([[2400, "above", 0], [0, "in", 2], [0, null, 0]]);
    expect(w.days[5]).toMatchObject({ isToday: true, missing: 1 });
    expect(w.summary).toMatchObject({ avgPerLoggedDay: 800, daysBelow: 0, daysIn: 1, daysAbove: 1 });
    expect(w.available.map((a: any) => a.nutrient)).toEqual(["calories", "protein_g", "fiber_g", "carbs_g", "fat_g", "saturated_fat_g", "added_sugar_g", "sodium_mg"]);
    expect(w.available.find((a: any) => a.nutrient === "sodium_mg")).toEqual({ nutrient: "sodium_mg", avgPerLoggedDay: 800, status: "in", missing: 3 });
    // Only the limits say so
    expect((await get("nutrient-week", "?nutrient=carbs_g")).days[0]).toMatchObject({ status: "below", missing: 0 });
  });

  it("days before nutrient targets have no status, and a plan without them doesn't list them", async () => {
    await plan();
    await plan("2026-12-16", LIMITS);
    await eat("2026-12-14", { calories: 500, sodium_mg: 3000 });
    await eat("2026-12-17", { calories: 500, sodium_mg: 3000 });
    const w = await get("nutrient-week", "?nutrient=sodium_mg");
    expect(w.days[0]).toMatchObject({ total: 3000, status: null, rangeMax: null });
    expect(w.days[3].status).toBe("above");
    expect((await get("nutrient-week", "?day=2026-12-14")).available.map((a: any) => a.nutrient)).toEqual(["calories", "protein_g", "fiber_g"]);
  });

  it("with no plan or nothing logged: no ranges, no statuses, no averages, no NaN", async () => {
    await eat("2026-12-14", { calories: 500, protein_g: 20 });
    const w = await get("nutrient-week");
    expect(w.range).toBeNull();
    expect(w.days.every((d: any) => d.status === null && d.rangeMin === null && d.rangeMax === null)).toBe(true);
    expect(w.available).toEqual([]);
    expect(w.summary).toEqual({ avgPerLoggedDay: 500, loggedDays: 1, daysBelow: 0, daysIn: 0, daysAbove: 0 });
    await fresh();
    const empty = await get("nutrient-week", "?nutrient=fiber_g");
    expect(empty.summary).toEqual({ avgPerLoggedDay: null, loggedDays: 0, daysBelow: 0, daysIn: 0, daysAbove: 0 });
    expect(JSON.stringify(empty)).not.toContain("NaN");
  });

  it("rejects an unknown nutrient or day, counts food only (water alone isn't a logged day), ignores other people's entries and needs sign-in", async () => {
    await plan();
    expect((await t.api("GET", "/api/stats/nutrient-week?nutrient=sodium")).status).toBe(400);
    expect((await t.api("POST", "/api/log", { day: "2026-12-14", water_ml: 500 })).status).toBe(200);
    expect((await get("nutrient-week")).days[0].logged).toBe(false);
    await eat("2026-12-15", { calories: 900 });
    expect((await t.api("GET", "/api/stats/nutrient-week?day=2026-12-32")).status).toBe(400);
    const blair = await t.createUser("blair");
    t.setToken(blair.token);
    const w = await get("nutrient-week");
    expect(w.days.every((d: any) => !d.logged && d.total === 0)).toBe(true);
    t.setToken("");
    expect((await t.api("GET", "/api/stats/nutrient-week")).status).toBe(401);
  });
});

describe("GET /api/stats/calories-month", () => {
  it("judges each day, leaves water-only days unlogged and marks the days to come", async () => {
    await plan();
    await eat("2026-12-05", { calories: 1800 });
    await eat("2026-12-06", { calories: 2400 });
    await eat("2026-12-07", { calories: 900 });
    expect((await t.api("POST", "/api/log", { day: "2026-12-18", water_ml: 500 })).status).toBe(200);
    const m = await get("calories-month");
    expect(m).toMatchObject({ month: "2026-12", today: "2026-12-19" });
    expect(m.days).toHaveLength(31);
    expect(m.days[4]).toMatchObject({ day: "2026-12-05", logged: true, total: 1800, status: "in", future: false });
    expect(m.days[5]).toMatchObject({ day: "2026-12-06", status: "above" });
    expect(m.days[6].status).toBe("below");
    expect(m.days[17]).toMatchObject({ day: "2026-12-18", logged: false, total: 0, status: null, future: false });
    expect(m.days[19]).toMatchObject({ day: "2026-12-20", future: true, logged: false, status: null });
    expect(m.summary).toEqual({ inRange: 1, under: 1, over: 1, notLogged: 16, daysSoFar: 19 });
  });

  it("takes any month; a past month is whole, a future month has no days so far", async () => {
    await plan();
    await eat("2026-11-10", { calories: 1600 });
    const nov = await get("calories-month", "?month=2026-11");
    expect(nov.summary).toEqual({ inRange: 1, under: 0, over: 0, notLogged: 29, daysSoFar: 30 });
    expect(nov.days.every((d: any) => !d.future)).toBe(true);
    const jan = await get("calories-month", "?month=2027-01");
    expect(jan.summary).toEqual({ inRange: 0, under: 0, over: 0, notLogged: 0, daysSoFar: 0 });
    expect(jan.days.every((d: any) => d.future)).toBe(true);
  });

  it("judges a day by the plan in force that day, and has no status without a plan", async () => {
    await plan("2026-12-01");
    await plan("2026-12-10", { caloriesMin: 1000, caloriesMax: 1400 });
    await eat("2026-12-09", { calories: 1700 });
    await eat("2026-12-11", { calories: 1700 });
    const m = await get("calories-month");
    expect(m.days[8].status).toBe("in");
    expect(m.days[10].status).toBe("above");
    await fresh();
    await eat("2026-12-09", { calories: 1700 });
    const none = await get("calories-month");
    expect(none.days[8]).toMatchObject({ logged: true, total: 1700, status: null });
  });

  it("rejects a bad month, only counts the person's own entries and needs sign-in", async () => {
    expect((await t.api("GET", "/api/stats/calories-month?month=2026-13")).status).toBe(400);
    await eat("2026-12-05", { calories: 1800 });
    const blair = await t.createUser("blair");
    t.setToken(blair.token);
    expect((await get("calories-month")).summary.notLogged).toBe(19);
    t.setToken("");
    expect((await t.api("GET", "/api/stats/calories-month")).status).toBe(401);
  });
});

describe("GET /api/stats/macros", () => {
  it("gives the day's grams and shares, and logged-day averages for this and last week", async () => {
    await eat("2026-12-19", { calories: 1500, protein_g: 134, carbs_g: 127, fat_g: 41 });
    await eat("2026-12-18", { calories: 1000, protein_g: 100, carbs_g: 100, fat_g: 30 });
    await eat("2026-12-16", { calories: 2000, protein_g: 150, carbs_g: 150, fat_g: 50 });
    await eat("2026-12-10", { calories: 1000, protein_g: 80, carbs_g: 120, fat_g: 20 });
    const m = await get("macros");
    expect(m.day).toEqual({ calories: 1500, protein_g: 134, carbs_g: 127, fat_g: 41, shares: { protein: 38, carbs: 36, fat: 26 }, loggedDays: 1 });
    expect(m.thisWeek).toMatchObject({ calories: 1500, protein_g: 128, carbs_g: 125.7, fat_g: 40.3, loggedDays: 3 });
    expect(m.thisWeek.shares.protein + m.thisWeek.shares.carbs + m.thisWeek.shares.fat).toBe(100);
    expect(m.lastWeek).toEqual({ calories: 1000, protein_g: 80, carbs_g: 120, fat_g: 20, shares: { protein: 33, carbs: 49, fat: 18 }, loggedDays: 1 });
  });

  it("an empty day or week has null shares and zero logged days", async () => {
    await eat("2026-12-19", { calories: 500, protein_g: 20 });
    const m = await get("macros");
    expect(m.lastWeek).toEqual({ calories: 0, protein_g: 0, carbs_g: 0, fat_g: 0, shares: null, loggedDays: 0 });
    const other = await get("macros", "?day=2026-12-12");
    expect(other.day.shares).toBeNull();
    expect(other.day.loggedDays).toBe(0);
    expect(JSON.stringify(other)).not.toContain("NaN");
  });

  it("Sunday weeks: this week is Dec 13–19, last week Dec 6–12", async () => {
    await setWeekStart(0);
    await eat("2026-12-13", { calories: 400, protein_g: 10, carbs_g: 10, fat_g: 10 });
    await eat("2026-12-12", { calories: 600, protein_g: 20, carbs_g: 20, fat_g: 20 });
    await eat("2026-12-06", { calories: 800, protein_g: 30, carbs_g: 30, fat_g: 30 });
    const m = await get("macros");
    expect(m.thisWeek).toMatchObject({ calories: 400, loggedDays: 1 });
    expect(m.lastWeek).toMatchObject({ calories: 700, loggedDays: 2 });
    await setWeekStart(1);
    const mon = await get("macros");
    expect(mon.thisWeek.loggedDays).toBe(0); // Dec 14–20: nothing yet
    expect(mon.lastWeek.loggedDays).toBe(2); // Dec 7–13: the 12th and 13th
  });

  it("needs sign-in and a real day, and never counts another person's entries", async () => {
    await eat("2026-12-19", { calories: 500, protein_g: 20 });
    expect((await t.api("GET", "/api/stats/macros?day=nope")).status).toBe(400);
    const blair = await t.createUser("blair");
    t.setToken(blair.token);
    expect((await get("macros")).day.loggedDays).toBe(0);
    t.setToken("");
    expect((await t.api("GET", "/api/stats/macros")).status).toBe(401);
  });
});

describe("GET /api/stats/steps-week", () => {
  const STEPS: [string, number][] = [["2026-12-14", 9120], ["2026-12-15", 6480], ["2026-12-16", 10340], ["2026-12-17", 8210], ["2026-12-18", 7650], ["2026-12-19", 4120]];
  const logSteps = async () => {
    for (const [d, s] of STEPS) expect((await t.api("PUT", `/api/steps/${d}`, { steps: s })).status).toBe(200);
  };
  const goal = (body: Record<string, unknown>) => t.api("POST", "/api/goals", { type: "steps", start: "2026-12-14", end: "2026-12-20", period: "week", ...body });

  it("counts full days against the goal per day, and sums the workouts", async () => {
    await logSteps();
    expect((await goal({ measure: "average", target: 8000 })).status).toBe(200);
    await t.api("POST", "/api/workouts", { day: "2026-12-15", type: "run", minutes: 30, calories: 300 });
    await t.api("POST", "/api/workouts", { day: "2026-12-19", type: "walk", minutes: 20, calories: 90 });
    await t.api("POST", "/api/workouts", { day: "2026-12-19", type: "yoga", minutes: 20 });
    const w = await get("steps-week");
    expect(w).toMatchObject({ weekStart: "2026-12-14", weekEnd: "2026-12-20", today: "2026-12-19", goalPerDay: 8000 });
    expect(w.days.map((d: any) => d.steps)).toEqual([9120, 6480, 10340, 8210, 7650, 4120, null]);
    expect(w.days[1]).toMatchObject({ workouts: 1, workoutCalories: 300, isToday: false });
    expect(w.days[5]).toMatchObject({ workouts: 2, workoutCalories: 90, isToday: true });
    expect(w.summary).toEqual({ avgSteps: 8360, daysHit: 3, fullDays: 5, workouts: 3, workoutCalories: 390 });
  });

  it("turns a weekly total into a per-day goal, and has no goal without one", async () => {
    await logSteps();
    expect((await goal({ measure: "total", target: 70000 })).status).toBe(200);
    expect((await get("steps-week")).goalPerDay).toBe(10000);
    await fresh();
    await logSteps();
    const w = await get("steps-week");
    expect(w.goalPerDay).toBeNull();
    expect(w.summary.daysHit).toBe(0);
    expect(w.days.every((d: any) => d.hit === false)).toBe(true);
    expect(w.summary.fullDays).toBe(5);
  });

  it("takes the active average goal over a newer weekly total, as Activity does; a stretch total gives none", async () => {
    await logSteps();
    // The goals call keeps one steps goal at a time, so older rows are put in directly
    const row = (over: Partial<typeof goals.$inferInsert>) =>
      t.db.insert(goals).values({ userId, type: "steps", name: "Steps", target: 8000, period: "week", measure: "average", startDay: "2026-12-01", createdAt: new Date("2026-12-01T00:00:00Z"), ...over });
    await row({});
    await row({ measure: "total", target: 35000, createdAt: new Date("2026-12-10T00:00:00Z") });
    expect((await get("steps-week")).goalPerDay).toBe(8000);
    expect((await t.api("GET", "/api/activity/2026-12-19")).body.stepGoal).toBe(8000);
    await fresh();
    await row({ measure: "total", target: 350000, period: "stretch", endDay: "2027-01-31" });
    expect((await get("steps-week")).goalPerDay).toBeNull();
  });

  it("counts a day as hit against the exact per-day goal, not the rounded one", async () => {
    await t.api("PUT", "/api/steps/2026-12-14", { steps: 8000 });
    await t.api("PUT", "/api/steps/2026-12-15", { steps: 8001 });
    expect((await goal({ measure: "total", target: 248012, period: "month", start: "2026-12-01", end: "2026-12-31" })).status).toBe(200);
    const w = await get("steps-week"); // 248012 / 31 = 8000.39
    expect(w.goalPerDay).toBe(8000);
    expect(w.summary.daysHit).toBe(1);
    expect(w.days.slice(0, 2).map((d: any) => d.hit)).toEqual([false, true]);
  });

  it("marks each day hit or not, a fractional goal judged exactly (44281 over 31 days = 1428.4)", async () => {
    await t.api("PUT", "/api/steps/2026-12-14", { steps: 1428 });
    await t.api("PUT", "/api/steps/2026-12-15", { steps: 1429 });
    expect((await goal({ measure: "total", target: 44281, period: "month", start: "2026-12-01", end: "2026-12-31" })).status).toBe(200);
    const w = await get("steps-week");
    expect(w.goalPerDay).toBe(1428);
    expect(w.days.map((d: any) => d.hit)).toEqual([false, true, false, false, false, false, false]);
    expect(w.summary.daysHit).toBe(1);
  });

  it("an empty week has no average and no NaN; Sunday weeks start on the 13th", async () => {
    await setWeekStart(0);
    const w = await get("steps-week");
    expect(w.weekStart).toBe("2026-12-13");
    expect(w.summary).toEqual({ avgSteps: null, daysHit: 0, fullDays: 6, workouts: 0, workoutCalories: 0 });
    expect(w.days.every((d: any) => d.steps === null)).toBe(true);
    expect(JSON.stringify(w)).not.toContain("NaN");
    const past = await get("steps-week", "?day=2026-12-09");
    expect(past).toMatchObject({ weekStart: "2026-12-06", weekEnd: "2026-12-12" });
    expect(past.summary.fullDays).toBe(7);
  });

  it("needs sign-in and a real day, and never counts another person's steps", async () => {
    await logSteps();
    expect((await t.api("GET", "/api/stats/steps-week?day=2026-02-30")).status).toBe(400);
    const blair = await t.createUser("blair");
    t.setToken(blair.token);
    expect((await get("steps-week")).days.every((d: any) => d.steps === null)).toBe(true);
    t.setToken("");
    expect((await t.api("GET", "/api/stats/steps-week")).status).toBe(401);
  });
});

describe("GET /api/stats/today", () => {
  it("gives what's eaten against the plan, and what's to go", async () => {
    await plan();
    await eat("2026-12-19", { calories: 1240, protein_g: 95.46, fiber_g: 18 });
    expect((await t.api("POST", "/api/log", { day: "2026-12-19", water_ml: 750 })).status).toBe(200);
    expect((await t.api("PATCH", "/api/profile", { units: "metric" })).status).toBe(200);
    const r = await get("today");
    expect(r).toEqual({
      day: "2026-12-19",
      asOf: "2026-12-19T19:00:00.000Z",
      units: "metric",
      calories: { eaten: 1240, min: 1500, max: 2000, status: "below", toGo: 260, over: 0 },
      protein_g: { value: 95.5, min: 110, max: 130 },
      fiber_g: { value: 18, min: 25, max: 35 },
      water_ml: { value: 750, min: 2000, max: 3000 },
      nextShot: null,
    });
  });

  it("over the range, and with no plan or food", async () => {
    await plan();
    await eat("2026-12-19", { calories: 2150 });
    expect((await get("today")).calories).toEqual({ eaten: 2150, min: 1500, max: 2000, status: "above", toGo: 0, over: 150 });
    await fresh();
    const r = await get("today");
    expect(r.units).toBe("imperial");
    expect(r.calories).toEqual({ eaten: 0, min: null, max: null, status: null, toGo: 0, over: 0 });
    expect(r.protein_g).toEqual({ value: 0, min: null, max: null });
    expect(r.water_ml).toEqual({ value: 0, min: null, max: null });
  });

  it("judges calories against the day's range grown by workouts, as the Dashboard does", async () => {
    await plan();
    expect((await t.api("PUT", "/api/workout-calories", { mode: "add", countPct: 100, weeklyCap: 1000 })).status).toBe(200);
    expect((await t.api("POST", "/api/workouts", { day: "2026-12-19", type: "run", minutes: 30, calories: 500 })).status).toBe(200);
    await eat("2026-12-19", { calories: 2300 });
    expect((await get("today")).calories).toEqual({ eaten: 2300, min: 2000, max: 2500, status: "in", toGo: 0, over: 0 });
    expect((await t.api("GET", "/api/day/2026-12-19")).body.workoutCalories.status).toBe("in");
  });

  it("in bank mode, an overage the bank covers is in range and not over", async () => {
    await plan();
    expect((await t.api("PUT", "/api/workout-calories", { mode: "bank", countPct: 100, weeklyCap: 1000 })).status).toBe(200);
    expect((await t.api("POST", "/api/workouts", { day: "2026-12-19", type: "run", minutes: 30, calories: 500 })).status).toBe(200);
    await eat("2026-12-19", { calories: 2300 });
    expect((await get("today")).calories).toMatchObject({ eaten: 2300, status: "in", over: 0 });
    await eat("2026-12-19", { calories: 400 }); // 700 over, 500 in the bank: 200 over
    expect((await get("today")).calories).toMatchObject({ eaten: 2700, status: "above", over: 200 });
  });

  it("names the next shot when GLP-1 is on, and nothing when it's off", async () => {
    await t.db.insert(userBody).values({ userId, sex: "male", birthDate: "1986-01-01", heightCm: 178, weightKg: 100, goalWeightKg: 80, activity: "some", glp1: true });
    expect((await t.api("PUT", "/api/glp1/settings", { medication: "Mounjaro", doseMg: 2.5, injectionWeekday: 1 })).status).toBe(200);
    expect((await get("today")).nextShot).toEqual({ day: "2026-12-21", inDays: 2 });
    // Counted from the person's today, whichever day is asked for
    expect((await get("today", "?day=2026-12-15")).nextShot).toEqual({ day: "2026-12-21", inDays: 2 });
    await t.db.update(userBody).set({ glp1: false });
    expect((await get("today")).nextShot).toBeNull();
  });

  it("takes another day, needs sign-in and a real day, and never counts another person's entries", async () => {
    await eat("2026-12-17", { calories: 700 });
    expect((await get("today", "?day=2026-12-17")).calories.eaten).toBe(700);
    expect((await t.api("GET", "/api/stats/today?day=17")).status).toBe(400);
    const blair = await t.createUser("blair");
    t.setToken(blair.token);
    expect((await get("today", "?day=2026-12-17")).calories.eaten).toBe(0);
    t.setToken("");
    expect((await t.api("GET", "/api/stats/today")).status).toBe(401);
  });
});
