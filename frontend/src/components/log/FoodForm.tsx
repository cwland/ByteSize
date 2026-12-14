import { useEffect, useState, type FormEvent } from "react";
import { Plus, Sparkles, Trash2 } from "lucide-react";
import { api } from "../../api";
import { NUTRIENT_KEYS, type FoodResult, type NutrientKey, type Nutrients, type PhotoDraft, type Serving } from "../../types";
import { Field } from "../ui/Field";
import { Notice, errorMsg, type Msg } from "../ui/Notice";
import { field, label as labelClass, noAutofill, primaryButton, secondaryButton } from "../ui/styles";
import { IconButton } from "../ui/IconButton";

export type FoodDraft = {
  name: string;
  brand: string | null;
  barcode: string | null;
  servings: Serving[];
  nutrients: Nutrients;
  aiFields: string[];
  category?: string;
  imageUrl?: string | null; // the food's photo, shown at the top
  photoId?: string; // a just-uploaded photo (label read by AI): linked to the food on Save
};
// create: a new custom food · edit: one of mine · override: my correction of a database food
export type FoodFormMode = { kind: "create" } | { kind: "edit"; id: number } | { kind: "override"; cacheId: number };

export const NUTRIENT_LABELS: Record<NutrientKey, string> = {
  calories: "Calories",
  protein_g: "Protein (g)",
  fiber_g: "Fiber (g)",
  carbs_g: "Carbs (g)",
  fat_g: "Fat (g)",
  saturated_fat_g: "Saturated fat (g)",
  sugar_g: "Sugar (g)",
  added_sugar_g: "Added sugar (g)",
  sugar_alcohol_g: "Sugar alcohol (g)",
  sodium_mg: "Sodium (mg)",
  potassium_mg: "Potassium (mg)",
  magnesium_mg: "Magnesium (mg)",
  water_ml: "Water (ml)",
};
export const emptyDraft = (over: Partial<FoodDraft> = {}): FoodDraft => ({ name: "", brand: null, barcode: null, servings: [{ label: "1 serving" }], nutrients: {}, aiFields: [], ...over });
// Any food-shaped thing: a found food, an AI estimate or a photo draft (those have no id, kind or foodKind)
export const draftOf = (f: Pick<FoodResult, "name" | "brand" | "barcode" | "servings" | "nutrients" | "aiFields" | "imageUrl"> & { category?: string }): FoodDraft => ({
  name: f.name,
  brand: f.brand,
  barcode: f.barcode,
  servings: f.servings,
  nutrients: f.nutrients,
  aiFields: f.aiFields,
  imageUrl: f.imageUrl,
  ...(f.category ? { category: f.category } : {}),
});

// What a person has in the form so far (nutrients as typed, "" = blank)
export type Typed = { name: string; brand: string; barcode: string; nutrients: Record<string, string> };

// A label read over a half-filled New food: the label's values win, but what the label lacks is kept
// (a typed name, brand, barcode, and nutrients the label doesn't show)
export const mergeTyped = (label: FoodDraft, typed: Typed): FoodDraft => ({
  ...label,
  name: typed.name.trim() || label.name,
  brand: typed.brand.trim() || label.brand,
  barcode: typed.barcode.trim() || label.barcode,
  nutrients: {
    ...Object.fromEntries(Object.entries(typed.nutrients).filter(([, v]) => v !== "").map(([k, v]) => [k, Number(v)])),
    ...label.nutrients,
  },
});

// A label draft from a photo as the food form's draft: AI-estimated values, the photo to link on Save
export const photoDraft = (d: PhotoDraft): FoodDraft => ({
  ...draftOf(d),
  photoId: d.photoId,
});

type ServingRow = { label: string; grams: string; ml: string };
// An estimated volume (approx: 1 g ≈ 1 ml, worked out by the server) is not shown as a measured one,
// so saving the food never turns the guess into a "real" ml
const toRow = (s: Serving): ServingRow => ({ label: s.label, grams: s.grams === undefined ? "" : String(s.grams), ml: s.ml === undefined || s.approx ? "" : String(s.ml) });
const fromRow = (r: ServingRow): Serving => ({ label: r.label.trim(), ...(r.grams ? { grams: Number(r.grams) } : {}), ...(r.ml ? { ml: Number(r.ml) } : {}) });

