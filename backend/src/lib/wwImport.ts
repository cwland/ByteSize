// Food log history from a Weight Watchers export: the raw my-day and food API responses, as saved by the
// person's own extraction (exportInfo, days[day].today.trackedFoods, foods[id].data.portions). Each WW entry
// becomes one log entry that keeps its own copy of the food (source "import", no food behind it), so no
// foods are added to My Foods and nothing shows up in Recents. Never touches weigh-ins.
import { and, eq, gte, inArray, lte, ne, sql } from "drizzle-orm";
import { logEntries, users, type ServingJson } from "../db/schema.js";
import type { Db } from "../db/index.js";
import type { Meal } from "./days.js";
import { iconFor } from "./foodIcons.js";
import { amountFactor, scaleNutrients, type Nutrients, type Unit } from "./nutrients.js";
import { normalizeUsername } from "./users.js";

// ---------- the export (only what is read) ----------

type WwPortion = { _id: string; name: string; size: number; weight?: number | null; weightType?: string | null; nutrition?: Record<string, unknown> };
type WwEntry = { entryId: string; _id: string; trackedDate: string; timeOfDay: string; eventAt?: string; portionId: string; quantity: number; name: string };
export type WwExport = {
  exportInfo?: { range?: string[] };
  days: Record<string, { today: { trackedFoods?: Record<string, WwEntry[]> | null } }>;
  foods: Record<string, { data: { name: string; _sectionName?: string | null; portions?: WwPortion[] } }>;
};

const MEAL_OF: Record<string, Meal> = { morning: "breakfast", midday: "lunch", evening: "dinner", anytime: "snacks" };
// WW nutrition key → ByteSize key; WW's others (carbsWithoutFiber, salt, alcohol, erythritol, points) are dropped
const NUTRIENT_OF: Record<string, keyof Nutrients> = {
  calories: "calories",
  protein: "protein_g",
  fiber: "fiber_g",
  carbs: "carbs_g",
  fat: "fat_g",
  saturatedFat: "saturated_fat_g",
  sugar: "sugar_g",
  addedSugar: "added_sugar_g",
  sugarAlcohol: "sugar_alcohol_g",
  sodium: "sodium_mg",
};
const G_PER_OZ = 28.349523125;
const ML_PER_FL_OZ = 29.5735295625;
// A WW portion named for a unit is logged in that unit ("50 g", not "50 × 1 gm"), its serving weighed by the
// unit itself (WW rounds 5 oz to 140 g; 141.75 keeps every amount's nutrients the same as WW's)
const UNIT_PORTIONS: Record<string, { unit: Unit; label: string; serving: (size: number) => { grams: number } | { ml: number } }> = {
  gm: { unit: "g", label: "g", serving: (n) => ({ grams: n }) },
  g: { unit: "g", label: "g", serving: (n) => ({ grams: n }) },
  oz: { unit: "oz", label: "oz", serving: (n) => ({ grams: Math.round(n * G_PER_OZ * 100) / 100 }) },
  ml: { unit: "ml", label: "ml", serving: (n) => ({ ml: n }) },
  "fl oz": { unit: "fl_oz", label: "fl oz", serving: (n) => ({ ml: Math.round(n * ML_PER_FL_OZ * 100) / 100 }) },
};

export type ImportEntry = {
  day: string;
  meal: Meal;
  name: string;
  brand: string | null;
  servings: ServingJson[];
  servingIndex: 0;
  unit: Unit;
  quantity: number;
  fraction: 1;
  perServing: Nutrients;
  nutrients: Nutrients;
  loggedAt: Date;
};

function perServingOf(nutrition: Record<string, unknown> = {}): Nutrients {
  const out: Nutrients = {};
  for (const [ww, key] of Object.entries(NUTRIENT_OF)) {
    const v = nutrition[ww];
    if (typeof v === "number" && Number.isFinite(v) && v >= 0) out[key] = v;
  }
  return out;
}

function servingOf(p: WwPortion): ServingJson {
  const label = `${p.size} ${p.name}`;
  const w = typeof p.weight === "number" && p.weight > 0 ? p.weight : null;
  if (w === null) return { label };
  if (p.weightType === "g" || p.weightType === "gm") return { label, grams: w };
  if (p.weightType === "ml") return { label, ml: w };
  if (p.weightType === "oz") return { label, grams: Math.round(w * G_PER_OZ * 100) / 100 };
  return { label }; // "serving": no weight to go on
}

/** The export's entries for the days from..to (inclusive), as ByteSize entries; a broken entry is an error naming it. */
export function convertWwExport(x: WwExport, range: { from?: string; to?: string } = {}): { entries: ImportEntry[]; days: number } {
  const entries: ImportEntry[] = [];
  const days = new Set<string>();
  for (const day of Object.keys(x.days).sort()) {
    if ((range.from && day < range.from) || (range.to && day > range.to)) continue;
    for (const [when, list] of Object.entries(x.days[day].today.trackedFoods ?? {})) {
      for (const e of list ?? []) {
        const meal = MEAL_OF[when] ?? MEAL_OF[e.timeOfDay];
        const food = x.foods[e._id]?.data;
        const portion = food?.portions?.find((p) => p._id === e.portionId);
        if (!meal || !food || !portion || !(portion.size > 0) || !(e.quantity > 0)) {
          throw new Error(`Can't read "${e.name}" on ${day} (${when}): its food, portion or amount is missing from the export`);
        }
        const perServing = perServingOf(portion.nutrition);
        const byUnit = UNIT_PORTIONS[portion.name.trim().toLowerCase()];
        const servings: ServingJson[] = byUnit ? [{ label: `${portion.size} ${byUnit.label}`, ...byUnit.serving(portion.size) }] : [servingOf(portion)];
        const unit: Unit = byUnit ? byUnit.unit : "serving";
        const quantity = byUnit ? e.quantity : e.quantity / portion.size;
        entries.push({
          day: e.trackedDate || day,
          meal,
          name: e.name,
          brand: food._sectionName?.trim() || null,
          servings,
          servingIndex: 0,
          unit,
          quantity,
          fraction: 1,
          perServing,
          nutrients: scaleNutrients(perServing, amountFactor(servings, 0, unit, quantity)),
          loggedAt: e.eventAt ? new Date(e.eventAt) : new Date(`${day}T12:00:00Z`),
        });
        days.add(e.trackedDate || day);
      }
    }
  }
  return { entries, days: days.size };
}

