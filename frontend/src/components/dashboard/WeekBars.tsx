import { MEAL_COLORS } from "../../themes";
import type { DayStatus, WeekMeal } from "../../types";
import { fmt } from "../../units";
import HoverSlots from "./HoverSlots";

// The weekly calorie chart both widgets draw (2026-12-04 mockups): one slot per day of the week, the calorie range
// as a shaded band with dashed edges, today's label in an orange pill. "compare": last week as a dashed outline
// behind, this week in front coloured by range (light green under, green in, red over). "meals": each day stacked
// breakfast, lunch, dinner, snacks from the bottom. Hovering or focusing a day shows its figures.
// 0.28.0 chart widgets: "nutrient" draws one nutrient per day against its range (above is blue when more is fine, as
// protein and fibre; red otherwise; today's bar, still filling, is a dashed outline). "steps" draws steps per day
// against a dashed goal line (at the goal or over: blue; under: faded). `total` is the figure for any mode.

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
/** One day's bar: the calorie week's days fit this, and so do the nutrient and steps weeks' once mapped. */
export type BarDay = { day: string; logged: boolean; total: number; status: DayStatus; byMeal?: Record<WeekMeal, number>; hit?: boolean; note?: string /* said after the figure: "2 foods had no sodium data" */ };
type Mode = "compare" | "meals" | "nutrient" | "steps";
type Props = {
  days: BarDay[];
  range: { min: number; max: number } | null;
  today: string;
  mode: Mode;
  ghost?: Ghost[];
  label: string;
  moreIsFine?: boolean; // nutrient: above the range is good news (blue), not red
  goalLine?: number; // steps: the goal per day
  unit?: string; // what a figure counts, for the day buttons ("calories" by default)
};

/** A round top for the axis: at least the range and every bar, with a little room. Calories round to 500s; the others to a half of their power of ten. */
function scaleTop(values: number[], range: Props["range"], mode: Mode, goal?: number) {
  if (mode === "compare" || mode === "meals") {
    const most = Math.max(1000, range?.max ?? 0, ...values);
    return Math.ceil((most * 1.08) / 500) * 500;
  }
  const most = Math.max(1, range?.max ?? 0, goal ?? 0, ...values) * 1.08;
  const step = 10 ** Math.floor(Math.log10(most)) / 2;
  return Math.ceil(most / step) * step;
}

const fillFor = (d: BarDay, range: Props["range"], moreIsFine?: boolean) =>
  !range || d.status === null
    ? { fill: "var(--color-brand)", opacity: "1" }
    : d.status === "above"
      ? { fill: moreIsFine ? "var(--color-info)" : "var(--color-error)", opacity: "1" }
      : { fill: "var(--color-success)", opacity: d.status === "below" ? "0.45" : "1" };

// Steps: the server's per-day `hit` (judged against the exact goal, as its daysHit is); an older server: against the line
const stepsFill = (d: BarDay, goal?: number) => ({ fill: "var(--color-info)", opacity: goal !== undefined && !(d.hit ?? d.total >= goal) ? "0.45" : "1" });

// Nutrient days name their status in words too, so it isn't told by colour alone ("over" where over is bad, as calories)
const statusWord = (s: DayStatus, moreIsFine?: boolean) => (s === "below" ? ", under" : s === "in" ? ", in range" : s === "above" ? (moreIsFine ? ", above" : ", over") : "");

export default function WeekBars({ days, range, today, mode, ghost, label, moreIsFine, goalLine, unit = "calories" }: Props) {
  const top = scaleTop([...days.map((d) => d.total), ...(ghost ?? []).map((g) => g.total)], range, mode, goalLine);
  const y = (cal: number) => BASE - (cal / top) * (BASE - TOP);
  // A limit's range starts at 0, the same place as the axis
  const ticks = [
    ...new Set(
      mode === "steps"
        ? [0, ...(goalLine !== undefined ? [goalLine] : [Math.round(top / 2)])]
        : [0, ...(range ? [range.min, range.max] : [mode === "nutrient" ? Math.round(top / 2) : Math.round(top / 2 / 500) * 500])],
    ),
  ];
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
        {mode === "steps" && goalLine !== undefined && <line data-goal-line x1={LEFT} x2={W} y1={y(goalLine)} y2={y(goalLine)} stroke="var(--color-warning)" strokeDasharray="4 3" />}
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
              {day.logged && mode === "nutrient" && day.day !== today && (
                <rect data-bar x={c - 8} y={y(day.total)} width={16} height={BASE - y(day.total)} rx={4} fill={fillFor(day, range, moreIsFine).fill} fillOpacity={fillFor(day, range, moreIsFine).opacity} />
              )}
              {day.logged && mode === "nutrient" && day.day === today && (
                <rect data-today-bar x={c - 8} y={y(day.total)} width={16} height={BASE - y(day.total)} rx={4} fill="none" stroke={fillFor(day, range, moreIsFine).fill} strokeWidth={1.5} strokeDasharray="3 2" />
              )}
              {day.logged && mode === "steps" && day.day === today && (
                <rect data-today-bar x={c - 8} y={y(day.total)} width={16} height={BASE - y(day.total)} rx={4} fill="none" stroke={stepsFill(day, goalLine).fill} strokeWidth={1.5} strokeDasharray="3 2" />
              )}
              {day.logged && mode === "steps" && day.day !== today && (
                <rect data-bar x={c - 8} y={y(day.total)} width={16} height={BASE - y(day.total)} rx={4} fill={stepsFill(day, goalLine).fill} fillOpacity={stepsFill(day, goalLine).opacity} />
              )}
              {day.logged &&
                mode === "meals" &&
                MEALS.reduce<{ at: number; els: JSX.Element[] }>(
                  ({ at, els }, m) => {
                    const v = day.byMeal?.[m] ?? 0;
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
      <HoverSlots
        count={days.length}
        className="absolute inset-y-0 right-0 flex"
        style={{ left: `${(LEFT / W) * 100}%` }}
        name={(i) => `${short(days[i].day)}: ${days[i].logged ? `${fmt(days[i].total)} ${unit}${mode === "nutrient" ? statusWord(days[i].status, moreIsFine) : ""}${days[i].note ? `, ${days[i].note}` : ""}` : "nothing logged"}`}
        tooltip={(i) => {
          const d = days[i];
          const g = ghost?.[i];
          return (
            <>
              <p className="font-semibold">
                {short(d.day)} · {d.logged ? fmt(d.total) : "Nothing logged"}
              </p>
              {d.logged && d.note && <p className="text-subtle">{d.note}</p>}
              {mode === "compare" && g && <p className="text-subtle">Last week {g.logged ? fmt(g.total) : "—"}</p>}
              {mode === "meals" && d.logged && MEALS.map((m) => <p key={m} className="text-subtle">{`${MEAL_LABEL[m]} ${fmt(d.byMeal?.[m] ?? 0)}`}</p>)}
            </>
          );
        }}
      />
    </div>
  );
}
