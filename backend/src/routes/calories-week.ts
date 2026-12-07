import type { FastifyInstance } from "fastify";
import { z } from "zod";
import { and, eq, gte, lte, ne } from "drizzle-orm";
import { logEntries } from "../db/schema.js";
import { requireUser } from "../lib/guards.js";
import { addDays, DAY, todayFor } from "../lib/days.js";
import { weekStartOf } from "../lib/trends.js";
import { calorieDays, weekStartFor } from "../lib/calorieDays.js";
import type { Nutrients } from "../lib/nutrients.js";
import { avgPerLogged, compare, daysToAverage, shares, WEEK_MEALS, weekMealOf, type DayIn, type WeekMeal } from "../lib/caloriesWeek.js";
import { targetsOn } from "./body-plans.js";

// The weekly calorie widgets ("Calories vs last week", "Calories by meal"; 2026-12-04 design): the week holding the
// selected day and the week before, worked out here so the web and the iPhone show the same figures.
// Who is asking comes only from the login.

const query = z.object({ day: DAY.optional() });
const zeroMeals = (): Record<WeekMeal, number> => ({ breakfast: 0, lunch: 0, dinner: 0, snacks: 0 });

export default async function caloriesWeekRoutes(app: FastifyInstance) {
  const { db } = app;

  app.get("/api/stats/calories-week", async (req) => {
    const userId = requireUser(req);
    const today = await todayFor(app, userId);
    const { day = today } = query.parse(req.query ?? {});
    const ws = await weekStartFor(db, userId);
    const weekStart = weekStartOf(day, ws);
    const weekEnd = addDays(weekStart, 6);
    const lastStart = addDays(weekStart, -7);
    const loadThrough = weekEnd < today ? weekEnd : today;
    // Compared over finished days only: today is still being logged
    const yesterday = addDays(today, -1);
    const compareThrough = weekEnd < today ? weekEnd : yesterday;
    const through = Math.max(-1, Math.round((Date.parse(compareThrough) - Date.parse(weekStart)) / 86400000));

    // Food only (water entries aren't food); unknown calories count as 0
    // (a week ahead of today still has last week to show: lastStart is never after today here)
    const rows = await db
      .select({ day: logEntries.day, meal: logEntries.meal, nutrients: logEntries.nutrients })
      .from(logEntries)
      .where(and(eq(logEntries.userId, userId), ne(logEntries.source, "water"), gte(logEntries.day, lastStart), lte(logEntries.day, loadThrough)));
    const byDay = new Map<string, Record<WeekMeal, number>>();
    for (const r of rows) {
      const m = byDay.get(r.day) ?? zeroMeals();
      m[weekMealOf(r.meal)] += (r.nutrients as Nutrients).calories ?? 0;
      byDay.set(r.day, m);
    }
    // Under / in / over as streaks and Weekly trends judge it (workout calories counted in)
    const judged = await calorieDays(db, userId, lastStart, loadThrough, ws);
    const judgedOn = new Map(judged.map((d) => [d.day, d]));

    const dayOf = (d: string) => {
      const meals = byDay.get(d);
      const logged = !!meals && d <= today;
      const byMeal = zeroMeals();
      if (meals) for (const m of WEEK_MEALS) byMeal[m] = Math.round(meals[m]);
      const total = WEEK_MEALS.reduce((a, m) => a + byMeal[m], 0);
      const j = judgedOn.get(d);
      return { day: d, logged, total: logged ? total : 0, byMeal, status: logged ? (j?.status ?? null) : null, range: logged && j?.range ? j.range : null };
    };
    const thisWeek = Array.from({ length: 7 }, (_, i) => dayOf(addDays(weekStart, i)));
    const lastWeek = Array.from({ length: 7 }, (_, i) => dayOf(addDays(lastStart, i)));

    const loggedDays = thisWeek.filter((d) => d.logged).length;
    const mealTotals = zeroMeals();
    for (const d of thisWeek) for (const m of WEEK_MEALS) mealTotals[m] += d.byMeal[m];
    // Averages and shares leave today out until it's finished (the totals don't)
    const averaged = daysToAverage(thisWeek, today);
    const averagedMeals = zeroMeals();
    for (const d of averaged) for (const m of WEEK_MEALS) averagedMeals[m] += d.byMeal[m];
    const pct = shares(averagedMeals);
    const cmp = compare(thisWeek as DayIn[], lastWeek as DayIn[], through);
    const targets = await targetsOn(db, userId, day);

    return {
      weekStart,
      weekEnd,
      today,
      compareThrough,
      range: targets ? { min: targets.calories.min, max: targets.calories.max } : null,
      thisWeek: thisWeek.map(({ day: d, logged, total, status, byMeal, range }) => ({ day: d, logged, total, status, byMeal, rangeMin: range?.min ?? null, rangeMax: range?.max ?? null })),
      lastWeek: lastWeek.map(({ day: d, logged, total }) => ({ day: d, logged, total })),
      summary: {
        total: thisWeek.reduce((a, d) => a + d.total, 0),
        // Null until a day is finished: today alone would only repeat the total
        avgPerLoggedDay: avgPerLogged((thisWeek as DayIn[]).filter((d) => d.day < today)),
        loggedDays,
        ...cmp,
        // Today can still change from under or in range, but not from over
        daysUnder: thisWeek.filter((d) => d.status === "below" && d.day < today).length,
        daysInRange: thisWeek.filter((d) => d.status === "in" && d.day < today).length,
        daysOver: thisWeek.filter((d) => d.status === "above").length,
        lastWeekAvg: avgPerLogged(daysToAverage(lastWeek as DayIn[], today)),
        meals: WEEK_MEALS.map((meal) => ({ meal, total: mealTotals[meal], avgPerLoggedDay: averaged.length ? Math.round(averagedMeals[meal] / averaged.length) : null, share: pct ? pct[meal] : null })),
      },
    };
  });
}
