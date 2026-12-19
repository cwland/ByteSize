import { useStats } from "../../stats";
import type { MacroSplit as Split, MacrosStats } from "../../types";
import { fmt } from "../../units";
import { Notice } from "../ui/Notice";
import type { WidgetProps } from "./widgets";

// "Macro split" (0.28.0 chart widgets): each macro's share of calories (protein and carbs 4 cal/g, fat 9) as one
// stacked bar for today, this week's average and last week's. The percents are whole and add to 100 (server side).
const MONTH = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
const shortDate = (day: string) => `${MONTH[Number(day.slice(5, 7)) - 1]} ${Number(day.slice(8))}`;
const PARTS = [
  { key: "protein", name: "Protein", grams: "protein_g", colour: "var(--color-info)" },
  { key: "carbs", name: "Carbs", grams: "carbs_g", colour: "var(--color-warning)" },
  { key: "fat", name: "Fat", grams: "fat_g", colour: "var(--color-brand)" },
] as const;

function Row({ name, note, s }: { name: string; note: string; s: Split }) {
  return (
    <div className="flex flex-col gap-1.5">
      <div className="flex justify-between text-sm">
        <span className="font-semibold">{name}</span>
        <span className="text-subtle">{s.shares ? note : ""}</span>
      </div>
      {s.shares ? (
        <>
          <div
            role="img"
            aria-label={`${name}: ${PARTS.map((p) => `${p.name.toLowerCase()} ${s.shares![p.key]} percent`).join(", ")}`}
            className="flex h-6 gap-0.5 overflow-hidden rounded-md"
          >
            {PARTS.map((p) => (
              <div key={p.key} data-share={p.key} style={{ width: `${s.shares![p.key]}%`, background: p.colour }} className="flex items-center pl-1.5 text-xs font-bold text-on-primary">
                {s.shares![p.key] >= 8 ? `${s.shares![p.key]}%` : ""}
              </div>
            ))}
          </div>
          <div className="grid grid-cols-3 text-xs text-subtle">
            {PARTS.map((p) => (
              <span key={p.key} className="tabular">{`${p.name} ${fmt(s[p.grams])} g`}</span>
            ))}
          </div>
        </>
      ) : (
        <p className="text-sm text-subtle">No food logged</p>
      )}
    </div>
  );
}

export default function MacroSplit({ day, isToday }: WidgetProps) {
  const { data, error, loadedKey } = useStats<MacrosStats>(`/api/stats/macros?day=${day}`, day);
  // The figures don't name their day: the old day's wait out the next fetch, never shown under the new day's name
  const m = data && loadedKey === day ? data : null;
  const perDay = (s: Split) => `${fmt(s.calories)} cal/day`;
  return (
    <section aria-label="Macro split" className="flex flex-col gap-3 rounded-2xl bg-container p-5">
      <div className="flex items-center justify-between gap-2">
        <h2 className="text-lg font-bold">Macro split</h2>
        <span className="text-sm text-subtle">share of calories</span>
      </div>
      {error && <Notice msg={{ ok: false, text: error }} />}
      {m && (
        <>
          {m.thisWeek.shares && (
            <div className="flex flex-col gap-0.5">
              <span className="text-2xl font-bold tabular">{`${m.thisWeek.shares.protein}%`}</span>
              <span className="text-sm text-subtle">
                from protein this week
                {m.lastWeek.shares ? ` · ${m.thisWeek.shares.protein - m.lastWeek.shares.protein >= 0 ? "↑" : "↓"} ${Math.abs(m.thisWeek.shares.protein - m.lastWeek.shares.protein)} points on last week` : ""}
              </span>
            </div>
          )}
          <div className="flex flex-col gap-4">
            <Row name={isToday ? "Today" : shortDate(day)} note={`${fmt(m.day.calories)} cal${isToday ? " so far" : ""}`} s={m.day} />
            <Row name="This week avg" note={perDay(m.thisWeek)} s={m.thisWeek} />
            <Row name="Last week avg" note={perDay(m.lastWeek)} s={m.lastWeek} />
          </div>
          <p className="border-t border-line pt-3 text-sm text-subtle">Share = each macro's calories (protein and carbs 4 cal/g, fat 9 cal/g) out of the total</p>
        </>
      )}
    </section>
  );
}
