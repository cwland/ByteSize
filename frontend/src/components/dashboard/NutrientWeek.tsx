import { useEffect, useState } from "react";
import { formatDayRange } from "../../dateFormat";
import { useSettingsMe } from "../../day";
import { countsText, useStats } from "../../stats";
import type { DayStatus, NutrientWeek as Week, StatNutrient } from "../../types";
import { fmt } from "../../units";
import { Notice } from "../ui/Notice";
import WeekBars from "./WeekBars";
import type { WidgetProps } from "./widgets";

// "Nutrients this week" (0.28.0 chart widgets): one nutrient at a time against its range, picked by chips. The
// chip picked last is remembered on this device. Wide cards add a side list: every nutrient's average and status.
const KEY = "bytesize.nutrientWeekChip";
const LABEL: Record<StatNutrient, string> = { calories: "Calories", protein_g: "Protein", fiber_g: "Fiber" };
const unitOf = (n: StatNutrient) => (n === "calories" ? "cal" : "g");
const STATUS_WORD: Record<"below" | "in" | "above", string> = { below: "Under", in: "In range", above: "Above" };
const isNutrient = (v: unknown): v is StatNutrient => v === "calories" || v === "protein_g" || v === "fiber_g";

function remembered(): StatNutrient {
  try {
    const v = localStorage.getItem(KEY);
    if (isNutrient(v)) return v;
  } catch {
    // no storage
  }
  return "calories";
}
function remember(n: StatNutrient) {
  try {
    localStorage.setItem(KEY, n);
  } catch {
    // no storage
  }
}
const statusColour = (s: DayStatus, moreIsFine: boolean) => (s === "above" ? (moreIsFine ? "text-info" : "text-error") : s === null ? "text-subtle" : "text-success");

export default function NutrientWeek({ day, wide }: WidgetProps) {
  const [pick, setPick] = useState<StatNutrient>(remembered);
  const { data: w, error } = useStats<Week>(`/api/stats/nutrient-week?day=${day}&nutrient=${pick}`, `${day}|${pick}`);
  const { dateFormat } = useSettingsMe();
  // a remembered nutrient this person no longer has a range for: the first one they do
  useEffect(() => {
    if (w && w.available.length > 0 && !w.available.some((a) => a.nutrient === pick)) setPick(w.available[0].nutrient);
  }, [w, pick]);
  const choose = (n: StatNutrient) => {
    remember(n);
    setPick(n);
  };
  const shown = w && w.nutrient === pick ? w : null; // the old figures wait out the next fetch
  const unit = unitOf(pick);
  const today = shown?.days.find((d) => d.isToday && d.logged);
  return (
    <section aria-label="Nutrients this week" className="flex flex-col gap-3 rounded-2xl bg-container p-5">
      <div className="flex items-center justify-between gap-2">
        <h2 className="text-lg font-bold">Nutrients this week</h2>
        {w && <span className="text-sm text-subtle">{formatDayRange(w.weekStart, w.weekEnd, dateFormat, w.today)}</span>}
      </div>
      {error && <Notice msg={{ ok: false, text: error }} />}
      {w && w.available.length === 0 && <p className="text-subtle">Pick a plan to see your ranges</p>}
      {w && w.available.length > 0 && (
        <div className={wide ? "grid gap-5 sm:grid-cols-[minmax(0,1fr)_minmax(0,14rem)]" : "flex flex-col gap-3"}>
          <div className="flex min-w-0 flex-col gap-3">
            <div className="flex flex-wrap gap-2">
              {w.available.map((a) => (
                <button
                  key={a.nutrient}
                  type="button"
                  aria-pressed={a.nutrient === pick}
                  onClick={() => choose(a.nutrient)}
                  className={`rounded-full px-3 py-1 text-sm font-semibold ${a.nutrient === pick ? "bg-action text-on-primary" : "bg-pressed text-subtle"}`}
                >
                  {LABEL[a.nutrient]}
                </button>
              ))}
            </div>
            {shown &&
              (shown.summary.loggedDays > 0 ? (
                <>
                  <div className="flex flex-col gap-0.5">
                    <span className="text-2xl font-bold tabular">{`${fmt(shown.summary.avgPerLoggedDay ?? 0)} ${unit} avg/day`}</span>
                    {shown.range && (
                      <span className="text-sm text-subtle">
                        {`Range ${fmt(shown.range.min)}–${fmt(shown.range.max)} ${unit}`}
                        {today ? ` · today ${fmt(today.total)} ${unit} so far` : ""}
                      </span>
                    )}
                  </div>
                  <WeekBars
                    days={shown.days}
                    range={shown.range}
                    today={shown.today}
                    mode="nutrient"
                    moreIsFine={shown.moreIsFine}
                    unit={unit === "cal" ? "calories" : "g"}
                    label={`${LABEL[pick]} per day this week${shown.range ? ` against the ${fmt(shown.range.min)} to ${fmt(shown.range.max)} ${unit} range` : ""}`}
                  />
                  <div className="flex flex-wrap gap-x-4 gap-y-1 text-xs text-subtle">
                    <span>Under</span>
                    <span>In range</span>
                    <span className={shown.moreIsFine ? "text-info" : "text-error"}>{shown.moreIsFine ? "Above" : "Over"}</span>
                    <span>Today so far: dashed</span>
                  </div>
                  {shown.range && <p className="border-t border-line pt-3 text-sm text-subtle">{countsText(shown.summary, pick === "calories" ? "over" : "above")}</p>}
                </>
              ) : (
                <p className="text-subtle">Nothing logged this week yet</p>
              ))}
          </div>
          {wide && (
            <ul className="flex flex-col gap-1 self-start">
              {w.available.map((a) => (
                <li key={a.nutrient}>
                  <button type="button" onClick={() => choose(a.nutrient)} className={`flex w-full items-baseline justify-between gap-2 rounded-lg px-2 py-1.5 text-left text-sm ${a.nutrient === pick ? "bg-pressed" : ""}`}>
                    <span className="font-semibold">{LABEL[a.nutrient]}</span>{" "}
                    <span className="tabular text-subtle">{a.avgPerLoggedDay === null ? "—" : `${fmt(a.avgPerLoggedDay)} ${unitOf(a.nutrient)}`}</span>{" "}
                    <span className={`text-xs font-semibold ${statusColour(a.status, a.nutrient !== "calories")}`}>{a.status ? STATUS_WORD[a.status] : ""}</span>
                  </button>
                </li>
              ))}
            </ul>
          )}
        </div>
      )}
    </section>
  );
}
