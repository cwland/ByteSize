import { announceCombined, type Combined } from "../../combined";
import { useEffect, useRef, useState, type ReactNode } from "react";
import {
  CalendarDays,
  Camera,
  ChevronDown,
  ImageUp,
  Plus,
  ScanBarcode,
  Sparkles,
  Utensils,
} from "lucide-react";
import { ApiError, api } from "../../api";
import { formatAmount } from "../../amounts";
import { byName, canStar, useFavorites, type Favorite } from "../../favorites";
import { notifyDayChanged } from "../../day";
import { MEALS, MEAL_NAMES } from "../../meals";
import { addDays, dayLabel, todayIn } from "../../selectedDay";
import { useSession } from "../../session";
import type {
  CuluryLink,
  CuluryRecipe,
  Day,
  FoodResult,
  Item,
  LogEntry,
  Meal,
  MyFood,
  Nutrients,
  PhotoDraft,
  PhotoMode,
  Portion,
  RecentFood,
  RestaurantStatus,
  SearchResult,
  SourceError,
} from "../../types";
import FoodForm, {
  draftOf,
  emptyDraft,
  photoDraft,
  type FoodDraft,
  type FoodFormMode,
} from "./FoodForm";
import FoodDetail, { nutrientsFor, startingPortion } from "./FoodDetail";
import FoodRow, { tagOf, useQuickAdd, type QuickAdd } from "./FoodRow";
import { SavedCopyNote } from "./SavedCopy";
import { TrackMeal } from "../myfoods/QuickMealEditor";
import Pills from "./Pills";
import {
  NothingFrom,
  SourcePills,
  pillClass,
  useSourceChoice,
  viewOf,
} from "./SourcePills";
import { itemFromFood, itemFromView, type EditItem } from "../myfoods/items";
import MealPlanView from "./MealPlanView";
import CuluryTrack from "./CuluryTrack";
import { addLabel, notifyAdded, retractAdded } from "../../added";
import RestaurantsView, { newRestaurantsMemo } from "./RestaurantsView";
import PhotoPicker, {
  MAX_NOTE,
  MAX_PHOTOS,
  analyzePhotos,
  usePhotoInput,
} from "./PhotoPicker";
import FoodPic from "./FoodPic";
import {
  AiWorking,
  useEstimate,
  worthAsking,
  type Estimate,
  type EstimateItem,
  type ItemsEstimate,
} from "./useEstimate";
import DescribeResult from "./DescribeResult";
import { Notice, errorMsg, type Msg } from "../ui/Notice";
import { Sheet } from "../ui/Sheet";
import {
  field,
  noAutofill,
  primaryButton,
  secondaryButton,
} from "../ui/styles";

// choices: the sources disagree on what the barcode is (2026-11-22): the different products, the likeliest first
type Found =
  | ({ kind: "search" } & SearchResult)
  | {
      kind: "barcode";
      code: string;
      food: FoodResult | null;
      errors?: SourceError[];
      choices?: FoodResult[];
    };
type View =
  | { k: "search" }
  // guess: the AI's estimate when it assumed what was meant ("Did you mean Cheerios?"), waiting for Yes or No
  | { k: "describe"; from?: "restaurants"; guess?: Estimate }
  // several foods (or one at another amount): One meal or Separate items
  | { k: "described"; result: ItemsEstimate }
  | { k: "photo"; files: File[]; mode: PhotoMode }
  // photos: the photo(s) a label draft was read from, so a barcode photo can still be added
  // barcodeFill: the barcode a barcode photo added to that draft found, merged into the form as it stands
  // from: where Back goes (a restaurant item's Track food and Edit food go back to Restaurants)
  | {
      k: "form";
      mode: FoodFormMode;
      draft: FoodDraft;
      fillRef?: { kind: "cache" | "user_food"; id: number };
      photos?: File[];
      barcodeFill?: string;
      from?: "restaurants";
      reads?: number; // Read it again: each new reading starts the form afresh
    }
  | { k: "detail"; food: FoodResult; initial: Portion; from?: "restaurants" }
  | { k: "restaurants" }
  | { k: "meal"; food: FoodResult } // a quick meal: adjust its foods, then Track
  | { k: "plan" } // RecipeHub's meal plan
  | {
      k: "culury";
      recipe: CuluryRecipe;
      from: CuluryFrom;
      initial: Portion;
      stale?: boolean;
    }; // a RecipeHub recipe, read live
type CuluryFrom = "plan" | "search" | "recent";
const ONE_SERVING: Portion = {
  servingIndex: 0,
  unit: "serving",
  quantity: 1,
  fraction: 1,
};

// Digits, spaces and dashes only: someone typing a barcode. Lookup only at a barcode's length.
const barcodeLike = (q: string) => /^[\d\s-]+$/.test(q);
const barcodeDigits = (q: string) => {
  const d = q.replace(/\D/g, "");
  return [8, 12, 13, 14].includes(d.length) ? d : null;
};

const amountOf = (servings: FoodResult["servings"], p: Portion) =>
  formatAmount(servings, p.servingIndex, p.unit, p.quantity, p.fraction);

// "Same as yesterday?": yesterday's entries of this meal, each with its own +; Add all copies them all
function SameAsYesterday({
  meal,
  children,
  onAddAll,
}: {
  meal: Meal;
  children: ReactNode;
  onAddAll: QuickAdd;
}) {
  const quick = useQuickAdd(onAddAll);
  return (
    <section aria-labelledby="same-as-yesterday" className="mt-4">
      <div className="flex items-center justify-between gap-2 px-1">
        <h3
          id="same-as-yesterday"
          className="text-xs font-bold tracking-wide text-muted uppercase"
        >
          Same as yesterday?
        </h3>
        <button
          type="button"
          aria-label={`Add all of yesterday's ${MEAL_NAMES[meal]}`}
          onClick={quick.run}
          className="rounded-full px-2 py-1 text-sm font-semibold text-link hover:bg-pressed"
        >
          {quick.added ? "Added" : "Add all"}
        </button>
      </div>
      <ul className="mt-1 flex flex-col gap-2">{children}</ul>
      {quick.error && (
        <p
          role="alert"
          className="mt-2 rounded-xl bg-error-subtle px-3 py-1.5 text-sm text-error"
        >
          {quick.error}
        </p>
      )}
    </section>
  );
}