// Name, brand, barcode, servings and the 12 nutrients (blank = unknown). AI guesses are marked until edited.
// barcodeFill: a barcode found later (a barcode photo added to a label draft) goes into the Barcode field; nothing else changes
export default function FoodForm({
  mode,
  draft,
  fillRef,
  barcodeFill,
  onSaved,
  onTyped,
}: {
  mode: FoodFormMode;
  draft: FoodDraft;
  fillRef?: { kind: "cache" | "user_food"; id: number };
  barcodeFill?: string;
  onSaved: (f: FoodResult) => void;
  onTyped?: (typed: Typed) => void; // New food: what's in the form so far (a label photo keeps what the label lacks)
}) {
  const [name, setName] = useState(draft.name);
  const [brand, setBrand] = useState(draft.brand ?? "");
  const [barcode, setBarcode] = useState(draft.barcode ?? "");
  useEffect(() => {
    if (barcodeFill) setBarcode(barcodeFill);
  }, [barcodeFill]);
  const [servings, setServings] = useState<ServingRow[]>(() => (draft.servings.length ? draft.servings : [{ label: "1 serving" }]).map(toRow));
  const [values, setValues] = useState<Record<string, string>>(() => Object.fromEntries(NUTRIENT_KEYS.map((k) => [k, draft.nutrients[k] === undefined ? "" : String(draft.nutrients[k])])));
  const [ai, setAi] = useState(() => new Set(draft.aiFields));
  const [msg, setMsg] = useState<Msg>(null);
  const [busy, setBusy] = useState(false);
  useEffect(() => {
    onTyped?.({ name, brand, barcode, nutrients: values });
  }, [onTyped, name, brand, barcode, values]);

  const setNutrient = (k: string, v: string) => {
    setValues((s) => ({ ...s, [k]: v }));
    setAi((s) => {
      const next = new Set(s);
      next.delete(k); // checked by a person: no longer a guess
      return next;
    });
  };
  const setServing = (i: number, patch: Partial<ServingRow>) => setServings((rows) => rows.map((r, j) => (j === i ? { ...r, ...patch } : r)));
  const unknowns = NUTRIENT_KEYS.filter((k) => values[k] === "");

  const fillGaps = async () => {
    if (!fillRef) return;
    try {
      const out = await api<{ nutrients: Nutrients; aiFields: string[] }>("POST", "/api/ai/fill-gaps", { food: fillRef });
      setValues((s) => ({ ...s, ...Object.fromEntries(Object.entries(out.nutrients).filter(([k]) => s[k] === "").map(([k, v]) => [k, String(v)])) }));
      setAi((s) => new Set([...s, ...out.aiFields]));
    } catch (e) {
      setMsg(errorMsg(e));
    }
  };

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    const rows = servings.filter((r, i) => i === 0 || r.label.trim());
    if (!name.trim()) return setMsg({ ok: false, text: "Give the food a name" });
    // A blank serving size is saved as "1 serving" by the server (only the name is required, 2026-12-14)
    const nutrients: Nutrients = Object.fromEntries(NUTRIENT_KEYS.filter((k) => values[k] !== "").map((k) => [k, Number(values[k])]));
    const common = { name: name.trim(), brand: brand.trim() || null, servings: rows.map(fromRow), nutrients };
    setBusy(true);
    try {
      let out: { food: FoodResult };
      if (mode.kind === "override") out = await api("POST", "/api/my-foods/override", { cacheId: mode.cacheId, ...common });
      else {
        const body = { ...common, barcode: barcode.trim() || null, aiFields: [...ai].filter((k) => values[k] !== ""), ...(draft.category ? { category: draft.category } : {}), ...(draft.photoId ? { photoId: draft.photoId } : {}) };
        out = mode.kind === "edit" ? await api("PATCH", `/api/my-foods/${mode.id}`, body) : await api("POST", "/api/my-foods", body);
      }
      onSaved(out.food);
    } catch (err) {
      setMsg(errorMsg(err));
      setBusy(false);
    }
  };

  return (
    <form onSubmit={submit} className="flex flex-col gap-3">
      {draft.imageUrl && <img src={draft.imageUrl} alt="Food photo" className="max-h-48 self-start rounded-xl object-contain" />}
      {mode.kind === "override" && <p className="text-sm text-subtle">Saved as your version of this food. Searching or typing its barcode finds yours from now on.</p>}
      {ai.size > 0 && <p className="text-sm text-subtle">Values marked AI estimate are guesses. Check them against the label if you can.</p>}
      <Field label="Name" value={name} onChange={(e) => setName(e.target.value)} />
      <Field label="Brand" value={brand} onChange={(e) => setBrand(e.target.value)} />
      {mode.kind !== "override" && <Field label="Barcode" inputMode="numeric" value={barcode} onChange={(e) => setBarcode(e.target.value)} />}

      <fieldset className="flex flex-col gap-2">
        <legend className="mb-1 text-sm font-semibold">Servings (nutrients are for the first)</legend>
        {servings.map((r, i) => (
          <div key={i} className="grid grid-cols-[1fr_5rem_5rem_auto] items-end gap-2">
            <input {...noAutofill} aria-label={i === 0 ? "Serving size" : `Serving ${i + 1}`} placeholder="1 cup" value={r.label} onChange={(e) => setServing(i, { label: e.target.value })} className={field} />
            <input {...noAutofill} aria-label={i === 0 ? "Grams" : `Serving ${i + 1} grams`} placeholder="g" type="number" step="any" value={r.grams} onChange={(e) => setServing(i, { grams: e.target.value })} className={field} />
            <input {...noAutofill} aria-label={i === 0 ? "Milliliters" : `Serving ${i + 1} ml`} placeholder="ml" type="number" step="any" value={r.ml} onChange={(e) => setServing(i, { ml: e.target.value })} className={field} />
            {i > 0 ? (
              <IconButton label={`Remove serving ${i + 1}`} onClick={() => setServings((rows) => rows.filter((_, j) => j !== i))} className="mb-2 text-subtle hover:text-error">
                <Trash2 className="size-5" />
              </IconButton>
            ) : (
              <span className="w-5" />
            )}
          </div>
        ))}
        <button type="button" onClick={() => setServings((rows) => [...rows, { label: "", grams: "", ml: "" }])} className="inline-flex items-center gap-1 self-start text-sm font-semibold text-link">
          <Plus className="size-4" /> Add a serving
        </button>
      </fieldset>

      <fieldset className="grid grid-cols-2 gap-x-3 gap-y-2">
        <legend className="mb-1 text-sm font-semibold">Nutrition per first serving (blank = unknown)</legend>
        {NUTRIENT_KEYS.map((k) => (
          <label key={k} className={labelClass}>
            <span className="flex items-center gap-1.5">
              {NUTRIENT_LABELS[k]}
              {ai.has(k) && <span className="rounded-full bg-active px-1.5 text-[10px] font-bold text-action">AI estimate</span>}
            </span>
            <input {...noAutofill} aria-label={NUTRIENT_LABELS[k]} type="number" step="any" min="0" value={values[k]} onChange={(e) => setNutrient(k, e.target.value)} className={field} />
          </label>
        ))}
      </fieldset>

      <Notice msg={msg} />
      <div className="flex flex-wrap gap-2">
        <button type="submit" disabled={busy} className={primaryButton}>
          Save food
        </button>
        {fillRef && unknowns.length > 0 && (
          <button type="button" onClick={fillGaps} className={`${secondaryButton} inline-flex items-center gap-1.5`}>
            <Sparkles className="size-4" /> Fill gaps with AI
          </button>
        )}
      </div>
    </form>
  );
}
