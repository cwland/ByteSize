import type { CaloriesWeek } from "../types";

// GET /api/stats/calories-week as the server sends it: the sample week from the 2026-12-04 mockups
// (Mon Nov 30 – Sun Dec 6, today Friday Dec 4, range 1,500–2,000).
const meals = [
  [320, 180, 520, 140],
  [290, 210, 820, 90],
  [340, 460, 560, 380],
  [300, 520, 1060, 250],
  [310, 640, 610, 120],
];
const STATUS = ["below", "below", "in", "above", "in"] as const;
const LAST = [1620, 1880, 1950, 1540, 2240, 1720, 2310];
const day = (i: number) => (i === 0 ? "2026-11-30" : `2026-12-0${i}`);

export function caloriesWeekJson(over: Partial<CaloriesWeek> = {}): CaloriesWeek {
  return {
    weekStart: "2026-11-30",
    weekEnd: "2026-12-06",
    today: "2026-12-04",
    compareThrough: "2026-12-04",
    range: { min: 1500, max: 2000 },
    thisWeek: Array.from({ length: 7 }, (_, i) => {
      const m = meals[i];
      return m
        ? { day: day(i), logged: true, total: m.reduce((a, b) => a + b, 0), status: STATUS[i], byMeal: { breakfast: m[0], lunch: m[1], dinner: m[2], snacks: m[3] }, rangeMin: 1500, rangeMax: 2000 }
        : { day: day(i), logged: false, total: 0, status: null, byMeal: { breakfast: 0, lunch: 0, dinner: 0, snacks: 0 }, rangeMin: null, rangeMax: null };
    }),
    lastWeek: LAST.map((total, i) => ({ day: `2026-11-${23 + i}`, logged: true, total })),
    summary: {
      total: 8120,
      avgPerLoggedDay: 1624,
      loggedDays: 5,
      thisWeekToDate: 8120,
      lastWeekToDate: 9230,
      diff: -1110,
      daysUnder: 2,
      daysInRange: 2,
      daysOver: 1,
      lastWeekAvg: 1846,
      meals: [
        { meal: "breakfast", total: 1560, avgPerLoggedDay: 312, share: 19 },
        { meal: "lunch", total: 2010, avgPerLoggedDay: 402, share: 25 },
        { meal: "dinner", total: 3570, avgPerLoggedDay: 714, share: 44 },
        { meal: "snacks", total: 980, avgPerLoggedDay: 196, share: 12 },
      ],
    },
    ...over,
  };
}

/** A week with nothing logged (and nothing last week). */
export function emptyWeekJson(): CaloriesWeek {
  const w = caloriesWeekJson();
  return {
    ...w,
    thisWeek: w.thisWeek.map((d) => ({ ...d, logged: false, total: 0, status: null, byMeal: { breakfast: 0, lunch: 0, dinner: 0, snacks: 0 }, rangeMin: null, rangeMax: null })),
    lastWeek: w.lastWeek.map((d) => ({ ...d, logged: false, total: 0 })),
    summary: {
      ...w.summary,
      total: 0,
      avgPerLoggedDay: null,
      loggedDays: 0,
      thisWeekToDate: 0,
      lastWeekToDate: 0,
      diff: null,
      daysUnder: 0,
      daysInRange: 0,
      daysOver: 0,
      lastWeekAvg: null,
      meals: w.summary.meals.map((m) => ({ ...m, total: 0, avgPerLoggedDay: null, share: null })),
    },
  };
}
