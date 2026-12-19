import { useSession } from "../../session";
import { todayIn } from "../../selectedDay";
import { useStats } from "../../stats";
import type { WeekTrend } from "../../types";
import { fmt, formatWeight, weightUnit, weightValue } from "../../units";
import { shortDay, useWeight } from "../../weight";
import { Notice } from "../ui/Notice";
import HoverSlots from "./HoverSlots";
import type { WidgetProps } from "./widgets";

// "Eating vs the scale" (0.28.0 chart widgets): twelve weeks of average calories as bars (coloured by that week's
// calorie status, above is red) with the weekly average weight as a line over them, on its own scale.
const WEEKS = 12;
const W = 326;
const BASE = 140;
const TOP = 18;
const slot = W / WEEKS;
const centre = (i: number) => slot * i + slot / 2;

function Key({ swatch, children }: { swatch: string; children: string }) {
  return (
    <span className="flex items-center gap-1.5">
      <span aria-hidden="true" className={`inline-block size-2.5 rounded-sm ${swatch}`} />
      {children}
    </span>
  );
}

export default function EatingVsScale({ day }: WidgetProps) {
  const { user } = useSession();
  const units = user.units;
  // The 12 weeks ending with the picked day's week (the server anchors a later day on today)
  const path = `/api/trends/weekly?weeks=${WEEKS}&day=${day}`;
  const { data: trends, error } = useStats<{ weeks: WeekTrend[] }>(path, path);
  // The server sends the newest week first: drawn oldest first, left to right, "This wk" last
  const weeks = [...(trends?.weeks ?? [])].sort((a, b) => a.start.localeCompare(b.start));
  const newest = weeks[weeks.length - 1]; // the picked day's week: "This wk" unless a past week was picked
  // The weigh-ins of exactly those weeks
  const { data: weight } = useWeight(weeks[0]?.start, weeks[weeks.length - 1]?.end, weeks.length > 0);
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
    const status = w.status.calories === "above" ? " · over" : w.status.calories === "in" ? " · in range" : w.status.calories === "below" ? " · under" : "";
    return `${shortDay(w.start)}–${shortDay(w.end)}: ${cals[i] === null ? "nothing logged" : `${fmt(cals[i]!)} cal/day avg${status}`}${kg[i] === null ? "" : ` · ${formatWeight(kg[i]!, units)}`}`;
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
                <text x={W} y={160} fontSize="10.5" textAnchor="end" fill="var(--color-muted)">{newest && newest.end < todayIn(user.timezone) ? shortDay(newest.start) : "This wk"}</text>
              </svg>
              <HoverSlots count={weeks.length} name={describe} className="absolute inset-x-0 top-0 flex" style={{ height: `${(BASE / 176) * 100}%` }} />
            </div>
            <div className="flex flex-wrap gap-x-4 gap-y-1 text-xs text-subtle">
              <Key swatch="bg-success opacity-45">Under</Key>
              <Key swatch="bg-success opacity-90">In range</Key>
              <Key swatch="bg-error opacity-90">Over</Key>
              <span className="flex items-center gap-1.5 text-info">
                <span aria-hidden="true" className="inline-block h-0 w-3.5 border-t-2 border-info" />
                Avg weight (line)
              </span>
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
