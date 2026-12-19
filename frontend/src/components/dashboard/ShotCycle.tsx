import { useState } from "react";
import { formatDate } from "../../dateFormat";
import { useSettingsMe } from "../../day";
import { useStats } from "../../stats";
import { SIDE_EFFECTS, type AfterInjection } from "../../types";
import { fmt } from "../../units";
import { Notice } from "../ui/Notice";
import type { WidgetProps } from "./widgets";

// "Your shot cycle" (0.28.0 chart widgets): average calories by day since the shot over the last 12 weeks, with the
// side effects people reported on each day as dots (bigger = stronger). Shows only while GLP-1 tracking is on.
const W = 326;
const LEFT = 52;
const BASE = 120;
const TOP = 22;
const slot = (W - LEFT) / 7;
const centre = (i: number) => LEFT + slot * i + slot / 2;
const dayName = (offset: number) => (offset === 0 ? "shot day" : `day +${offset}`);
const effectName = (e: string) => e.charAt(0).toUpperCase() + e.slice(1).replace("_", " ");

export default function ShotCycle(props: WidgetProps) {
  const { glp1On } = useSettingsMe();
  return glp1On ? <Cycle {...props} /> : null;
}

function Cycle({ day }: WidgetProps) {
  const { data: a, error } = useStats<AfterInjection>("/api/glp1/after-injection", day);
  const { dateFormat } = useSettingsMe();
  const [shown, setShown] = useState<number | null>(null);
  const days = a?.days ?? [];
  const cals = days.filter((d) => d.avgCalories !== null);
  const lowest = cals.reduce<(typeof cals)[number] | null>((m, d) => (m === null || d.avgCalories! < m.avgCalories! ? d : m), null);
  const highest = cals.reduce<(typeof cals)[number] | null>((m, d) => (m === null || d.avgCalories! > m.avgCalories! ? d : m), null);
  const top = Math.ceil((Math.max(1000, ...cals.map((d) => d.avgCalories!)) * 1.08) / 500) * 500;
  const y = (c: number) => BASE - (c / top) * (BASE - TOP);
  // the side effects that were reported on any day, strongest overall first (at most three rows)
  const effects = SIDE_EFFECTS.map((e) => ({ e, total: (a?.sideEffects ?? []).reduce((n, d) => n + (d[e] ?? 0), 0) }))
    .filter((x) => x.total > 0)
    .sort((p, q) => q.total - p.total)
    .slice(0, 3);
  const describe = (i: number) => {
    const d = days.find((x) => x.offset === i);
    const fx = effects.filter(({ e }) => (a?.sideEffects[i]?.[e] ?? 0) > 0).map(({ e }) => effectName(e).toLowerCase());
    return `${i === 0 ? "Shot day" : `Day +${i}`}: ${d?.avgCalories == null ? "no data" : `${fmt(d.avgCalories)} cal avg`}${fx.length ? ` · ${fx.join(", ")}` : ""}`;
  };
  const height = 150 + effects.length * 18;
  return (
    <section aria-label="Your shot cycle" className="flex flex-col gap-3 rounded-2xl bg-container p-5">
      <div className="flex items-center justify-between gap-2">
        <h2 className="text-lg font-bold">Your shot cycle</h2>
        <span className="text-sm text-subtle">last 12 weeks</span>
      </div>
      {error && <Notice msg={{ ok: false, text: error }} />}
      {a &&
        (!a.enough || !lowest || !highest ? (
          <p className="text-subtle">Log two or more shots to see your cycle</p>
        ) : (
          <>
            <div className="flex flex-col gap-0.5">
              <span className="text-sm font-semibold">{`Lowest: ${dayName(lowest.offset)} · ${fmt(lowest.avgCalories!)} avg`}</span>
              <span className="text-sm text-subtle">{`Highest: ${dayName(highest.offset)} · ${fmt(highest.avgCalories!)} avg`}</span>
            </div>
            <div className="relative">
              <svg role="img" aria-label="Average calories by days since shot, with side effects by day" viewBox={`0 0 ${W} ${height}`} className="block w-full">
                <line x1={LEFT} x2={W} y1={BASE} y2={BASE} stroke="var(--color-line)" />
                {Array.from({ length: 7 }, (_, i) => {
                  const d = days.find((x) => x.offset === i);
                  const c = centre(i);
                  return (
                    <g key={i}>
                      {d?.avgCalories != null && <rect data-bar x={c - 12} y={y(d.avgCalories)} width={24} height={BASE - y(d.avgCalories)} rx={4} fill="var(--color-brand)" />}
                      {d?.avgCalories != null && (
                        <text x={c} y={y(d.avgCalories) - 5} textAnchor="middle" fontSize="10" fill="var(--color-ink)">
                          {fmt(d.avgCalories)}
                        </text>
                      )}
                      {i === 0 ? (
                        <g>
                          <rect x={c - 18} y={BASE + 6} width={36} height={17} rx={8.5} fill="var(--color-action)" />
                          <text x={c} y={BASE + 18} textAnchor="middle" fontSize="11" fontWeight="700" fill="var(--color-on-primary)">
                            Shot
                          </text>
                        </g>
                      ) : (
                        <text x={c} y={BASE + 18} textAnchor="middle" fontSize="11" fill="var(--color-subtle)">{`+${i}`}</text>
                      )}
                    </g>
                  );
                })}
                {effects.map(({ e }, row) => {
                  const cy = BASE + 40 + row * 18;
                  return (
                    <g key={e}>
                      <text x={0} y={cy + 4} fontSize="10" fill="var(--color-muted)">
                        {effectName(e)}
                      </text>
                      {Array.from({ length: 7 }, (_, i) => {
                        const v = a.sideEffects[i]?.[e] ?? 0;
                        return v > 0 ? (
                          <circle key={i} cx={centre(i)} cy={cy} r={3 + v * 1.6} fill="var(--color-side-effect)" opacity={Math.min(1, 0.5 + v * 0.17)} />
                        ) : (
                          <circle key={i} cx={centre(i)} cy={cy} r={2} fill="var(--color-line)" />
                        );
                      })}
                    </g>
                  );
                })}
              </svg>
              <div className="absolute inset-y-0 right-0 flex" style={{ left: `${(LEFT / W) * 100}%` }}>
                {Array.from({ length: 7 }, (_, i) => (
                  <button
                    key={i}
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
            {effects.length > 0 && (
              <div className="flex items-center gap-1.5 text-xs text-subtle">
                <span aria-hidden="true" className="inline-block size-2.5 rounded-full bg-side-effect" />
                Side effect (bigger = stronger)
              </div>
            )}
            {a.nextShot && <p className="border-t border-line pt-3 text-sm text-subtle">{`Next shot ${formatDate(a.nextShot, dateFormat)}`}</p>}
          </>
        ))}
    </section>
  );
}
