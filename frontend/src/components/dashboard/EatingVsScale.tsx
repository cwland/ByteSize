import { useState } from "react";
import { useSession } from "../../session";
import { addDays } from "../../selectedDay";
import { useStats } from "../../stats";
import type { WeekTrend } from "../../types";
import { fmt, formatWeight, weightUnit, weightValue } from "../../units";
import { shortDay, useWeight } from "../../weight";
import { Notice } from "../ui/Notice";
import type { WidgetProps } from "./widgets";

// "Eating vs the scale" (0.28.0 chart widgets): twelve weeks of average calories as bars (coloured by that week's
// calorie status, above is red) with the weekly average weight as a line over them, on its own scale.
const WEEKS = 12;
const W = 326;
const BASE = 140;
const TOP = 18;
const slot = W / WEEKS;
const centre = (i: number) => slot * i + slot / 2;

export default function EatingVsScale({ day }: WidgetProps) {
  const { user } = useSession();
  const units = user.units;
  const { data: trends, error } = useStats<{ weeks: WeekTrend[] }>(`/api/trends/weekly?weeks=${WEEKS}`, day);
  const { data: weight } = useWeight(addDays(day, -7 * WEEKS));
  const [shown, setShown] = useState<number | null>(null);
  const weeks = trends?.weeks ?? [];
  // the weekly average weight (kg) of the weigh-ins inside each week; null when there were none
  const kg = weeks.map((w) => {
    const ins = (weight?.weighIns ?? []).filter((p) => p.day >= w.start && p.day <= w.end);
    return ins.length ? ins.reduce((a, p) => a + p.weightKg, 0) / ins.length : null;
  });
  const cals = weeks.map((w) => w.avg.calories);
  const withCals = cals.filter((c): c is number => c !== null);
  const judged = weeks.filter((w) => w.status.calories !== null);
  const inRange = judged.filter((w) => w.status.calories === "in").length;
  const weights = kg.filter((k): k is number => k !== null);
  const top = Math.ceil((Math.max(1000, ...withCals) * 1.1) / 500) * 500;
  const y = (c: number) => BASE - (c / top) * (BASE - TOP);
  const lo = Math.min(...weights);
  const hi = Math.max(...weights);
  const yw = (k: number) => (hi === lo ? 50 : 24 + ((hi - k) / (hi - lo)) * 70);
  const line = kg.flatMap((k, i) => (k === null ? [] : [{ x: centre(i), y: yw(k) }]));
  const change = weights.length >= 2 ? weights[0] - weights[weights.length - 1] : null;
  const avgCal = withCals.length ? withCals.reduce((a, b) => a + b, 0) / withCals.length : null;
  const describe = (i: number) => {
    const w = weeks[i];
    return `${shortDay(w.start)}–${shortDay(w.end)}: ${cals[i] === null ? "nothing logged" : `${fmt(cals[i]!)} cal/day avg`}${kg[i] === null ? "" : ` · ${formatWeight(kg[i]!, units)}`}`;
  };
  return (
    <section aria-label="Eating vs the scale" className="flex flex-col gap-3 rounded-2xl bg-container p-5">
      <div className="flex items-center justify-between gap-2">
        <h2 className="text-lg font-bold">Eating vs the scale</h2>
        <span className="text-sm text-subtle">{WEEKS} weeks</span>
      </div>
      {error && <Notice msg={{ ok: false, text: error }} />}
      {trends &&
        (avgCal === null ? (
          <p className="text-subtle">Nothing logged in the last {WEEKS} weeks</p>
        ) : (
          <>
            <div className="flex flex-col gap-0.5">
              <span className="text-2xl font-bold tabular">{`${fmt(avgCal)} avg cal/day`}</span>
              {change !== null && (
                <span className="text-sm text-subtle">
                  Weight <span className={change > 0 ? "text-success" : ""}>{`${change > 0 ? "↓" : change < 0 ? "↑" : ""} ${Math.abs(weightValue(Math.abs(change), units))} ${weightUnit(units)}`.trim()}</span> over the same weeks
                </span>
              )}
            </div>
            <div className="relative">
              <svg role="img" aria-label="Weekly average calories as bars with weekly average weight as a line over 12 weeks" viewBox={`0 0 ${W} 176`} className="block w-full">
                <line x1={0} x2={W} y1={BASE} y2={BASE} stroke="var(--color-line)" />
                {weeks.map((w, i) => {
                  const c = cals[i];
                  if (c === null) return null;
                  const s = w.status.calories;
                  const fill = s === null ? "var(--color-brand)" : s === "above" ? "var(--color-error)" : "var(--color-success)";
                  return <rect key={w.start} data-bar x={centre(i) - 8} y={y(c)} width={16} height={BASE - y(c)} rx={3} fill={fill} fillOpacity={s === "below" ? 0.45 : 0.9} />;
                })}
                {line.length > 1 && <path data-weight-line d={line.map((p, i) => `${i ? "L" : "M"}${p.x.toFixed(1)},${p.y.toFixed(1)}`).join(" ")} fill="none" stroke="var(--color-info)" strokeWidth={2.4} strokeLinecap="round" strokeLinejoin="round" />}
                {line.map((p) => (
                  <circle key={p.x} cx={p.x} cy={p.y} r={2.8} fill="var(--color-container)" stroke="var(--color-info)" strokeWidth={1.6} />
                ))}
                <text x={0} y={160} fontSize="10.5" fill="var(--color-muted)">{weeks[0] ? shortDay(weeks[0].start) : ""}</text>
                <text x={W} y={160} fontSize="10.5" textAnchor="end" fill="var(--color-muted)">This wk</text>
              </svg>
              <div className="absolute inset-x-0 top-0 flex" style={{ height: `${(BASE / 176) * 100}%` }}>
                {weeks.map((w, i) => (
                  <button
                    key={w.start}
                    type="button"
                    aria-label={describe(i)}
                    title={describe(i)}
                    onMouseEnter={() => setShown(i)}
                    onMouseLeave={() => setShown(null)}
                    onFocus={() => setShown(i)}
                    onBlur={() => setShown(null)}
                    className="flex-1 rounded-md focus-visible:outline-2 focus-visible:outline-action"
                  />
                ))}
              </div>
              {shown !== null && (
                <div role="tooltip" className="pointer-events-none absolute left-1/2 top-0 -translate-x-1/2 rounded-lg bg-pressed px-3 py-1.5 text-xs shadow">
                  {describe(shown)}
                </div>
              )}
            </div>
            <div className="flex flex-wrap gap-x-4 gap-y-1 text-xs text-subtle">
              <span>In range</span>
              <span className="text-error">Over</span>
              <span className="text-info">Avg weight (line)</span>
            </div>
            {judged.length > 0 && (
              <p className="border-t border-line pt-3 text-sm text-subtle">
                {inRange} of {judged.length} weeks in your calorie range
              </p>
            )}
          </>
        ))}
    </section>
  );
}
