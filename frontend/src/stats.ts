import { useEffect, useRef, useState } from "react";
import { api } from "./api";
import { onDayChanged } from "./day";

// Shared by the chart widgets (0.28.0): fetching a /api/stats/* route, and wording the day counts.

/**
 * GET `path`, again whenever `key` changes (the picked week, month or nutrient) or the log changes anywhere. What's
 * shown stays while the next one loads, as useCaloriesWeek does (`loadedKey` says which key it is for). A failure keeps
 * the old figures and sets `error`.
 */
export function useStats<T>(path: string, key: string): { data: T | null; error: string | null; loadedKey: string | null } {
  const [data, setData] = useState<T | null>(null);
  // The key `data` was fetched for: a widget whose figures don't name their day compares it to show only matching ones
  const [loadedKey, setLoadedKey] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [reloads, setReloads] = useState(0);
  useEffect(() => onDayChanged(() => setReloads((n) => n + 1)), []);
  const latest = useRef(path);
  latest.current = path;
  useEffect(() => {
    let live = true;
    const asked = key;
    api<T>("GET", latest.current)
      .then((d) => {
        if (!live) return;
        setData(d);
        setLoadedKey(asked);
        setError(null);
      })
      .catch((e) => live && setError((e as Error).message));
    return () => void (live = false);
  }, [key, reloads]);
  return { data, error, loadedKey };
}

/** "2 in range · 2 under · 1 above" (zero parts left out; nothing counted gives ""). `overWord` is "over" for calories. */
export function countsText(s: { daysIn: number; daysBelow: number; daysAbove: number }, overWord: "above" | "over" = "above"): string {
  return [
    [s.daysIn, "in range"],
    [s.daysBelow, "under"],
    [s.daysAbove, overWord],
  ]
    .filter(([n]) => (n as number) > 0)
    .map(([n, word]) => `${n} ${word}`)
    .join(" · ");
}
