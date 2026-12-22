import type { FastifyInstance } from "fastify";
import { z } from "zod";
import { and, desc, eq, gte, lte, ne } from "drizzle-orm";
import type { Db } from "../db/index.js";
import { activitySteps, glp1Settings, glp1Shots, logEntries, userBody, users, workouts } from "../db/schema.js";
import { requireUser } from "../lib/guards.js";
import { addDays, DAY, daysBetween, todayFor } from "../lib/days.js";
import { weekStartOf } from "../lib/trends.js";
import { calorieDays, calorieWeeks, weekStartFor } from "../lib/calorieDays.js";
import { daySteps, earnedOf } from "../lib/activity.js";
import { isLimit, LIMIT_KEYS, missingCount, sumNutrients, type LimitKey, type Nutrients } from "../lib/nutrients.js";
import { macroShares, MORE_IS_FINE, meanOf, monthDays, roundStat, STAT_NUTRIENTS, statusOf, stepsGoalPerDay } from "../lib/stats.js";
import { activeStepsGoalOn } from "../lib/goalsData.js";
import { targetsOn } from "./body-plans.js";
import { nextShotDay } from "./glp1.js";

// The chart widgets' numbers (0.28.0 design) and the Home Screen widgets' "today" call: worked out here so the web and
// the iPhone only draw them. Who is asking comes only from the login; "logged" means food (water alone doesn't count).

const dayQuery = z.object({ day: DAY.optional() });
const nutrientQuery = z.object({ day: DAY.optional(), nutrient: z.enum(STAT_NUTRIENTS).default("calories") });
const monthQuery = z.object({ month: z.string().regex(/^\d{4}-(0[1-9]|1[0-2])$/, "Use a month like 2026-12").optional() });

type DayTotals = ReturnType<typeof sumNutrients> & { missing: Record<LimitKey, number> };

/** The person's food by day (water left out) from `from` to `to`: each day's totals (and how many foods left out each limit), only days with an entry. */
async function foodDays(db: Db, userId: number, from: string, to: string): Promise<Map<string, DayTotals>> {
  const byDay = new Map<string, Nutrients[]>();
  if (from > to) return new Map();
  const rows = await db
    .select({ day: logEntries.day, nutrients: logEntries.nutrients })
    .from(logEntries)
    .where(and(eq(logEntries.userId, userId), ne(logEntries.source, "water"), gte(logEntries.day, from), lte(logEntries.day, to)));
  for (const r of rows) byDay.set(r.day, [...(byDay.get(r.day) ?? []), r.nutrients as Nutrients]);
  return new Map([...byDay].map(([d, list]) => [d, { ...sumNutrients(list), missing: Object.fromEntries(LIMIT_KEYS.map((k) => [k, missingCount(list, k)])) as Record<LimitKey, number> }]));
}

/** The week holding `day` from the person's week start. */
async function weekOf(db: Db, userId: number, day: string) {
  const ws = await weekStartFor(db, userId);
  const weekStart = weekStartOf(day, ws);
  return { ws, weekStart, weekEnd: addDays(weekStart, 6) };
}

const rangeOf = (r: { min: number; max: number } | null | undefined) => (r ? { min: r.min, max: r.max } : null);

async function nutrientWeek(app: FastifyInstance, userId: number, query: z.infer<typeof nutrientQuery>) {
  const { db } = app;
  const today = await todayFor(app, userId);
  const { day = today, nutrient } = query;
  const { ws, weekStart, weekEnd } = await weekOf(db, userId, day);
  const through = weekEnd < today ? weekEnd : today;
  const dates = Array.from({ length: 7 }, (_, i) => addDays(weekStart, i));

  const [food, plans, judged, plan] = await Promise.all([
    foodDays(db, userId, weekStart, through),
    Promise.all(dates.map((d) => targetsOn(db, userId, d))),
    // Calories are judged as streaks and Weekly trends do (workout calories counted in)
    nutrient === "calories" && weekStart <= today ? calorieDays(db, userId, weekStart, through, ws) : Promise.resolve([]),
    targetsOn(db, userId, day),
  ]);
  const judgedOn = new Map(judged.map((j) => [j.day, j]));

  // A blank counts as 0; for the limits, say how many foods were blank, so a low day isn't taken for a good one
  const missingOn = (d: string, n: string) => (d <= today && isLimit(n) ? (food.get(d)?.missing[n] ?? 0) : 0);
  const days = dates.map((d, i) => {
    const totals = d <= today ? food.get(d) : undefined;
    const j = judgedOn.get(d);
    const range = nutrient === "calories" ? rangeOf(j?.range ?? plans[i]?.calories) : rangeOf(plans[i]?.[nutrient]);
    const total = totals ? roundStat(nutrient, totals[nutrient] ?? 0) : 0;
    const status = !totals ? null : nutrient === "calories" ? (j?.status ?? null) : statusOf(total, range);
    return { day: d, logged: !!totals, total, rangeMin: range?.min ?? null, rangeMax: range?.max ?? null, status, isToday: d === today, missing: missingOn(d, nutrient) };
  });

  // Today is "so far": the counts hold finished days only; the average takes every logged day
  const finished = days.filter((d) => d.logged && d.day < today);
  const count = (s: string) => finished.filter((d) => d.status === s).length;
  const average = (n: string, pick: (d: DayTotals) => number | undefined) => {
    const m = meanOf(dates.filter((d) => d <= today && food.has(d)).map((d) => pick(food.get(d)!) ?? 0));
    return m === null ? null : roundStat(n, m);
  };

  return {
    weekStart,
    weekEnd,
    today,
    nutrient,
    moreIsFine: MORE_IS_FINE[nutrient],
    range: rangeOf(plan?.[nutrient]),
    days,
    summary: {
      avgPerLoggedDay: average(nutrient, (t) => t[nutrient]),
      loggedDays: finished.length,
      daysBelow: count("below"),
      daysIn: count("in"),
      daysAbove: count("above"),
    },
    available: plan
      ? STAT_NUTRIENTS.filter((n) => plan[n]).map((n) => {
          const avg = average(n, (t) => t[n]);
          return { nutrient: n, avgPerLoggedDay: avg, status: avg === null ? null : statusOf(avg, plan[n]), missing: dates.reduce((sum, d) => sum + missingOn(d, n), 0) };
        })
      : [],
  };
}

