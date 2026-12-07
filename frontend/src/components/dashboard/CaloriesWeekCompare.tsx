import { ArrowDown, ArrowUp } from "lucide-react";
import { compareText, hasCompareLine, useCaloriesWeek } from "../../caloriesWeek";
import { formatDayRange } from "../../dateFormat";
import { useSettingsMe } from "../../day";
import { fmt } from "../../units";
import { Notice } from "../ui/Notice";
import WeekBars from "./WeekBars";
import type { WidgetProps } from "./widgets";

// "Calories vs last week" (2026-12-04 design): how this week is going against last week, the same finished days.
// Library only (Dashboard › Edit › Add widget › Calories).
export default function CaloriesWeekCompare({ day }: WidgetProps) {
  const { data: w, error } = useCaloriesWeek(day);
  const { dateFormat } = useSettingsMe();
  const s = w?.summary;
  const diff = s?.diff ?? null;
  return (
    <section aria-label="Calories vs last week" className="flex flex-col gap-3 rounded-2xl bg-container p-5">
      <div className="flex items-center justify-between gap-2">
        <h2 className="text-lg font-bold">Calories vs last week</h2>
        {w && <span className="text-sm text-subtle">{formatDayRange(w.weekStart, w.weekEnd, dateFormat, w.today)}</span>}
      </div>
      {error && <Notice msg={{ ok: false, text: error }} />}
      {w && s && (
        <>
          {s.loggedDays ? (
            <div className="flex flex-wrap items-baseline gap-x-2">
              <span className="text-3xl font-bold tabular">{fmt(s.total)}</span>
              <span className="text-sm text-subtle">this week</span>
              <span className="ml-auto font-semibold text-success">{fmt(s.avgPerLoggedDay ?? 0)} avg/day</span>
            </div>
          ) : (
            <p className="text-subtle">Nothing logged this week yet</p>
          )}
          {hasCompareLine(w) && (
            <p className="flex items-center gap-1.5 text-sm">
              {diff !== null && diff < 0 && <ArrowDown aria-hidden="true" className="size-4 text-success" />}
              {diff !== null && diff > 0 && <ArrowUp aria-hidden="true" className="size-4 text-error" />}
              <span className={diff === null || diff === 0 ? "text-subtle" : diff < 0 ? "font-semibold text-success" : "font-semibold text-error"}>{compareText(w)}</span>
            </p>
          )}
          <WeekBars days={w.thisWeek} range={w.range} today={w.today} mode="compare" ghost={w.lastWeek} label="This week against last week" />
          <div className="flex flex-wrap items-center gap-x-4 gap-y-1 border-t border-line pt-3 text-sm text-subtle">
            {w.range && (
              <span data-testid="day-counts">
                {s.daysInRange} in range · {s.daysUnder} under · {s.daysOver} over
              </span>
            )}
            <span className="flex items-center gap-1.5">
              <span aria-hidden="true" className="inline-block size-2.5 rounded-sm border border-dashed border-muted" />
              Last week
            </span>
            {s.lastWeekAvg !== null && <span className="ml-auto">Last week avg {fmt(s.lastWeekAvg)}</span>}
          </div>
        </>
      )}
    </section>
  );
}
