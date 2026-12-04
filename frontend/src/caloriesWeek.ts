import { useEffect, useRef, useState } from "react";
import { api } from "./api";
import { onDayChanged } from "./day";
import type { CaloriesWeek } from "./types";
import { fmt } from "./units";

// The weekly calorie widgets (2026-12-04): the week holding the selected day, from GET /api/stats/calories-week.
// The server works out every figure; this only fetches and words them.

const WEEKDAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
const MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
const parts = (day: string) => day.split("-").map(Number) as [number, number, number];
export const weekdayOf = (day: string) => {
  const [y, m, d] = parts(day);
  return WEEKDAYS[new Date(Date.UTC(y, m - 1, d)).getUTCDay()];
};

/** "1,110 less than last week by Friday" (the same days so far); "Nothing logged last week to compare". */
export function compareText(w: CaloriesWeek): string {
  const { diff } = w.summary;
  const by = `by ${weekdayOf(w.compareThrough)}`;
  if (diff === null) return "Nothing logged last week to compare";
  if (diff === 0) return `Same as last week ${by}`;
  return `${fmt(Math.abs(diff))} ${diff < 0 ? "less" : "more"} than last week ${by}`;
}

/** "Nov 30 – Dec 6", "Dec 7 – 13" */
export function weekRangeText(w: Pick<CaloriesWeek, "weekStart" | "weekEnd">): string {
  const [, m1, d1] = parts(w.weekStart);
  const [, m2, d2] = parts(w.weekEnd);
  return m1 === m2 ? `${MONTHS[m1 - 1]} ${d1} – ${d2}` : `${MONTHS[m1 - 1]} ${d1} – ${MONTHS[m2 - 1]} ${d2}`;
}

/**
 * The week holding `day`. Moving to another day of the same week keeps what's shown (no reload); another week, or a
 * change to the log anywhere, loads it again. Both widgets on a page share nothing: each asks once.
 */
export function useCaloriesWeek(day: string): { data: CaloriesWeek | null; error: string | null } {
  const [data, setData] = useState<CaloriesWeek | null>(null);
  const [error, setError] = useState<string | null>(null);
  const shown = useRef<CaloriesWeek | null>(null);
  const [reloads, setReloads] = useState(0);
  useEffect(() => onDayChanged(() => setReloads((n) => n + 1)), []);
  const lastReload = useRef(reloads);
  useEffect(() => {
    const w = shown.current;
    const forced = lastReload.current !== reloads;
    lastReload.current = reloads;
    if (!forced && w && day >= w.weekStart && day <= w.weekEnd) return;
    let live = true;
    api<CaloriesWeek>("GET", `/api/stats/calories-week?day=${day}`)
      .then((d) => {
        if (!live) return;
        shown.current = d;
        setData(d);
        setError(null);
      })
      .catch((e) => live && setError((e as Error).message));
    return () => void (live = false);
  }, [day, reloads]);
  return { data, error };
}
