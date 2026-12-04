import { useState } from "react";
import { MEAL_COLORS } from "../../themes";
import type { CaloriesWeekDay, WeekMeal } from "../../types";
import { fmt } from "../../units";

// The weekly calorie chart both widgets draw (2026-12-04 mockups): one slot per day of the week, the calorie range
// as a shaded band with dashed edges, today's label in an orange pill. "compare": last week as a dashed outline
// behind, this week in front coloured by range (light green under, green in, red over). "meals": each day stacked
// breakfast, lunch, dinner, snacks from the bottom. Hovering or focusing a day shows its figures.

const MEALS: WeekMeal[] = ["breakfast", "lunch", "dinner", "snacks"];
const MEAL_LABEL: Record<WeekMeal, string> = { breakfast: "Breakfast", lunch: "Lunch", dinner: "Dinner", snacks: "Snacks/Other" };
const SHORT = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
const W = 326;
const LEFT = 34;
const BASE = 160;
const TOP = 12;
const slot = (W - LEFT) / 7;
const centre = (i: number) => LEFT + slot * i + slot / 2;
const short = (day: string) => {
  const [y, m, d] = day.split("-").map(Number);
  return SHORT[new Date(Date.UTC(y, m - 1, d)).getUTCDay()];
};

type Ghost = { day: string; logged: boolean; total: number };
type Props = { days: CaloriesWeekDay[]; range: { min: number; max: number } | null; today: string; mode: "compare" | "meals"; ghost?: Ghost[]; label: string };

/** A round top for the axis: at least the range and every bar, with a little room. */
function scaleTop(values: number[], range: Props["range"]) {
  const most = Math.max(1000, range?.max ?? 0, ...values);
  return Math.ceil((most * 1.08) / 500) * 500;
}

const fillFor = (d: CaloriesWeekDay, range: Props["range"]) =>
  !range || d.status === null
    ? { fill: "var(--color-brand)", opacity: "1" }
    : d.status === "above"
      ? { fill: "var(--color-error)", opacity: "1" }
      : { fill: "var(--color-success)", opacity: d.status === "below" ? "0.45" : "1" };

export default function WeekBars({ days, range, today, mode, ghost, label }: Props) {
  const [shown, setShown] = useState<number | null>(null);
  const top = scaleTop([...days.map((d) => d.total), ...(ghost ?? []).map((g) => g.total)], range);
  const y = (cal: number) => BASE - (cal / top) * (BASE - TOP);
  const ticks = [0, ...(range ? [range.min, range.max] : [Math.round(top / 2 / 500) * 500])];
  const d = shown === null ? null : days[shown];
  const g = shown === null ? null : ghost?.[shown];
  return (
    <div className="relative">
      <svg role="img" aria-label={label} viewBox={`0 0 ${W} 184`} className="block w-full">
        {range && (
          <g data-band>
            <rect x={LEFT} y={y(range.max)} width={W - LEFT} height={y(range.min) - y(range.max)} fill="var(--color-success-subtle)" />
            <line x1={LEFT} x2={W} y1={y(range.max)} y2={y(range.max)} stroke="var(--color-success)" strokeDasharray="3 3" opacity={0.7} />
            <line x1={LEFT} x2={W} y1={y(range.min)} y2={y(range.min)} stroke="var(--color-success)" strokeDasharray="3 3" opacity={0.7} />
          </g>
        )}
        <line x1={LEFT} x2={W} y1={BASE} y2={BASE} stroke="var(--color-line)" />
        {ticks.map((t) => (
          <text key={t} x={LEFT - 6} y={y(t) + 3} textAnchor="end" fontSize="9" fill="var(--color-muted)">
            {fmt(t)}
          </text>
        ))}
        {days.map((day, i) => {
          const c = centre(i);
          const gh = ghost?.[i];
          return (
            <g key={day.day} data-day={day.day}>
              {gh && (
                <rect data-ghost x={c - 14} y={y(gh.total)} width={28} height={Math.max(0, BASE - y(gh.total))} rx={4} fill="none" stroke="var(--color-muted)" strokeWidth={1.2} strokeDasharray="3 2" />
              )}
              {day.logged && mode === "compare" && (
                <rect data-bar x={c - 8} y={y(day.total)} width={16} height={BASE - y(day.total)} rx={4} fill={fillFor(day, range).fill} fillOpacity={fillFor(day, range).opacity} />
              )}
              {day.logged &&
                mode === "meals" &&
                MEALS.reduce<{ at: number; els: JSX.Element[] }>(
                  ({ at, els }, m) => {
                    const v = day.byMeal[m];
                    return { at: at + v, els: [...els, <rect key={m} data-meal={m} x={c - 13} y={y(at + v)} width={26} height={BASE - y(v)} fill={MEAL_COLORS[m]} stroke="var(--color-container)" strokeWidth={1} />] };
                  },
                  { at: 0, els: [] },
                ).els}
              {day.day === today ? (
                <g data-testid="today-label">
                  <rect x={c - 15} y={168} width={30} height={14} rx={7} fill="var(--color-action)" />
                  <text x={c} y={178} textAnchor="middle" fontSize="9" fontWeight="700" fill="var(--color-on-primary)">
                    {short(day.day)}
                  </text>
                </g>
              ) : (
                <text x={c} y={178} textAnchor="middle" fontSize="9" fill="var(--color-subtle)">
                  {short(day.day)}
                </text>
              )}
            </g>
          );
        })}
      </svg>
      {/* One button per day over its slot: hover or focus shows that day's figures */}
      <div className="absolute inset-y-0 right-0 flex" style={{ left: `${(LEFT / W) * 100}%` }}>
        {days.map((day, i) => {
          const name = `${short(day.day)}: ${day.logged ? `${fmt(day.total)} calories` : "nothing logged"}`;
          return (
            <button
              key={day.day}
              type="button"
              aria-label={name}
              title={name}
              onMouseEnter={() => setShown(i)}
              onMouseLeave={() => setShown(null)}
              onFocus={() => setShown(i)}
              onBlur={() => setShown(null)}
              className="flex-1 rounded-md focus-visible:outline-2 focus-visible:outline-action"
            />
          );
        })}
      </div>
      {d && (
        <div role="tooltip" className="pointer-events-none absolute left-1/2 top-0 -translate-x-1/2 rounded-lg bg-pressed px-3 py-1.5 text-xs shadow">
          <p className="font-semibold">
            {short(d.day)} · {d.logged ? fmt(d.total) : "Nothing logged"}
          </p>
          {mode === "compare" && g && <p className="text-subtle">Last week {g.logged ? fmt(g.total) : "—"}</p>}
          {mode === "meals" && d.logged && MEALS.map((m) => <p key={m} className="text-subtle">{`${MEAL_LABEL[m]} ${fmt(d.byMeal[m])}`}</p>)}
        </div>
      )}
    </div>
  );
}
