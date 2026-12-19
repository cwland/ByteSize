import { formatDayRange } from "../../dateFormat";
import { useSettingsMe } from "../../day";
import { useStats } from "../../stats";
import type { StepsWeek as Week } from "../../types";
import { fmt } from "../../units";
import { Notice } from "../ui/Notice";
import WeekBars from "./WeekBars";
import type { WidgetProps } from "./widgets";

// "Steps & workouts" (0.28.0 chart widgets): steps per day this week against the steps goal (a dashed line), and what
// the week's workouts earned. A day with no steps recorded is empty, not zero.
function Key({ swatch, children }: { swatch: string; children: string }) {
  return (
    <span className="flex items-center gap-1.5">
      <span aria-hidden="true" className={`inline-block size-2.5 rounded-sm ${swatch}`} />
      {children}
    </span>
  );
}

export default function StepsWeek({ day }: WidgetProps) {
  const { data: w, error } = useStats<Week>(`/api/stats/steps-week?day=${day}`, day);
  const { dateFormat } = useSettingsMe();
  const s = w?.summary;
  const goal = w?.goalPerDay ?? null;
  const any = !!w && w.days.some((d) => d.steps !== null);
  return (
    <section aria-label="Steps & workouts" className="flex flex-col gap-3 rounded-2xl bg-container p-5">
      <div className="flex items-center justify-between gap-2">
        <h2 className="text-lg font-bold">Steps &amp; workouts</h2>
        {w && <span className="text-sm text-subtle">{formatDayRange(w.weekStart, w.weekEnd, dateFormat, w.today)}</span>}
      </div>
      {error && <Notice msg={{ ok: false, text: error }} />}
      {w && s && (
        <>
          {any ? (
            <>
              <div className="flex flex-col gap-0.5">
                <span className="text-2xl font-bold tabular">
                  {fmt(s.avgSteps ?? 0)} <span className="text-sm font-normal text-subtle">avg steps/day</span>
                </span>
                <span className="text-sm text-subtle">{goal !== null ? `Goal ${fmt(goal)}/day${s.fullDays > 0 ? ` · ${s.daysHit} of ${s.fullDays} full days hit` : ""}` : "No steps goal"}</span>
              </div>
              <WeekBars
                days={w.days.map((d) => ({ day: d.day, logged: d.steps !== null, total: d.steps ?? 0, status: null, hit: d.hit }))}
                range={null}
                today={w.today}
                mode="steps"
                goalLine={goal ?? undefined}
                unit="steps"
                label={`Steps per day this week${goal !== null ? ` against a ${fmt(goal)} goal` : ""}`}
              />
              <div className="flex flex-wrap gap-x-4 gap-y-1 text-xs text-subtle">
                {goal !== null && <Key swatch="bg-info">Goal hit</Key>}
                {goal !== null && <Key swatch="bg-info opacity-45">Under goal</Key>}
                <Key swatch="border border-dashed border-info">Today so far</Key>
              </div>
            </>
          ) : (
            <p className="text-subtle">No steps recorded this week yet</p>
          )}
          <p className="border-t border-line pt-3 text-sm text-subtle">{`${s.workouts} ${s.workouts === 1 ? "workout" : "workouts"} · ${fmt(s.workoutCalories)} cal earned this week`}</p>
        </>
      )}
    </section>
  );
}