// What shows before a search: Recents (Same as yesterday, Recently tracked), Favorites, Quick meals, and (CR-2,
// 2026-12-15, as on the iPhone) Recipes and My Foods: the foods you made, not corrections
type Tab = "recents" | "favorites" | "meals" | "recipes" | "mine";
const TABS: { value: Tab; label: string }[] = [
  { value: "recents", label: "Recents" },
  { value: "favorites", label: "Favorites" },
  { value: "meals", label: "Quick meals" },
  { value: "recipes", label: "Recipes" },
  { value: "mine", label: "My Foods" },
];
// Each list tab's own list from My Foods, asked for when it opens
const TAB_KIND: Partial<Record<Tab, string>> = { meals: "meals", recipes: "recipes", mine: "foods" };
const TAB_EMPTY: Partial<Record<Tab, string>> = {
  meals: "No quick meals yet. Make one in My Foods.",
  recipes: "No recipes yet. Make one in My Foods.",
  mine: "No foods yet. Make one in My Foods.",
};

// Add ingredient (CR-3, 2026-12-15): Add food for a recipe or quick meal being edited. What's picked goes in after
// Choose an amount instead of being logged: no meal, no + or Add all; a quick meal puts in its foods; Describe's
// foods are saved as yours first (an ingredient must be a food).
export type Ingredient = {
  title: string;
  allowed: (f: FoodResult) => boolean; // the editor's rule (no quick meal, not the recipe itself)
  onAdd: (items: EditItem[]) => void;
};

function FoodSection({
  id,
  title,
  children,
}: {
  id: string;
  title: string;
  children: ReactNode;
}) {
  return (
    <section aria-labelledby={id} className="mt-4">
      <h3
        id={id}
        className="px-1 text-xs font-bold tracking-wide text-muted uppercase"
      >
        {title}
      </h3>
      <ul className="mt-2 flex flex-col gap-2">{children}</ul>
    </section>
  );
}