// ---------- the command's arguments ----------

export const USAGE = "Usage: npm run import-ww -- --file <export.json> --user <username> [--from YYYY-MM-DD] [--to YYYY-MM-DD] [--dry-run] [--replace]";
export type WwArgs = { file: string; username: string; from?: string; to?: string; replace: boolean; dryRun: boolean };

export function parseWwArgs(args: string[]): WwArgs {
  let file: string | undefined;
  let username: string | undefined;
  const out = { from: undefined as string | undefined, to: undefined as string | undefined, replace: false, dryRun: false };
  for (let i = 0; i < args.length; i++) {
    const eq = args[i].startsWith("--") ? args[i].indexOf("=") : -1;
    const [flag, inline] = eq > 0 ? [args[i].slice(0, eq), args[i].slice(eq + 1)] : [args[i], undefined];
    const value = () => {
      const v = inline ?? args[++i];
      if (v === undefined || v === "") throw new Error(USAGE);
      return v;
    };
    const day = () => {
      const v = value();
      if (!/^\d{4}-\d{2}-\d{2}$/.test(v)) throw new Error(`${flag} must be a date like YYYY-MM-DD`);
      return v;
    };
    if (flag === "--file") file = value();
    else if (flag === "--user") username = value();
    else if (flag === "--from") out.from = day();
    else if (flag === "--to") out.to = day();
    else if (flag === "--replace" && inline === undefined) out.replace = true;
    else if (flag === "--dry-run" && inline === undefined) out.dryRun = true;
    else throw new Error(USAGE);
  }
  if (!file) throw new Error(`--file is required. ${USAGE}`);
  if (!username) throw new Error(`--user is required. ${USAGE}`);
  return { file, username, ...out };
}

// ---------- writing it ----------

export const IMPORT_SOURCE = "import";
const CHUNK = 500;

export type WwResult = { username: string; days: number; from: string | null; to: string | null; wouldWrite: number; written: number; removed: number; calories: number };

/** Adds the export's entries (from..to) to one account in one transaction; dryRun checks everything and writes nothing. */
export async function importWw(db: Db, x: WwExport, o: { username: string; from?: string; to?: string; replace: boolean; dryRun: boolean }): Promise<WwResult> {
  const { entries, days } = convertWwExport(x, o);
  const [user] = await db.select({ id: users.id, username: users.username }).from(users).where(eq(users.username, normalizeUsername(o.username)));
  if (!user) throw new Error(`No account named "${o.username}"`);
  const dayList = [...new Set(entries.map((e) => e.day))].sort();
  const from = dayList[0] ?? null;
  const to = dayList[dayList.length - 1] ?? null;
  const calories = Math.round(entries.reduce((s, e) => s + (e.nutrients.calories ?? 0), 0));

  return db.transaction(async (tx) => {
    let removed = 0;
    if (dayList.length) {
      const inRange = and(eq(logEntries.userId, user.id), gte(logEntries.day, from!), lte(logEntries.day, to!));
      const [{ n: imported }] = await tx.select({ n: sql<number>`count(*)::int` }).from(logEntries).where(and(inRange, eq(logEntries.source, IMPORT_SOURCE)));
      if (imported && !o.replace) throw new Error(`${user.username} already has ${imported} imported entries between ${from} and ${to}; run again with --replace to swap them`);
      const own = await tx
        .selectDistinct({ day: logEntries.day })
        .from(logEntries)
        .where(and(eq(logEntries.userId, user.id), inArray(logEntries.day, dayList), ne(logEntries.source, IMPORT_SOURCE), ne(logEntries.source, "water")));
      if (own.length) throw new Error(`${user.username} already logged food in ByteSize on ${own.map((r) => r.day).sort().join(", ")}; choose --from/--to to leave those days out`);
      if (o.dryRun) return { username: user.username, days, from, to, wouldWrite: entries.length, written: 0, removed: imported, calories };
      if (imported) removed = (await tx.delete(logEntries).where(and(inRange, eq(logEntries.source, IMPORT_SOURCE))).returning({ id: logEntries.id })).length;
    }
    const rows = entries.map((e) => ({
      userId: user.id,
      day: e.day,
      meal: e.meal,
      name: e.name,
      brand: e.brand,
      icon: iconFor(null, e.name),
      source: IMPORT_SOURCE,
      sourceRef: null,
      servingIndex: e.servingIndex,
      unit: e.unit,
      quantity: e.quantity,
      fraction: e.fraction,
      perServing: e.perServing,
      servings: e.servings,
      nutrients: e.nutrients,
      aiEstimated: false,
      createdAt: e.loggedAt,
      updatedAt: e.loggedAt,
    }));
    for (let i = 0; i < rows.length; i += CHUNK) await tx.insert(logEntries).values(rows.slice(i, i + CHUNK));
    return { username: user.username, days, from, to, wouldWrite: entries.length, written: rows.length, removed, calories };
  });
}
