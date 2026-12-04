import { useCaloriesWeek } from "../../caloriesWeek";
import { formatDayRange } from "../../dateFormat";
import { useSettingsMe } from "../../day";
import { MEAL_COLORS } from "../../themes";
import type { WeekMeal } from "../../types";
import { fmt } from "../../units";
import { Notice } from "../ui/Notice";
import WeekBars from "./WeekBars";
import type { WidgetProps } from "./widgets";

// "Calories by meal" (2026-12-04 design): where the week's calories go — each day stacked by meal, and each meal's
// average per logged day and share of the week. Library only (Dashboard › Edit › Add widget › Calories).
const NAMES: Record<WeekMeal, string> = { breakfast: "Breakfast", lunch: "Lunch", dinner: "Dinner", snacks: "Snacks/Other" };

export default function CaloriesByMeal({ day, wide }: WidgetProps) {
  const { data: w, error } = useCaloriesWeek(day);
  const { dateFormat } = useSettingsMe();
  const s = w?.summary;
  // The biggest share (ties: the first in meal order)
  const top = s?.meals.reduce<number | null>((best, m, i) => (m.share !== null && (best === null || m.share > (s.meals[best].share ?? -1)) ? i : best), null) ?? null;
  return (
    <section aria-label="Calories by meal" className="flex flex-col gap-3 rounded-2xl bg-container p-5">
      <div className="flex items-center justify-between gap-2">
        <h2 className="text-lg font-bold">Calories by meal</h2>
        {w && <span className="text-sm text-subtle">{formatDayRange(w.weekStart, w.weekEnd, dateFormat, w.today)}</span>}
      </div>
      {error && <Notice msg={{ ok: false, text: error }} />}
      {w && s && (
        <>
          {s.loggedDays ? (
            <div className="flex flex-wrap items-baseline gap-x-2">
              <span className="text-3xl font-bold tabular">{fmt(s.total)}</span>
              <span className="text-sm text-subtle">this week</span>
              {w.range && <span className="ml-auto text-sm text-subtle">{`Range ${fmt(w.range.min)}–${fmt(w.range.max)}`}</span>}
            </div>
          ) : (
            <p className="text-subtle">Nothing logged this week yet</p>
          )}
          <div className={wide ? "flex flex-wrap items-center gap-5" : "flex flex-col gap-3"}>
            <div className={wide ? "min-w-0 flex-[1_1_15rem]" : ""}>
              <WeekBars days={w.thisWeek} range={w.range} today={w.today} mode="meals" label="Calories by meal each day" />
            </div>
            {s.loggedDays > 0 && (
              <table className={`text-sm ${wide ? "min-w-0 flex-[1_1_12rem]" : "w-full"}`}>
                <thead>
                  <tr className="text-xs text-muted">
                    <th className="pb-1.5 text-left font-medium">Meal</th>
                    <th className="pb-1.5 text-right font-medium">Avg/day</th>
                    <th className="pb-1.5 text-right font-medium">Share</th>
                  </tr>
                </thead>
                <tbody>
                  {s.meals.map((m, i) => (
                    <tr key={m.meal} className={`border-t border-line ${i === top ? "font-semibold" : ""}`}>
                      <td className="py-2">
                        <span className="flex items-center gap-2">
                          <span aria-hidden="true" className="inline-block size-3 rounded-sm" style={{ background: MEAL_COLORS[m.meal] }} />
                          {NAMES[m.meal]}
                        </span>
                      </td>
                      <td className="py-2 text-right tabular">{fmt(m.avgPerLoggedDay ?? 0)}</td>
                      <td className={`py-2 text-right tabular ${i === top ? "" : "text-subtle"}`}>{m.share === null ? "—" : `${m.share}%`}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </div>
        </>
      )}
    </section>
  );
}