async function caloriesMonth(app: FastifyInstance, userId: number, query: z.infer<typeof monthQuery>) {
  const { db } = app;
  const today = await todayFor(app, userId);
  const month = query.month ?? today.slice(0, 7);
  const dates = monthDays(month);
  const through = dates[dates.length - 1] < today ? dates[dates.length - 1] : today;
  const started = dates[0] <= today;
  const [food, judged] = await Promise.all([
    foodDays(db, userId, dates[0], through),
    started ? calorieDays(db, userId, dates[0], through) : Promise.resolve([]),
  ]);
  const judgedOn = new Map(judged.map((j) => [j.day, j]));
  const days = dates.map((d) => {
    const totals = d <= today ? food.get(d) : undefined;
    return { day: d, logged: !!totals, total: totals?.calories ?? 0, status: totals ? (judgedOn.get(d)?.status ?? null) : null, future: d > today };
  });
  const sofar = days.filter((d) => !d.future);
  const count = (s: string) => sofar.filter((d) => d.status === s).length;
  return {
    month,
    today,
    days,
    summary: { inRange: count("in"), under: count("below"), over: count("above"), notLogged: sofar.filter((d) => !d.logged).length, daysSoFar: sofar.length },
  };
}

/** Grams and calories of food days: the average per logged day (one day gives itself); shares from the unrounded grams. */
function macroOf(days: DayTotals[]) {
  const mean = (pick: (t: DayTotals) => number | undefined) => meanOf(days.map((t) => pick(t) ?? 0)) ?? 0;
  const [protein, carbs, fat, calories] = [mean((t) => t.protein_g), mean((t) => t.carbs_g), mean((t) => t.fat_g), mean((t) => t.calories)];
  return {
    calories: Math.round(calories),
    protein_g: Math.round(protein * 10) / 10,
    carbs_g: Math.round(carbs * 10) / 10,
    fat_g: Math.round(fat * 10) / 10,
    shares: macroShares({ protein, carbs, fat }),
    loggedDays: days.length,
  };
}

async function macros(app: FastifyInstance, userId: number, day: string | undefined) {
  const today = await todayFor(app, userId);
  const picked = day ?? today;
  const { weekStart, weekEnd } = await weekOf(app.db, userId, picked);
  const lastStart = addDays(weekStart, -7);
  const food = await foodDays(app.db, userId, lastStart, weekEnd < today ? weekEnd : today);
  const logged = (from: string, to: string) => [...food].filter(([d]) => d >= from && d <= to).map(([, t]) => t);
  return {
    day: macroOf(picked <= today ? logged(picked, picked) : []),
    thisWeek: macroOf(logged(weekStart, weekEnd)),
    lastWeek: macroOf(logged(lastStart, addDays(lastStart, 6))),
  };
}

