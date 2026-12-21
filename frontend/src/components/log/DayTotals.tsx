import { ArrowLeftRight } from "lucide-react";
import type { Day, ExtraNutrient, NutrientKey, Range, Targets, Units } from "../../types";
import { linkButton } from "../ui/styles";
import { planName, planPickerHref } from "../../plans";
import { foodsWithout, isLimit, rangeText } from "../../nutrientTargets";
import { fmt, waterUnit, waterValue } from "../../units";

type Row = { name: string; key: NutrientKey; unit: string; target?: keyof Pick<Targets, "calories" | "protein_g" | "fiber_g" | "water_ml">; extra?: ExtraNutrient; onlyWithTarget?: boolean };
const ROWS: Row[] = [
  { name: "Calories", key: "calories", unit: "", target: "calories" },
  { name: "Protein", key: "protein_g", unit: "g", target: "protein_g" },
  { name: "Carbs", key: "carbs_g", unit: "g", extra: "carbs_g" },
  { name: "Fat", key: "fat_g", unit: "g", extra: "fat_g" },
  { name: "Saturated fat", key: "saturated_fat_g", unit: "g", extra: "saturated_fat_g", onlyWithTarget: true },
  { name: "Fiber", key: "fiber_g", unit: "g", target: "fiber_g" },
  { name: "Sugar", key: "sugar_g", unit: "g" },
  { name: "Added sugar", key: "added_sugar_g", unit: "g", extra: "added_sugar_g", onlyWithTarget: true },
  { name: "Sodium", key: "sodium_mg", unit: "mg", extra: "sodium_mg" },
  { name: "Water", key: "water_ml", unit: "", target: "water_ml" },
];

// The plan picker, as Goals › Change plan opens it, coming back to the Dashboard
const openPlanPicker = () => (window.location.hash = planPickerHref("/"));

// "Day totals" (a Dashboard widget): the plan in force that day with Change plan (§41; Pick a plan without one), then
// eaten vs the target range for the day ("—" where there is no target).
// The server sums a nutrient a food doesn't say as 0, and that number shows (§31).
// isToday: on a past day there's no change-plan button (plans only start today, §46)
export default function DayTotals({
  day,
  units,
  earned = null,
  isToday = true,
}: {
  day: Day;
  units: Units;
  earned?: string | null /* "Earned today: 320" (§40b) */;
  isToday?: boolean;
}) {
  const targets: Targets | null = day.targets;
  const amount = (row: Row, v: number) =>
    row.key === "water_ml" ? `${fmt(waterValue(v, units))} ${waterUnit(units)}` : `${fmt(v)}${row.unit ? ` ${row.unit}` : ""}`;
  const range = (row: Row, r: Range) =>
    row.key === "water_ml"
      ? `${fmt(waterValue(r.min, units))}–${fmt(waterValue(r.max, units))} ${waterUnit(units)}`
      : `${fmt(r.min)}–${fmt(r.max)}${row.unit ? ` ${row.unit}` : ""}`;
  return (
    <section aria-labelledby="day-totals" className="rounded-2xl bg-container p-5">
      <h2 id="day-totals" className="text-lg font-bold">
        Day totals
      </h2>
      {targets ? (
        <p className="mt-1 flex items-center gap-1 text-sm text-subtle">
          <span>{`Plan: ${planName(targets)}`}</span>
          {isToday && (
            <button
              type="button"
              aria-label="Change plan"
              title="Change plan"
              onClick={openPlanPicker}
              className="flex size-9 items-center justify-center rounded-full text-link hover:bg-pressed"
            >
              <ArrowLeftRight aria-hidden="true" className="size-4" />
            </button>
          )}
        </p>
      ) : (
        <button type="button" onClick={openPlanPicker} className={`${linkButton} mt-1 text-sm`}>
          Pick a plan
        </button>
      )}
      {earned && <p className="mt-1 text-sm text-subtle">{earned}</p>}
      <table aria-labelledby="day-totals" className="mt-3 w-full text-sm tabular">
        <thead>
          <tr className="border-b border-line text-left text-xs font-semibold text-muted">
            <th scope="col" className="pb-2 font-semibold">
              Nutrient
            </th>
            <th scope="col" className="pb-2 text-right font-semibold">
              Eaten
            </th>
            <th scope="col" className="pb-2 text-right font-semibold">
              Target
            </th>
          </tr>
        </thead>
        <tbody className="divide-y divide-line">
          {ROWS.filter((row) => !row.onlyWithTarget || targets?.[row.extra!]).map((row) => {
            const extra = row.extra && targets?.[row.extra];
            const target = extra ? rangeText(row.extra!, extra) : row.target && targets ? range(row, targets[row.target]) : "—";
            // A limit judged on foods that left it out may look better than the day was
            const missing = extra && isLimit(row.key) ? (day.totals.unknownCount?.[row.key] ?? 0) : 0;
            return (
              <tr key={row.key}>
                <th scope="row" className="py-2.5 text-left font-semibold">
                  {row.name}
                </th>
                <td className="py-2.5 text-right font-bold">
                  {amount(row, day.totals[row.key] ?? 0)}
                  {missing > 0 && <span className="block text-xs font-normal text-muted">{`${foodsWithout(missing)} data`}</span>}
                </td>
                <td className="py-2.5 text-right text-subtle">{target}</td>
              </tr>
            );
          })}
        </tbody>
      </table>
    </section>
  );
}
