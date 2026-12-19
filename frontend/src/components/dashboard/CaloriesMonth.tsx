import { useSettingsMe } from "../../day";
import { useStats } from "../../stats";
import type { CaloriesMonth as Month, DayStatus } from "../../types";
import { Notice } from "../ui/Notice";
import type { WidgetProps } from "./widgets";

// "Month calendar" (0.28.0 chart widgets): the month holding the selected day, one square per day coloured by that
// day's calorie status (each judged against its own range). Status is also in words (aria-label), not colour alone.
// Tapping a day moves the Dashboard to it; days after today are disabled. Today is ringed.
const MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
const HEADS = ["Su", "M", "T", "W", "Th", "F", "Sa"];
const word = (status: DayStatus, logged: boolean) => (!logged ? "not logged" : status === "below" ? "under" : status === "in" ? "in range" : status === "above" ? "over" : "logged");
const squareClass = (status: DayStatus, logged: boolean) =>
  !logged
    ? "border border-dashed border-muted text-subtle"
    : status === "below"
      ? "bg-success/45 text-ink"
      : status === "in"
        ? "bg-success text-on-primary"
        : status === "above"
          ? "bg-error text-on-primary"
          : "bg-brand text-on-primary";

function Key({ swatch, children }: { swatch: string; children: string }) {
  return (
    <span className="flex items-center gap-1.5">
      <span aria-hidden="true" className={`inline-block size-2.5 rounded-sm ${swatch}`} />
      {children}
    </span>
  );
}

export default function CaloriesMonth({ day, setDay }: WidgetProps) {
  const month = day.slice(0, 7);
  const { weekStart } = useSettingsMe();
  const { data: m, error } = useStats<Month>(`/api/stats/calories-month?month=${month}`, month);
  const shown = m && m.month === month ? m : null; // the old month waits out the next fetch
  const [y, mo] = month.split("-").map(Number);
  const name = MONTHS[mo - 1];
  const lead = shown ? (new Date(Date.UTC(y, mo - 1, 1)).getUTCDay() - weekStart + 7) % 7 : 0;
  const s = shown?.summary;
  const counts = s
    ? [
        [s.inRange, "in range"],
        [s.under, "under"],
        [s.over, "over"],
        [s.notLogged, "not logged"],
      ]
        .filter(([n]) => (n as number) > 0)
        .map(([n, w]) => `${n} ${w}`)
        .join(" · ")
    : "";
  return (
    <section aria-label="Month calendar" className="flex flex-col gap-3 rounded-2xl bg-container p-5">
      <div className="flex items-center justify-between gap-2">
        <h2 className="text-lg font-bold">{name}</h2>
        <span className="text-sm text-subtle">calories by day</span>
      </div>
      {error && <Notice msg={{ ok: false, text: error }} />}
      {shown && s && (
        <>
          <div className="flex flex-col gap-0.5">
            <span className="text-2xl font-bold tabular">
              {s.inRange} <span className="text-sm font-normal text-subtle">{s.inRange === 1 ? "day in range" : "days in range"}</span>
            </span>
            <span className="text-sm text-subtle">{s.daysSoFar === 1 ? "1 day so far" : `${s.daysSoFar} days so far`}</span>
          </div>
          <div className="grid grid-cols-7 gap-1 text-center text-xs text-subtle" aria-hidden="true">
            {Array.from({ length: 7 }, (_, i) => (
              <span key={i}>{HEADS[(weekStart + i) % 7]}</span>
            ))}
          </div>
          <div className="grid grid-cols-7 gap-1" role="group" aria-label={`${name} ${y}`}>
            {Array.from({ length: lead }, (_, i) => (
              <span key={`pad${i}`} aria-hidden="true" />
            ))}
            {shown.days.map((d) => {
              const n = Number(d.day.slice(8));
              const label = d.future ? `${name} ${n}: future` : `${name} ${n}: ${word(d.status, d.logged)}`;
              const isToday = d.day === shown.today;
              return (
                <button
                  key={d.day}
                  type="button"
                  disabled={d.future}
                  aria-label={label}
                  aria-current={isToday ? "date" : undefined}
                  onClick={() => setDay?.(d.day)}
                  className={`flex h-9 items-center justify-center rounded-md text-xs font-semibold ${
                    d.future ? "border border-line text-subtle" : squareClass(d.status, d.logged)
                  } ${isToday ? "outline-2 outline-offset-1 outline-action" : ""} ${d.day === day ? "ring-2 ring-ink" : ""}`}
                >
                  {n}
                </button>
              );
            })}
          </div>
          <div className="flex flex-wrap gap-x-4 gap-y-1 text-xs text-subtle">
            <Key swatch="bg-success/45">Under</Key>
            <Key swatch="bg-success">In range</Key>
            <Key swatch="bg-error">Over</Key>
            <Key swatch="border border-dashed border-muted">Not logged</Key>
          </div>
          {counts && <p className="border-t border-line pt-3 text-sm text-subtle">{`${counts} · tap a day to open its log`}</p>}
        </>
      )}
    </section>
  );
}
