// The weekly calorie widgets' sums (pure): "Calories vs last week" and "Calories by meal" (2026-12-04 design).

export const WEEK_MEALS = ["breakfast", "lunch", "dinner", "snacks"] as const;
export type WeekMeal = (typeof WEEK_MEALS)[number];

/** Supplements (and any other meal) count as snacks ("Snacks/Other"). */
export const weekMealOf = (meal: string): WeekMeal => ((WEEK_MEALS as readonly string[]).includes(meal) ? (meal as WeekMeal) : "snacks");

/** Whole percents of the values that add to exactly 100 (largest remainder; ties in order); null when the sum is not above 0. */
export function largestRemainderPercents(values: readonly number[]): number[] | null {
  const sum = values.reduce((a, v) => a + v, 0);
  if (sum <= 0) return null;
  const exact = values.map((v) => (v / sum) * 100);
  const out = exact.map(Math.floor);
  const order = values.map((_, i) => i).sort((a, b) => exact[b] - out[b] - (exact[a] - out[a]) || a - b);
  for (let k = 0, left = 100 - out.reduce((a, b) => a + b, 0); k < left; k++) out[order[k]]++;
  return out;
}

/** Whole percents of the week per meal that add to exactly 100 (largest remainder; ties in meal order); null when nothing was eaten. */
export function shares(totals: Record<WeekMeal, number>): Record<WeekMeal, number> | null {
  const out = largestRemainderPercents(WEEK_MEALS.map((m) => totals[m]));
  return out && (Object.fromEntries(WEEK_MEALS.map((m, i) => [m, out[i]])) as Record<WeekMeal, number>);
}

export type DayIn = { day: string; logged: boolean; total: number; status: "below" | "in" | "above" | null };

/**
 * The logged days an average is taken over: finished ones, as a half-logged today would pull it down. With no finished
 * day yet (the first day of the week), today so far.
 */
export function daysToAverage<T extends { day: string; logged: boolean }>(days: readonly T[], today: string): T[] {
  const logged = days.filter((d) => d.logged);
  const finished = logged.filter((d) => d.day < today);
  return finished.length ? finished : logged;
}

/** Average over logged days only (rounded); null with none. */
export function avgPerLogged(days: readonly DayIn[]): number | null {
  const logged = days.filter((d) => d.logged);
  return logged.length ? Math.round(logged.reduce((a, d) => a + d.total, 0) / logged.length) : null;
}

/** This week against last week over the same days (index 0..throughIndex), counting only days logged in both; no difference when there are none. */
export function compare(thisWeek: readonly DayIn[], lastWeek: readonly DayIn[], throughIndex: number) {
  const both = thisWeek.map((_, i) => i).filter((i) => i <= throughIndex && thisWeek[i].logged && lastWeek[i].logged);
  const sum = (w: readonly DayIn[]) => both.reduce((a, i) => a + w[i].total, 0);
  const thisWeekToDate = sum(thisWeek);
  const lastWeekToDate = sum(lastWeek);
  return { thisWeekToDate, lastWeekToDate, diff: both.length ? thisWeekToDate - lastWeekToDate : null };
}