async function stepsWeek(app: FastifyInstance, userId: number, day: string | undefined) {
  const { db } = app;
  const today = await todayFor(app, userId);
  const picked = day ?? today;
  const { weekStart, weekEnd } = await weekOf(db, userId, picked);
  const through = weekEnd < today ? weekEnd : today;
  const [stepRows, workoutRows, goal] = await Promise.all([
    db.select({ day: activitySteps.day, source: activitySteps.source, steps: activitySteps.steps }).from(activitySteps).where(and(eq(activitySteps.userId, userId), gte(activitySteps.day, weekStart), lte(activitySteps.day, through))),
    db.select({ day: workouts.day, calories: workouts.calories }).from(workouts).where(and(eq(workouts.userId, userId), gte(workouts.day, weekStart), lte(workouts.day, through))),
    activeStepsGoalOn(db, userId, picked),
  ]);
  const perDay = stepsGoalPerDay(goal && { target: goal.target, period: goal.period, measure: goal.measure === "average" ? "avg" : "total" }, picked);
  const goalPerDay = perDay === null ? null : Math.round(perDay);
  const days = Array.from({ length: 7 }, (_, i) => {
    const d = addDays(weekStart, i);
    const done = workoutRows.filter((w) => w.day === d);
    const steps = daySteps(stepRows.filter((r) => r.day === d)).steps;
    // Against the exact goal per day (goalPerDay is rounded for show), so the bars agree with daysHit
    const hit = perDay !== null && steps !== null && steps >= perDay;
    return { day: d, steps, hit, workoutCalories: earnedOf(done), workouts: done.length, isToday: d === today };
  });
  // Full days are finished ones: today is still being walked
  const full = days.filter((d) => d.day < today);
  const counted = full.flatMap((d) => (d.steps === null ? [] : [d.steps]));
  const avg = meanOf(counted);
  return {
    weekStart,
    weekEnd,
    today,
    goalPerDay,
    days,
    summary: {
      avgSteps: avg === null ? null : Math.round(avg),
      daysHit: full.filter((d) => d.hit).length,
      fullDays: full.length,
      workouts: days.reduce((a, d) => a + d.workouts, 0),
      workoutCalories: days.reduce((a, d) => a + d.workoutCalories, 0),
    },
  };
}

/** The next shot when the person is on a GLP-1 and has its settings, days away from the person's today; null otherwise. */
async function nextShot(db: Db, userId: number, today: string) {
  const next = await nextShotDay(db, userId, today);
  return next ? { day: next, inDays: daysBetween(today, next) } : null;
}

async function todayCard(app: FastifyInstance, userId: number, day: string | undefined) {
  const { db } = app;
  const today = await todayFor(app, userId);
  const picked = day ?? today;
  const [rows, plan, [me], shot, weeks] = await Promise.all([
    db.select({ source: logEntries.source, nutrients: logEntries.nutrients }).from(logEntries).where(and(eq(logEntries.userId, userId), eq(logEntries.day, picked))),
    targetsOn(db, userId, picked),
    db.select({ units: users.units }).from(users).where(eq(users.id, userId)),
    nextShot(db, userId, today),
    // The day as the Dashboard judges it: the range grown by workouts ("add"), a bank-covered overage in range
    calorieWeeks(db, userId, picked, picked),
  ]);
  const week = weeks[weeks.length - 1];
  const judged = week?.days[week.days.length - 1];
  const food = sumNutrients(rows.filter((r) => r.source !== "water").map((r) => r.nutrients as Nutrients));
  const water = sumNutrients(rows.filter((r) => r.source === "water").map((r) => r.nutrients as Nutrients)).water_ml ?? 0;
  const eaten = Math.round(food.calories ?? 0);
  const cal = plan ? (judged?.range ?? plan.calories) : null;
  const logged = rows.some((r) => r.source !== "water");
  // A logged day takes the Dashboard's status (bank-covered = in); a day with no food yet is judged on its 0
  const status = logged && judged ? judged.status : statusOf(eaten, cal);
  const over = !cal ? 0 : logged && judged ? (status === "above" ? Math.max(0, Math.round(judged.overBy - judged.covered)) : 0) : Math.max(0, eaten - cal.max);
  const gauge = (value: number, r: { min: number; max: number } | undefined) => ({ value, min: r?.min ?? null, max: r?.max ?? null });
  return {
    day: picked,
    asOf: app.now().toISOString(),
    units: me?.units ?? "imperial",
    calories: { eaten, min: cal?.min ?? null, max: cal?.max ?? null, status, toGo: cal ? Math.max(0, cal.min - eaten) : 0, over },
    protein_g: gauge(roundStat("protein_g", food.protein_g ?? 0), plan?.protein_g),
    fiber_g: gauge(roundStat("fiber_g", food.fiber_g ?? 0), plan?.fiber_g),
    water_ml: gauge(Math.round(water), plan?.water_ml),
    nextShot: shot,
  };
}

export default async function statsRoutes(app: FastifyInstance) {
  app.get("/api/stats/nutrient-week", async (req) => nutrientWeek(app, requireUser(req), nutrientQuery.parse(req.query ?? {})));
  app.get("/api/stats/calories-month", async (req) => caloriesMonth(app, requireUser(req), monthQuery.parse(req.query ?? {})));
  app.get("/api/stats/macros", async (req) => macros(app, requireUser(req), dayQuery.parse(req.query ?? {}).day));
  app.get("/api/stats/steps-week", async (req) => stepsWeek(app, requireUser(req), dayQuery.parse(req.query ?? {}).day));
  app.get("/api/stats/today", async (req) => todayCard(app, requireUser(req), dayQuery.parse(req.query ?? {}).day));
}
