import { useState, type FormEvent } from "react";
import { api } from "../../api";
import { useSession } from "../../session";
import type { Body, Range, TargetRanges, Targets } from "../../types";
import { EXTRA_ROWS, guidelineMax, guidelineText, isLimit } from "../../nutrientTargets";
import { flOzToMl, kgToLb, waterUnit, waterValue } from "../../units";
import { Notice, errorMsg, type Msg } from "../ui/Notice";
import { field, linkButton, noAutofill, primaryButton, secondaryButton } from "../ui/styles";

type Draft = Partial<TargetRanges>;

// Sensible starting values for your own targets (calories are left to you and your care team)
export function defaultsFor(body: Body | null): Draft {
  const goalLb = body ? kgToLb(body.goalWeightKg) : null;
  return {
    ...(goalLb ? { protein_g: { min: Math.round(goalLb * 0.7), max: Math.round(goalLb) } } : {}),
    fiber_g: { min: 25, max: 38 },
    water_ml: { min: 1893, max: 3785 },
  };
}

const ROWS: { key: Key; label: string; unit: string }[] = [
  { key: "calories", label: "Calories", unit: "" },
  { key: "protein_g", label: "Protein", unit: "g" },
  { key: "fiber_g", label: "Fiber", unit: "g" },
  { key: "water_ml", label: "Water", unit: "water" },
  ...EXTRA_ROWS,
];
type Key = keyof TargetRanges;

// Min and max for calories, protein, fiber and water, then carbs, fat and the limits (a max only) → PUT /api/targets (the plan becomes "your own")
export default function TargetsEditor({ initial, onSaved, onCancel }: { initial: Draft | null; onSaved: (t: Targets) => void; onCancel?: () => void }) {
  const { user } = useSession();
  const shown = (key: Key, v: number | undefined) =>
    v === undefined ? "" : String(key === "water_ml" ? waterValue(v, user.units) : Math.round(v));
  const [values, setValues] = useState(() =>
    Object.fromEntries(ROWS.flatMap((r) => [[`${r.key}.min`, shown(r.key, initial?.[r.key]?.min)], [`${r.key}.max`, shown(r.key, initial?.[r.key]?.max)]])),
  );
  const set = (id: string, v: string) => setValues((all) => ({ ...all, [id]: v }));
  const caloriesMax = Number(values["calories.max"]);
  const [msg, setMsg] = useState<Msg>(null);
  const [busy, setBusy] = useState(false);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    const out: Record<string, Range> = {};
    for (const r of ROWS) {
      const extra = EXTRA_ROWS.some((x) => x.key === r.key);
      const [low, high] = [isLimit(r.key) ? "0" : values[`${r.key}.min`], values[`${r.key}.max`]];
      if (extra && !high && (isLimit(r.key) || !low)) continue; // left blank: the server works it out
      const [min, max] = [Number(low), Number(high)];
      if (isLimit(r.key) && !(max >= 0)) return setMsg({ ok: false, text: `Enter a max for ${r.label.toLowerCase()}` });
      if (!low || !high || !(extra ? min >= 0 && max >= 0 : min > 0 && max > 0)) return setMsg({ ok: false, text: `Enter a min and max for ${r.label.toLowerCase()}` });
      if (min > max) return setMsg({ ok: false, text: `${r.label} min is above its max` });
      const toMl = (v: number) => Math.round(user.units === "metric" ? v : flOzToMl(v));
      out[r.key] = r.key === "water_ml" ? { min: toMl(min), max: toMl(max) } : { min, max };
    }
    setBusy(true);
    try {
      const res = await api<{ targets: Targets }>("PUT", "/api/targets", out);
      onSaved(res.targets);
    } catch (err) {
      setMsg(errorMsg(err));
      setBusy(false);
    }
  };

  return (
    <form onSubmit={submit} className="flex flex-col gap-3 rounded-2xl bg-container p-5">
      <h2 className="text-xl font-bold">Your targets</h2>
      {ROWS.map((r) => {
        const unit = r.unit === "water" ? waterUnit(user.units) : r.unit;
        const limit = isLimit(r.key) ? r.key : null;
        const guideline = limit && guidelineMax(limit, caloriesMax);
        return (
          <fieldset key={r.key} className="grid grid-cols-[6rem_1fr_1fr] items-end gap-2">
            <legend className="sr-only">{r.label}</legend>
            <span className="pb-3 font-semibold">{r.label}</span>
            {limit && <span className="pb-3 text-right text-sm text-muted">under</span>}
            {(limit ? (["max"] as const) : (["min", "max"] as const)).map((end) => {
              const label = `${r.label} ${end}${unit ? ` (${unit})` : ""}`;
              return (
                <label key={end} className="text-xs text-muted">
                  {end}
                  <input
                    {...noAutofill}
                    aria-label={label}
                    type="number"
                    inputMode="numeric"
                    value={values[`${r.key}.${end}`]}
                    onChange={(e) => set(`${r.key}.${end}`, e.target.value)}
                    className={field}
                  />
                </label>
              );
            })}
            {limit && (
              <p className="col-span-3 flex flex-wrap items-baseline justify-between gap-x-3 text-xs text-muted">
                {guidelineText(limit, caloriesMax)}
                {guideline !== null && (
                  <button type="button" aria-label={`Use guideline for ${r.label.toLowerCase()}`} onClick={() => set(`${limit}.max`, String(guideline))} className={linkButton}>
                    Use guideline
                  </button>
                )}
              </p>
            )}
          </fieldset>
        );
      })}
      <p className="text-xs text-muted">Leave carbs, fat or a limit blank and ByteSize works it out from your calories and protein.</p>
      <Notice msg={msg} />
      <div className="mt-2 flex gap-3">
        <button type="submit" disabled={busy} className={primaryButton}>
          Save targets
        </button>
        {onCancel && (
          <button type="button" onClick={onCancel} className={secondaryButton}>
            Cancel
          </button>
        )}
      </div>
    </form>
  );
}