// The title: the meal as a dropdown (changes where food goes), the day under it
function MealTitle({
  meal,
  day,
  onPick,
}: {
  meal: Meal;
  day: string;
  onPick: (m: Meal) => void;
}) {
  const { user } = useSession();
  const [open, setOpen] = useState(false);
  const short = new Date(`${day}T00:00:00Z`).toLocaleDateString("en-US", {
    timeZone: "UTC",
    month: "short",
    day: "numeric",
  });
  const when =
    day === todayIn(user.timezone) ? `Today, ${short}` : dayLabel(day);
  const choose = (m: Meal) => {
    onPick(m);
    setOpen(false);
  };
  return (
    <div className="relative text-center">
      <h2 className="text-xl font-bold">
        <button
          type="button"
          aria-haspopup="listbox"
          aria-expanded={open}
          onClick={() => setOpen((o) => !o)}
          className="inline-flex items-center gap-1 rounded-full px-2 hover:bg-pressed"
        >
          {MEAL_NAMES[meal]}
          <ChevronDown aria-hidden="true" className="size-5" />
        </button>
      </h2>
      <p className="text-sm text-subtle">{when}</p>
      {open && (
        <ul
          role="listbox"
          aria-label="Meal"
          className="absolute top-full left-1/2 z-10 mt-1 w-56 -translate-x-1/2 rounded-2xl border border-line bg-container p-1 text-left shadow-lg"
        >
          {MEALS.map((m) => (
            <li
              key={m}
              role="option"
              aria-selected={m === meal}
              tabIndex={0}
              onClick={() => choose(m)}
              onKeyDown={(e) =>
                (e.key === "Enter" || e.key === " ") &&
                (e.preventDefault(), choose(m))
              }
              className={`cursor-pointer rounded-xl px-3 py-2 font-semibold hover:bg-pressed ${m === meal ? "text-link" : ""}`}
            >
              {MEAL_NAMES[m]}
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

// A heading that takes focus when it appears ("Did you mean …?"), so screen readers read the question
function FocusedHeading({ children }: { children: ReactNode }) {
  const ref = useRef<HTMLHeadingElement>(null);
  useEffect(() => ref.current?.focus(), []);
  return (
    <h3 ref={ref} tabIndex={-1} className="text-lg font-bold outline-none">
      {children}
    </h3>
  );
}


// "Not right? Tell the AI what it is" under a label read from a photo (2026-12-01): the same photos are read again
// (mode label) with the person's note, and the form takes the new reading
function ReadLabelAgain({ files, onDraft }: { files: File[]; onDraft: (d: PhotoDraft) => void }) {
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<Msg>(null);
  const again = async () => {
    setBusy(true);
    setMsg(null);
    try {
      const r = await analyzePhotos(files, "label", note);
      if (r.draft) onDraft(r.draft);
      else setMsg({ ok: false, text: r.errors[0]?.message ?? "The AI couldn't read the label that time" });
    } catch (e) {
      setMsg(errorMsg(e));
    } finally {
      setBusy(false);
    }
  };
  return (
    <div className="mb-3 flex flex-col gap-2 rounded-2xl bg-pressed px-3 py-2 text-sm">
      <label className="flex flex-col gap-1 font-semibold text-subtle">
        Not right? Tell the AI what it is
        <textarea
          value={note}
          maxLength={MAX_NOTE}
          rows={2}
          onChange={(e) => setNote(e.target.value)}
          placeholder="Like “use the per 1 bar column”"
          className={`${field} resize-none font-normal`}
        />
      </label>
      <button type="button" disabled={busy || !note.trim()} onClick={again} className={`${secondaryButton} self-start`}>
        {busy ? "Reading…" : "Read it again"}
      </button>
      <Notice msg={msg} />
    </div>
  );
}

// "Add a barcode photo" over a label draft that has no barcode: the barcode photo is sent alone (mode
// barcode) and only the barcode it finds goes into the form, so the person's edits to the draft stay
function AddBarcodePhoto({ onBarcode }: { onBarcode: (code: string) => void }) {
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<Msg>(null);
  const photo = usePhotoInput(async (f) => {
    setBusy(true);
    setMsg(null);
    try {
      const r = await analyzePhotos([f], "barcode");
      if (r.barcode) onBarcode(r.barcode);
      else setMsg({ ok: false, text: "No barcode found in that photo" });
    } catch (e) {
      setMsg(errorMsg(e));
    } finally {
      setBusy(false);
    }
  });
  return (
    <div className="mb-3 flex flex-col gap-2 rounded-2xl bg-pressed px-3 py-2 text-sm">
      <div className="flex flex-wrap items-center gap-2">
        {photo.input}
        <span className="flex-1 text-subtle">
          Has a barcode? Add its photo so scanning finds this food next time.
        </span>
        <button
          type="button"
          disabled={busy}
          onClick={photo.open}
          className="rounded-full px-2 py-1 font-semibold text-link hover:bg-strong"
        >
          {busy ? "Reading your photo…" : "Add a barcode photo"}
        </button>
      </div>
      <Notice msg={msg} />
    </div>
  );
}

// One sheet for finding a food (same as yesterday, recently tracked for this meal, search, barcode,
// photo, describe it, create) and tracking it. Quick add (+) logs as shown and keeps the sheet open.
// photo: a photo already chosen (Dashboard's Photo button) opens straight on the photo step with it.
// bank: the weekly workout bank's balance when the day is on it (§40b: Track food offers Treat), else none
export default function AddFoodSheet({
  day,
  meal: initialMeal,
  photo,
  onClose,
  bank = null,
  ingredient,
}: {
  day: string;
  meal: Meal;
  photo?: File;
  onClose: () => void;
  bank?: number | null;
  ingredient?: Ingredient;
}) {
  const { user } = useSession();
  const units = user?.units ?? "imperial";
  const sources = useSourceChoice(user.id);
  const [meal, setMeal] = useState<Meal>(initialMeal);
  const [view, setView] = useState<View>(() =>
    photo ? { k: "photo", files: [photo], mode: "auto" } : { k: "search" },
  );
  const [query, setQuery] = useState("");
  const [barcodeOpen, setBarcodeOpen] = useState(false);
  const [code, setCode] = useState("");
  const codeRef = useRef<HTMLInputElement>(null);
  const [found, setFound] = useState<Found | null>(null);
  const [recent, setRecent] = useState<RecentFood[]>([]);
  const [yesterday, setYesterday] = useState<LogEntry[]>([]);
  // The foods behind yesterday's entries, so a row can be opened or starred
  const [yesterdayFoods, setYesterdayFoods] = useState<RecentFood[]>([]);
  const [tab, setTab] = useState<Tab>("recents");
  // quick meals, recipes, the foods you made: each asked for when its tab opens
  const [lists, setLists] = useState<Partial<Record<Tab, FoodResult[]>>>({});
  const [describe, setDescribe] = useState("");
  const [msg, setMsg] = useState<Msg>(null);
  const favorites = useFavorites((e) => setMsg(errorMsg(e)));
  const [attempt, setAttempt] = useState(0); // "Try again" re-runs the lookup
  const [culury, setCulury] = useState(false); // on and linked: the Meal plan button shows
  const [opening, setOpening] = useState<number | null>(null); // the RecipeHub recipe a row is opening
  const viewSeq = useRef(0); // bumps on every view change, so a late RecipeHub answer can tell it's stale
  useEffect(() => void viewSeq.current++, [view]);

  useEffect(() => {
    api<CuluryLink>("GET", "/api/settings/culury").then(
      (l) => setCulury(l.enabled && !!l.url && l.hasKey),
      () => {},
    );
  }, []);

  const [restaurants, setRestaurants] = useState<RestaurantStatus | null>(null);
  const restaurantsMemo = useRef(newRestaurantsMemo());

  useEffect(
    () =>
      void api<RestaurantStatus>("GET", "/api/restaurants/status").then(
        setRestaurants,
        () => {},
      ),
    [],
  );

  useEffect(() => {
    let live = true;
    setRecent([]);
    api<{ foods: RecentFood[] }>("GET", `/api/foods/recent?meal=${meal}`).then(
      (r) => live && setRecent(r.foods),
      () => {},
    );
    return () => void (live = false);
  }, [meal]);

  useEffect(() => {
    let live = true;
    api<Day>("GET", `/api/day/${addDays(day, -1)}`).then(
      (d) => live && setYesterday(d.entries),
      () => {},
    );
    return () => void (live = false);
  }, [day]);

  useEffect(() => {
    let live = true;
    setYesterdayFoods([]);
    api<{ foods: RecentFood[] }>(
      "GET",
      `/api/foods/same-as-yesterday?day=${day}&meal=${meal}`,
    ).then(
      (r) => live && setYesterdayFoods(r.foods),
      () => {},
    );
    return () => void (live = false);
  }, [day, meal]);

  useEffect(() => {
    const kind = TAB_KIND[tab];
    if (!kind) return;
    let live = true;
    api<{ foods: FoodResult[] }>("GET", `/api/my-foods?kind=${kind}&sort=az`).then(
      (r) => live && setLists((l) => ({ ...l, [tab]: tab === "mine" ? r.foods.filter((f) => f.foodKind === "custom") : r.foods })),
      (e) => live && setMsg(errorMsg(e)),
    );
    return () => void (live = false);
  }, [tab]);

  useEffect(() => {
    if (barcodeOpen) codeRef.current?.focus();
  }, [barcodeOpen]);

  // Debounced (250 ms) search or barcode lookup
  const lookup = barcodeOpen && code.trim() ? code : query;
  useEffect(() => {
    const q = lookup.trim();
    const code = barcodeLike(q) ? barcodeDigits(q) : null;
    if (barcodeLike(q) ? !code : q.length < 2) return setFound(null);
    let live = true;
    const t = setTimeout(async () => {
      try {
        const out: Found = code
          ? {
              kind: "barcode",
              ...(await api<{
                code: string;
                food: FoodResult | null;
                errors?: SourceError[];
                choices?: FoodResult[];
              }>("GET", `/api/foods/barcode/${code}`)),
            }
          : {
              kind: "search",
              ...(await api<SearchResult>(
                "GET",
                `/api/foods/search?q=${encodeURIComponent(q)}`,
              )),
            };
        if (live) {
          setFound(out);
          setMsg(null);
        }
      } catch (e) {
        if (live) setMsg(errorMsg(e));
      }
    }, 250);
    return () => {
      live = false;
      clearTimeout(t);
    };
  }, [lookup, attempt]);

  // The portion a food starts at: the last one used for this meal, else its own serving (a recipe: 1 serving)
  const startPortion = (food: FoodResult) =>
    recent.find((r) => r.kind === food.kind && r.id === food.id)?.last ??
    startingPortion(food, units);
  // A RecipeHub recipe is read live: from Recently tracked at its last portion, and when RecipeHub can't answer
  // (anything but "not found") from the saved copy; from the plan or search at 1 serving. An answer that
  // arrives after the person moved to another view is dropped.
  const openCulury = async (
    id: number,
    from: CuluryFrom,
    saved?: RecentFood,
  ) => {
    const seq = viewSeq.current;
    const initial = saved?.last ?? ONE_SERVING;
    let next: View;
    try {
      next = {
        k: "culury",
        recipe: await api<CuluryRecipe>("GET", `/api/culury/recipes/${id}`),
        from,
        initial,
      };
    } catch (e) {
      if (!saved || (e instanceof ApiError && e.status === 404)) {
        if (seq === viewSeq.current) throw e;
        return;
      }
      const { last: _last, ...food } = saved;
      next = {
        k: "culury",
        recipe: { food, hasNutrition: true, outdated: false },
        from,
        initial,
        stale: true,
      };
    }
    if (seq === viewSeq.current) setView(next);
  };
  const openRow = async (food: FoodResult, saved?: RecentFood) => {
    setOpening(food.id);
    try {
      await openCulury(food.id, saved ? "recent" : "search", saved);
    } finally {
      setOpening(null);
    }
  };
  // Add ingredient: a database food or one of yours the editor allows, or a quick meal (its foods go in)
  const canUse = (f: FoodResult) =>
    !ingredient || ((f.kind === "cache" || f.kind === "user_food") && (f.foodKind === "quick_meal" || ingredient.allowed(f)));
  const putIn = (items: EditItem[]) => {
    ingredient!.onAdd(items);
    onClose();
  };
  // A quick meal into a recipe: its foods, at the amounts saved in it (a food that's gone is left out)
  const addMealFoods = async (food: FoodResult) => {
    try {
      const { food: meal } = await api<{ food: MyFood }>("GET", `/api/my-foods/${food.id}`);
      const items = (meal.items ?? []).filter((i) => i.available && i.foodKind !== "quick_meal").map(itemFromView);
      if (!items.length) return setMsg({ ok: false, text: `${food.name} has no foods that can go in` });
      putIn(items);
    } catch (e) {
      setMsg(errorMsg(e));
    }
  };
  // Describe's checked foods into a recipe: each saved as yours (its numbers marked the AI's), then in at its amount.
  // A failure keeps what was already saved and says why.
  const addDescribed = async (lines: EstimateItem[]) => {
    const items: EditItem[] = [];
    try {
      for (const l of lines) {
        const { food } = await api<{ food: FoodResult }>("POST", "/api/my-foods", {
          name: l.food.name,
          brand: l.food.brand,
          barcode: null,
          servings: l.food.servings,
          nutrients: l.food.nutrients,
          aiFields: Object.keys(l.food.nutrients),
          ...(l.food.category ? { category: l.food.category } : {}),
        });
        items.push(itemFromFood(food, { servingIndex: l.servingIndex, unit: "serving", quantity: l.quantity, fraction: 1 }));
      }
    } catch (e) {
      if (items.length) ingredient!.onAdd(items);
      throw e;
    }
    putIn(items);
  };
  const pick = (
    food: FoodResult,
    initial = startPortion(food),
    from?: "restaurants",
  ) => {
    if (ingredient && !canUse(food)) return setMsg({ ok: false, text: `${food.name} can't go in a recipe` });
    if (ingredient && food.foodKind === "quick_meal") return void addMealFoods(food);
    if (food.kind === "culury")
      return void openRow(food).catch((e) => setMsg(errorMsg(e)));
    // A FatSecret search summary: the whole food (fiber, the serving's weight…) is fetched once before it opens
    if (food.summary)
      return void api<{ food: FoodResult }>(
        "GET",
        `/api/foods/cache/${food.id}`,
      ).then(
        ({ food: whole }) => {
          checked(whole);
          setView({
            k: "detail",
            food: whole,
            initial: startPortion(whole),
            from,
          });
        },
        (e) => setMsg(errorMsg(e)),
      );
    setView(
      food.foodKind === "quick_meal"
        ? { k: "meal", food }
        : { k: "detail", food, initial, from },
    );
  };
  const edit = (food: FoodResult, from?: "restaurants") =>
    setView({
      from,
      k: "form",
      mode:
        food.kind === "cache"
          ? { kind: "override", cacheId: food.id }
          : { kind: "edit", id: food.id },
      draft: draftOf(food),
      fillRef: { kind: food.kind as "cache" | "user_food", id: food.id }, // never a RecipeHub recipe (its own view)
    });

  const estimating = useEstimate();
  // One food at one serving goes on as before (New food, or Did you mean); anything more opens One meal / Separate items
  const itemsOrOne = async (text: string): Promise<Estimate | null> => {
    const out = await estimating.runItems(text);
    if (!out) return null;
    const [only] = out.items;
    if (
      out.items.length === 1 &&
      only.quantity === 1 &&
      only.servingIndex === 0
    )
      return {
        food: only.food,
        assumed: out.assumed,
        interpretedAs: out.interpretedAs,
      };
    setView({ k: "described", result: out });
    return null;
  };
  const estimate = async (from?: "restaurants") => {
    setMsg(null);
    try {
      // A restaurant dish is one food; a description may be several (with a name for them together)
      const out: Estimate | null =
        from === "restaurants"
          ? await estimating.run(describe)
          : await itemsOrOne(describe);
      if (!out) return; // cancelled, or several foods (their view is open)
      setView(
        worthAsking(describe, out)
          ? { k: "describe", from, guess: out }
          : { k: "form", mode: { kind: "create" }, draft: draftOf(out.food) },
      );
    } catch (e) {
      setMsg(errorMsg(e));
    }
  };

  // "Added to <Meal>" (2026-12-01), unless the server grew an entry already there: its note says so, with Undo
  const added = (out: { combined?: Combined | Combined[] } | null | undefined, count: number) => {
    if (!out?.combined || (Array.isArray(out.combined) && !out.combined.length)) notifyAdded(meal, count);
  };
  // A + (2026-12-13): its ✓ and "Added" show as it's clicked, and are taken back if the server says no
  const send = async <T extends { combined?: Combined | Combined[] }>(started: (() => void) | undefined, count: number, save: () => Promise<T>) => {
    started?.();
    const token = started ? notifyAdded(meal, count) : null;
    let out: T;
    try {
      out = await save();
    } catch (e) {
      if (token !== null) retractAdded(token);
      throw e;
    }
    announceCombined(out);
    notifyDayChanged();
    if (token === null) added(out, count);
  };
  // A quick meal logs one entry per food (its items as saved, or as adjusted)
  const logMeal = (food: FoodResult, items?: Item[], started?: () => void) =>
    send(started, items ? items.length : 1, () =>
      api<{ combined?: Combined[] }>("POST", "/api/log/meal", {
        day,
        meal,
        foodId: food.id,
        ...(items ? { items } : {}),
      }),
    );
  // estimate: per-serving AI nutrients for a RecipeHub recipe that has none; started: a + (see send)
  const log = async (
    food: FoodResult,
    p: Portion,
    { estimate, treat = false, started }: { estimate?: Nutrients; treat?: boolean; started?: () => void } = {},
  ) => {
    if (food.foodKind === "quick_meal") return logMeal(food, undefined, started);
    return send(started, 1, () => api<{ combined?: Combined }>("POST", "/api/log", {
        day,
        meal,
        food: { kind: food.kind, id: food.id },
        servingIndex: p.servingIndex,
        unit: p.unit,
        quantity: p.quantity,
        fraction: p.fraction,
        ...(estimate ? { nutrients: estimate } : {}),
        ...(treat ? { treat: true } : {}),
      }));
  };
  const copyYesterday = (entries: LogEntry[], started?: () => void) =>
    send(started, entries.length, () =>
      api<{ combined?: Combined[] }>("POST", "/api/log/move", {
        ids: entries.map((e) => e.id),
        day,
        meal,
        copy: true,
      }),
    );

  // A kept copy checked for changes: the search results show it as it is now
  const checked = (food: FoodResult) =>
    setFound((fd) => {
      const same = (f: FoodResult) =>
        f.kind === food.kind && f.id === food.id ? food : f;
      if (fd?.kind === "search")
        return {
          ...fd,
          groups: fd.groups.map((g) => ({ ...g, foods: g.foods.map(same) })),
        };
      return fd?.kind === "barcode" && fd.food
        ? { ...fd, food: same(fd.food) }
        : fd;
    });

  const label = ingredient ? ingredient.title : `Add food to ${MEAL_NAMES[meal]}`;
  // Back from Describe it while an estimate runs cancels it, as Cancel does (nothing opens when it would have come)
  const back = () => {
    estimating.cancel();
    setView(
      (view.k === "detail" || view.k === "form" || view.k === "describe") &&
        view.from
        ? { k: view.from }
        : { k: "search" },
    );
  };

  if (view.k === "detail" && ingredient) {
    return (
      <Sheet tall label={label} heading="Choose an amount" onClose={onClose} onBack={back}>
        <FoodDetail
          food={view.food}
          initial={view.initial}
          submitLabel="Add"
          onSubmit={async (p) => putIn([itemFromFood(view.food, p)])}
        />
      </Sheet>
    );
  }
  if (view.k === "detail") {
    return (
      <Sheet
        tall
        label={label}
        heading="Track food"
        onClose={onClose}
        onBack={back}
      >
        <FoodDetail
          food={view.food}
          initial={view.initial}
          submitLabel={addLabel(meal)}
          busyLabel="Adding…"
          note={
            <SavedCopyNote
              food={view.food}
              onChecked={(food) => (setView({ ...view, food }), checked(food))}
            />
          }
          // recipes are changed in their own editor in My Foods
          onEditFood={
            view.food.foodKind === "recipe"
              ? undefined
              : () => edit(view.food, view.from)
          }
          treat={
            bank !== null && view.food.foodKind !== "quick_meal"
              ? { initial: false, bank }
              : undefined
          }
          onSubmit={async (p, treat) => {
            await log(view.food, p, { treat });
            onClose();
          }}
        />
      </Sheet>
    );
  }
  if (view.k === "plan") {
    return (
      <Sheet
        tall
        label={label}
        heading="Meal plan"
        onClose={onClose}
        onBack={back}
      >
        <MealPlanView
          day={day}
          meal={meal}
          onOpen={(id) => openCulury(id, "plan")}
        />
      </Sheet>
    );
  }
  if (view.k === "culury") {
    return (
      <Sheet
        tall
        label={label}
        heading="Track food"
        onClose={onClose}
        onBack={() =>
          setView(view.from === "plan" ? { k: "plan" } : { k: "search" })
        }
      >
        <CuluryTrack
          recipe={view.recipe}
          initial={view.initial}
          stale={view.stale}
          submitLabel={addLabel(meal)}
          busyLabel="Adding…"
          onTrack={async (p, estimate) => {
            await log(view.recipe.food, p, { estimate });
            onClose();
          }}
        />
      </Sheet>
    );
  }
  if (view.k === "restaurants" && restaurants?.sources.length) {
    return (
      <RestaurantsView
        label={label}
        onClose={onClose}
        onBack={back}
        status={restaurants}
        memo={restaurantsMemo.current}
        onDescribe={() => setView({ k: "describe", from: "restaurants" })}
        onPick={(food) => pick(food, undefined, "restaurants")}
        onAdd={(food, started) => log(food, startPortion(food), { started })}
      />
    );
  }
  if (view.k === "meal") {
    return (
      <Sheet
        tall
        label={label}
        heading="Track meal"
        onClose={onClose}
        onBack={back}
      >
        <TrackMeal
          id={view.food.id}
          label={(n) => addLabel(meal, n)}
          onTrack={async (items) => {
            await logMeal(view.food, items);
            onClose();
          }}
        />
      </Sheet>
    );
  }
  if (view.k === "form") {
    const heading =
      view.mode.kind === "override"
        ? "Correct this food"
        : view.mode.kind === "edit"
          ? "Edit food"
          : "New food";
    return (
      <Sheet
        tall
        label={label}
        heading={heading}
        onClose={onClose}
        onBack={back}
      >
        {view.photos &&
          view.photos.length < MAX_PHOTOS &&
          !view.draft.barcode &&
          !view.barcodeFill && (
            <AddBarcodePhoto
              onBarcode={(code) => setView({ ...view, barcodeFill: code })}
            />
          )}
        {view.photos && view.draft.photoId && (
          <ReadLabelAgain
            files={view.photos}
            // The new reading, keeping what the first one found: its barcode and the food's photo
            onDraft={(d) =>
              setView({
                ...view,
                draft: { ...photoDraft(d), barcode: d.barcode ?? view.draft.barcode, photoId: view.draft.photoId, imageUrl: view.draft.imageUrl },
                reads: (view.reads ?? 0) + 1,
              })
            }
          />
        )}
        <FoodForm
          key={view.reads ?? 0}
          mode={view.mode}
          draft={view.draft}
          fillRef={view.fillRef}
          barcodeFill={view.barcodeFill}
          onSaved={(f) => pick(f, startingPortion(f, units), view.from)}
        />
      </Sheet>
    );
  }
  if (view.k === "photo") {
    return (
      <Sheet tall label={label} heading="Photo" onClose={onClose} onBack={back}>
        <PhotoPicker
          files={view.files}
          mode={view.mode}
          onSend={(files, mode) => setView({ k: "photo", files, mode })}
          onFood={(food) => pick(food)}
          onDraft={(d, files) =>
            setView({
              k: "form",
              mode: { kind: "create" },
              draft: photoDraft(d),
              photos: files,
            })
          }
          onCreate={(barcode) =>
            setView({
              k: "form",
              mode: { kind: "create" },
              draft: emptyDraft({ barcode }),
            })
          }
          onTypeNumber={() => {
            setBarcodeOpen(true);
            setView({ k: "search" });
          }}
        />
      </Sheet>
    );
  }
  if (view.k === "described") {
    return (
      <Sheet
        tall
        label={label}
        heading="Describe it"
        onClose={onClose}
        onBack={() => setView({ k: "describe" })}
      >
        <DescribeResult
          result={view.result}
          day={day}
          meal={meal}
          onSaveAsFoods={ingredient && addDescribed}
          onLogged={(what) => {
            setMsg({ ok: true, text: `Logged ${what}` });
            setView({ k: "search" });
          }}
        />
      </Sheet>
    );
  }
  if (view.k === "describe" && view.guess) {
    const { food, interpretedAs } = view.guess;
    return (
      <Sheet
        tall
        label={label}
        heading="Describe it"
        onClose={onClose}
        onBack={back}
      >
        <div className="flex flex-col gap-3">
          <FocusedHeading>
            Did you mean {interpretedAs ?? food.name}?
          </FocusedHeading>
          <div className="flex items-center gap-3 rounded-2xl bg-pressed p-3">
            <FoodPic icon={food.icon} imageUrl={food.imageUrl} />
            <div className="min-w-0 flex-1">
              <p className="font-semibold">{food.name}</p>
              <p className="text-sm text-subtle">
                {[food.brand, food.servings[0]?.label]
                  .filter(Boolean)
                  .join(" · ")}
              </p>
              <div className="mt-1.5">
                <Pills n={food.nutrients} />
              </div>
            </div>
          </div>
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              onClick={() =>
                setView({
                  k: "form",
                  mode: { kind: "create" },
                  draft: draftOf(food),
                })
              }
              className={primaryButton}
            >
              Yes
            </button>
            <button
              type="button"
              onClick={() => setView({ k: "describe", from: view.from })}
              className={secondaryButton}
            >
              No, change it
            </button>
          </div>
        </div>
      </Sheet>
    );
  }
  if (view.k === "describe") {
    const from = view.from;
    return (
      <Sheet
        tall
        label={label}
        heading="Describe it"
        onClose={onClose}
        onBack={back}
      >
        <div className="flex flex-col gap-3">
          <textarea
            {...noAutofill}
            aria-label="Describe the food"
            autoFocus
            rows={3}
            placeholder="A large banana"
            value={describe}
            onChange={(e) => setDescribe(e.target.value)}
            className={field}
          />
          <Notice msg={msg} />
          <div className="flex flex-wrap items-center gap-3">
            <button
              type="button"
              disabled={!describe.trim() || !!estimating.step}
              onClick={() => void estimate(from)}
              className={primaryButton}
            >
              Estimate
            </button>
            <AiWorking step={estimating.step} onCancel={estimating.cancel} />
          </div>
        </div>
      </Sheet>
    );
  }

  // saved: the row is from Recently tracked. A RecipeHub row with no nutrition opens on + too (to offer the estimate).
  // A found food (search or barcode) that is a kept copy says so, with Check for changes.
  const culuryRow = (f: FoodResult) => f.kind === "culury";
  const starOf = (f: Favorite) =>
    canStar(f)
      ? { on: favorites.isOn(f), toggle: () => favorites.toggle(f) }
      : undefined;
  // chosen: also remember this food for a barcode the sources disagreed on (the next scan opens it straight away)
  const row = (
    f: FoodResult,
    p: Portion,
    saved?: RecentFood,
    chosen?: () => void,
  ) => !canUse(f) ? null : (
    <FoodRow
      key={`${f.kind}${f.id}`}
      name={f.name}
      icon={f.icon}
      imageUrl={f.imageUrl}
      amount={amountOf(f.servings, p)}
      brand={f.brand}
      restaurant={f.restaurant}
      tag={f.kind === "culury" ? "RecipeHub" : tagOf(f.foodKind)}
      nutrients={nutrientsFor(f, p)}
      busy={culuryRow(f) && opening === f.id}
      onOpen={() => {
        chosen?.();
        return culuryRow(f)
          ? void openRow(f, saved).catch((e) => setMsg(errorMsg(e)))
          : pick(f, p);
      }}
      onQuickAdd={ingredient ? undefined : (started) => {
        chosen?.();
        return culuryRow(f) && !Object.keys(f.nutrients).length
          ? openRow(f, saved)
          : log(f, p, { started });
      }}
      note={saved ? undefined : <SavedCopyNote food={f} onChecked={checked} />}
      favorite={starOf(f)}
    />
  );
  const sameMeal = byName(yesterday.filter((e) => e.meal === meal));
  // Yesterday's entry exactly as it was logged; opens its food at that amount
  const yesterdayRow = (e: LogEntry) => {
    const food = yesterdayFoods.find(
      (f) =>
        `${f.kind}:${f.id}` === e.sourceRef ||
        (f.baseCacheId && `cache:${f.baseCacheId}` === e.sourceRef),
    );
    if (ingredient && (!food || !canUse(food))) return null;
    return (
      <FoodRow
        key={e.id}
        name={e.name}
        icon={e.icon}
        imageUrl={e.imageUrl}
        amount={formatAmount(
          e.servings,
          e.servingIndex,
          e.unit,
          e.quantity,
          e.fraction,
        )}
        brand={e.brand}
        restaurant={e.restaurant}
        nutrients={e.nutrients}
        busy={food?.kind === "culury" && opening === food.id}
        onOpen={
          food &&
          (() =>
            food.kind === "culury"
              ? void openRow(food, food).catch((err) => setMsg(errorMsg(err)))
              : pick(food, food.last))
        }
        onQuickAdd={ingredient ? undefined : (started) => copyYesterday([e], started)}
        favorite={food && starOf(food)}
      />
    );
  };

  return (
    <Sheet
      tall
      label={label}
      heading={ingredient ? ingredient.title : <MealTitle meal={meal} day={day} onPick={setMeal} />}
      onClose={onClose}
      bodyLabel="Foods"
      top={
        <>
          <div className="flex items-center gap-2">
            <input
              {...noAutofill}
              type="search"
              aria-label="Search foods"
              autoFocus
              placeholder="Search and track food"
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              className={`${field} mt-0 flex-1 rounded-full`}
            />
            <button
              type="button"
              aria-label="Barcode"
              title="Look up a food by its barcode"
              aria-pressed={barcodeOpen}
              onClick={() => setBarcodeOpen((o) => !o)}
              className={`flex size-11 shrink-0 items-center justify-center rounded-full border border-line ${barcodeOpen ? "bg-active text-link" : "text-ink hover:bg-pressed"}`}
            >
              <ScanBarcode aria-hidden="true" className="size-5" />
            </button>
            <button
              type="button"
              aria-label="Photo"
              title="Photo of a barcode or nutrition label"
              onClick={() => setView({ k: "photo", files: [], mode: "auto" })}
              className="flex size-11 shrink-0 items-center justify-center rounded-full border border-line text-ink hover:bg-pressed"
            >
              <Camera aria-hidden="true" className="size-5" />
            </button>
          </div>
          {barcodeOpen && (
            <>
              <input
                ref={codeRef}
                type="text"
                inputMode="numeric"
                aria-label="Barcode number"
                placeholder="Type the barcode number"
                value={code}
                onChange={(e) => setCode(e.target.value)}
                {...noAutofill}
                className={`${field} mt-2 tabular`}
              />
              <button
                type="button"
                onClick={() =>
                  setView({ k: "photo", files: [], mode: "barcode" })
                }
                className="mt-2 inline-flex items-center gap-1.5 rounded-full px-2 py-1 text-sm font-semibold text-link hover:bg-pressed"
              >
                <ImageUp aria-hidden="true" className="size-4" /> Upload a
                barcode photo
              </button>
            </>
          )}
          <div className="mt-3 flex flex-wrap gap-2">
            <button
              type="button"
              onClick={() => setView({ k: "describe" })}
              className={`${secondaryButton} inline-flex items-center gap-1.5 px-4 py-1.5 text-sm`}
            >
              <Sparkles className="size-4" /> Describe it
            </button>
            <button
              type="button"
              onClick={() =>
                setView({
                  k: "form",
                  mode: { kind: "create" },
                  draft: emptyDraft(),
                })
              }
              className={`${secondaryButton} inline-flex items-center gap-1.5 px-4 py-1.5 text-sm`}
            >
              <Plus className="size-4" /> Create food
            </button>
            {culury && !ingredient && (
              <button
                type="button"
                onClick={() => setView({ k: "plan" })}
                className={`${secondaryButton} inline-flex items-center gap-1.5 px-4 py-1.5 text-sm`}
              >
                <CalendarDays className="size-4" /> Meal plan
              </button>
            )}
            {!!restaurants?.sources.length && !ingredient && (
              <button
                type="button"
                onClick={() => setView({ k: "restaurants" })}
                className={`${secondaryButton} inline-flex items-center gap-1.5 px-4 py-1.5 text-sm`}
              >
                <Utensils className="size-4" /> Restaurants
              </button>
            )}
          </div>
          {restaurants?.sources.length === 0 && !ingredient && (
            <p className="mt-2 px-1 text-xs text-muted">
              {restaurants.turnedOff
                ? user?.isAdmin
                  ? "Turn on FatSecret or Spoonacular in Settings › Integrations."
                  : "Ask an admin to turn on restaurant menus."
                : user?.isAdmin
                  ? "Add a restaurant data key in Settings › Integrations to search restaurant menus."
                  : "Ask an admin to add a restaurant data key to search restaurant menus."}
            </p>
          )}
          <Notice msg={msg} />
        </>
      }
    >
      {!found && (
        <>
          {/* Chips that scroll sideways, as My Foods' filters (CR-2) */}
          <div
            role="group"
            aria-label="Show"
            className="-mx-1 mt-3 flex gap-2 overflow-x-auto px-1 pb-1"
          >
            {TABS.map((t) => (
              <button
                key={t.value}
                type="button"
                aria-pressed={tab === t.value}
                onClick={() => setTab(t.value)}
                className={`${pillClass(tab === t.value)} h-9 shrink-0 px-3.5 text-sm`}
              >
                {t.label}
              </button>
            ))}
          </div>
          {tab === "recents" && sameMeal.length > 0 && ingredient && (
            <FoodSection id="same-as-yesterday" title="Same as yesterday?">
              {sameMeal.map(yesterdayRow)}
            </FoodSection>
          )}
          {tab === "recents" && sameMeal.length > 0 && !ingredient && (
            <SameAsYesterday
              key={meal}
              meal={meal}
              onAddAll={(started) => copyYesterday(sameMeal, started)}
            >
              {sameMeal.map(yesterdayRow)}
            </SameAsYesterday>
          )}
          {tab === "recents" && recent.length > 0 && (
            <FoodSection id="recently-tracked" title="Recently tracked">
              {byName(recent).map((f) => row(f, f.last, f))}
            </FoodSection>
          )}
          {tab === "favorites" &&
            (favorites.foods.length > 0 ? (
              <FoodSection id="favorite-foods" title="Favorites">
                {byName(favorites.foods).map((f) =>
                  row(f, f.last ?? startPortion(f)),
                )}
              </FoodSection>
            ) : (
              <p className="mt-4 px-2 text-subtle">
                Tap the star on any food to keep it here.
              </p>
            ))}
          {TAB_KIND[tab] &&
            lists[tab] &&
            (lists[tab]!.length > 0 ? (
              <FoodSection id={`tab-${tab}`} title={TABS.find((t) => t.value === tab)!.label}>
                {byName(lists[tab]!).map((f) => row(f, startPortion(f)))}
              </FoodSection>
            ) : (
              <p className="mt-4 px-2 text-subtle">{TAB_EMPTY[tab]}</p>
            ))}
        </>
      )}
      {found?.kind === "barcode" &&
        (found.food && (found.choices?.length ?? 0) > 1 ? (
          <div className="mt-3">
            <p className="px-1 text-sm text-subtle">
              The sources don't agree on barcode {found.code}. Pick the right
              one:
            </p>
            <ul className="mt-2 flex flex-col gap-2">
              {found.choices!.map((f) =>
                row(
                  f,
                  startPortion(f),
                  undefined,
                  () =>
                    void api("POST", `/api/foods/barcode/${found.code}/pick`, {
                      id: f.id,
                    }).catch((e) => setMsg(errorMsg(e))),
                ),
              )}
            </ul>
            <button
              type="button"
              onClick={() => {
                setBarcodeOpen(false);
                setCode("");
                setQuery(found.food!.brand ?? found.food!.name);
              }}
              className="mt-2 rounded-full px-3 py-1.5 text-sm font-semibold text-link hover:bg-pressed"
            >
              None of these — search instead
            </button>
          </div>
        ) : found.food ? (
          <ul className="mt-3 flex flex-col gap-2">
            {row(found.food, startPortion(found.food))}
          </ul>
        ) : (
          <div className="mt-4 flex flex-col items-start gap-2 px-2">
            {found.errors?.length ? (
              <>
                {/* a source couldn't be checked, so "not found" isn't certain: creating now could hide the real product */}
                <p className="text-subtle">
                  Couldn't check{" "}
                  {found.errors
                    .map((e) =>
                      e.source === "usda"
                        ? "USDA"
                        : e.source === "fatsecret"
                          ? "FatSecret"
                          : "Open Food Facts",
                    )
                    .join(" or ")}{" "}
                  for barcode {found.code} just now.
                </p>
                <div className="flex flex-wrap gap-2">
                  <button
                    type="button"
                    onClick={() => setAttempt((n) => n + 1)}
                    className={primaryButton}
                  >
                    Try again
                  </button>
                  <button
                    type="button"
                    onClick={() =>
                      setView({
                        k: "form",
                        mode: { kind: "create" },
                        draft: emptyDraft({ barcode: found.code }),
                      })
                    }
                    className={secondaryButton}
                  >
                    Create it anyway
                  </button>
                </div>
              </>
            ) : (
              <>
                <p className="text-subtle">
                  Nothing has barcode {found.code} yet.
                </p>
                <button
                  type="button"
                  onClick={() =>
                    setView({
                      k: "form",
                      mode: { kind: "create" },
                      draft: emptyDraft({ barcode: found.code }),
                    })
                  }
                  className={primaryButton}
                >
                  Not found — create it
                </button>
              </>
            )}
          </div>
        ))}
      {found?.kind === "search" &&
        (() => {
          const seen = viewOf(found, sources.choice);
          // Add ingredient: only what can go in (a group with nothing left goes too)
          const groups = seen.groups.map((g) => ({ ...g, foods: g.foods.filter(canUse) })).filter((g) => g.foods.length);
          return (
            <>
              <SourcePills pills={seen.pills} onToggle={sources.toggle} />
              {found.suggestion && (
                <p className="mt-3 px-1">
                  <button
                    type="button"
                    onClick={() => setQuery(found.suggestion!)}
                    className="rounded-full px-2 py-1 text-sm font-semibold text-link hover:bg-pressed"
                  >
                    Did you mean {found.suggestion}?
                  </button>
                </p>
              )}
              {groups.map((g) => (
                <section key={g.source} className="mt-3">
                  <h3 className="px-1 text-xs font-bold tracking-wide text-muted uppercase">
                    {g.label}
                  </h3>
                  <ul className="mt-2 flex flex-col gap-2">
                    {g.foods.map((f) => row(f, startPortion(f)))}
                  </ul>
                </section>
              ))}
              {seen.nothing && <NothingFrom nothing={seen.nothing} />}
              {(ingredient ? groups.length === 0 : found.groups.length === 0) && (
                <p className="mt-4 px-2 text-subtle">
                  No foods found. Try other words, or create it.
                </p>
              )}
              {seen.errors.map((e) => (
                <p key={e.source} className="mt-2 px-2 text-xs text-muted">
                  {e.message}
                </p>
              ))}
            </>
          );
        })()}
    </Sheet>
  );
}
