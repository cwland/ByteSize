import { useCallback, useEffect, useRef, useState } from "react";
import { ChevronDown, Plus, Search, Trash2, X } from "lucide-react";
import { api } from "../../api";
import { myFoodsFrom, useHash } from "../../routes";
import type { FoodResult } from "../../types";
import FoodForm, { draftOf, emptyDraft, mergeTyped, photoDraft, type FoodDraft, type Typed } from "../log/FoodForm";
import NewFoodPhoto from "./NewFoodPhoto";
import FoodPic from "../log/FoodPic";
import { FavoriteButton, Tag, tagOf } from "../log/FoodRow";
import { pillClass } from "../log/SourcePills";
import { byName, useFavorites } from "../../favorites";
import { useSession } from "../../session";
import Pills from "../log/Pills";
import { Confirm } from "../ui/Confirm";
import { Notice, errorMsg, type Msg } from "../ui/Notice";
import { noAutofill } from "../ui/styles";
import { EditorHeader, addButton } from "./items";
import QuickMealEditor from "./QuickMealEditor";
import RecipeEditor from "./RecipeEditor";
import { IconButton } from "../ui/IconButton";

type Kind = "all" | "favorites" | "foods" | "edits" | "recipes" | "meals";
type Sort = "recent" | "used" | "az";
type View = { k: "list" } | { k: "food"; food?: FoodResult } | { k: "recipe"; id?: number } | { k: "meal"; id?: number };

const KINDS: { value: Kind; label: string }[] = [
  { value: "all", label: "All" },
  { value: "favorites", label: "Favorites" },
  { value: "foods", label: "Foods" },
  { value: "edits", label: "My edits" },
  { value: "recipes", label: "Recipes" },
  { value: "meals", label: "Meals" },
];
const SORTS: { value: Sort; label: string }[] = [
  { value: "recent", label: "Recent" },
  { value: "used", label: "Most used" },
  { value: "az", label: "A–Z" },
];

const kindOf = (f: FoodResult): Exclude<Kind, "all" | "favorites" | "edits"> => (f.foodKind === "recipe" ? "recipes" : f.foodKind === "quick_meal" ? "meals" : "foods");
// As on the iPhone (CR-4 R4.2, 2026-12-15): Foods is the foods you made; My edits is those and your corrections
const inKind = (f: FoodResult, kind: Kind) =>
  kind === "edits" ? f.foodKind === "custom" || f.foodKind === "override" : kind === "foods" ? f.foodKind === "custom" : kindOf(f) === kind;

// The type and sort choices are remembered per person on this device. Junk or blocked storage means the defaults.
const keyFor = (userId: number) => `bytesize.myFoods.${userId}`;
function load(userId: number): { kind: Kind; sort: Sort | null } {
  try {
    const saved = JSON.parse(localStorage.getItem(keyFor(userId)) ?? "null");
    if (saved && typeof saved === "object") {
      return {
        kind: KINDS.some((k) => k.value === saved.kind) ? saved.kind : "all",
        sort: SORTS.some((o) => o.value === saved.sort) ? saved.sort : null,
      };
    }
  } catch {
    // unreadable
  }
  return { kind: "all", sort: null };
}
function save(userId: number, choice: { kind: Kind; sort: Sort | null }) {
  try {
    localStorage.setItem(keyFor(userId), JSON.stringify(choice));
  } catch {
    // storage blocked or full: the choice lasts until the page closes
  }
}

// My Foods (#/log/my-foods): the person's own foods, corrections, recipes and quick meals in one list.
// Tap one to edit it; New food / New recipe / New quick meal; Back returns to where it was opened from.
export default function MyFoodsPage() {
  const from = myFoodsFrom(useHash());
  const [view, setView] = useState<View>({ k: "list" });
  const { user } = useSession();
  const [chosen] = useState(() => load(user.id));
  const [kind, setKind] = useState<Kind>(chosen.kind);
  const [sort, setSort] = useState<Sort | null>(chosen.sort); // null: not picked (Recent, or best match while searching)
  const searchRef = useRef<HTMLInputElement>(null);
  const changed = useRef(false);
  useEffect(() => {
    if (changed.current) save(user.id, { kind, sort });
  }, [user.id, kind, sort]);
  const pick = <T,>(set: (v: T) => void) => (v: T) => {
    changed.current = true;
    set(v);
  };
  const [query, setQuery] = useState("");
  const [foods, setFoods] = useState<FoodResult[] | null>(null);
  const [reload, setReload] = useState(0);
  const [deleting, setDeleting] = useState<FoodResult | null>(null);
  const [msg, setMsg] = useState<Msg>(null);
  const favorites = useFavorites((e) => setMsg(errorMsg(e)));
  const reloadFavorites = favorites.reload;
  useEffect(() => {
    if (reload) reloadFavorites(); // a food was edited or deleted
  }, [reload, reloadFavorites]);

  useEffect(() => {
    if (view.k !== "list") return;
    const q = query.trim();
    // A search is in best-match order (no sort sent) unless the person picked a sort
    const order = sort ?? (q ? null : "recent");
    let live = true;
    // typing waits a moment (one request per pause); sort asks straight away. Every type comes back at once so the pills can count them.
    const t = setTimeout(
      () =>
        api<{ foods: FoodResult[] }>("GET", `/api/my-foods?kind=all${order ? `&sort=${order}` : ""}${q ? `&q=${encodeURIComponent(q)}` : ""}`).then(
          (r) => live && setFoods(r.foods),
          (e) => live && setMsg(errorMsg(e)),
        ),
      q ? 250 : 0,
    );
    return () => {
      live = false;
      clearTimeout(t);
    };
  }, [view.k, sort, query, reload]);

  // Every starred food, A–Z: database foods too, not only the person's own
  const words = query.trim().toLowerCase();
  const starred = byName(favorites.foods.filter((f) => `${f.name} ${f.brand ?? ""}`.toLowerCase().includes(words)));
  const counts = { all: foods?.length ?? 0, favorites: starred.length, foods: 0, edits: 0, recipes: 0, meals: 0 };
  for (const f of foods ?? []) for (const k of ["foods", "edits", "recipes", "meals"] as const) if (inKind(f, k)) counts[k]++;
  const shown = kind === "favorites" ? starred : foods && (kind === "all" ? foods : foods.filter((f) => inKind(f, kind)));
  const sortValue = sort ?? (query.trim() ? "match" : "recent");

  const toList = (text?: string) => {
    setView({ k: "list" });
    setMsg(text ? { ok: true, text } : null);
  };
  const saved = () => {
    toList("Saved");
    setReload((n) => n + 1);
  };
  const open = (f: FoodResult) => setView(f.foodKind === "recipe" ? { k: "recipe", id: f.id } : f.foodKind === "quick_meal" ? { k: "meal", id: f.id } : { k: "food", food: f });

  const remove = async (f: FoodResult) => {
    setDeleting(null);
    try {
      // The server deletes a food that was never logged or used ({ archived: false }) and hides one that was
      // (logged, or an ingredient of a recipe or an item of a quick meal)
      const { archived } = await api<{ archived: boolean }>("DELETE", `/api/my-foods/${f.id}`);
      setMsg({ ok: true, text: archived ? "Hidden (it's in use)" : "Removed" });
      setReload((n) => n + 1);
    } catch (e) {
      setMsg(errorMsg(e));
    }
  };

  if (view.k === "recipe") return <RecipeEditor id={view.id} onDone={saved} onBack={() => toList()} />;
  if (view.k === "meal") return <QuickMealEditor id={view.id} onDone={saved} onBack={() => toList()} />;
  if (view.k === "food" && !view.food) return <NewFood onSaved={saved} onBack={() => toList()} />;
  if (view.k === "food" && view.food) {
    return (
      <div className="pt-2">
        <EditorHeader title="Edit food" onBack={() => toList()} />
        <div className="mt-4 rounded-2xl bg-container p-4">
          <FoodForm mode={view.food.kind === "cache" ? { kind: "override", cacheId: view.food.id } : { kind: "edit", id: view.food.id }} draft={draftOf(view.food)} fillRef={{ kind: view.food.kind as "cache" | "user_food", id: view.food.id }} onSaved={saved} />
        </div>
      </div>
    );
  }

  return (
    <div className="pt-2">
      <a href={`#${from}`} className="inline-flex items-center rounded-full py-1 pr-3 text-sm font-semibold text-link hover:bg-pressed">
        ‹ Back
      </a>
      <h1 className="mt-2 px-1 text-2xl font-bold">My Foods</h1>

      <div className="mt-3 flex flex-wrap gap-2">
        <button type="button" onClick={() => setView({ k: "food" })} className={addButton}>
          <Plus className="size-4" /> New food
        </button>
        <button type="button" onClick={() => setView({ k: "recipe" })} className={addButton}>
          <Plus className="size-4" /> New recipe
        </button>
        <button type="button" onClick={() => setView({ k: "meal" })} className={addButton}>
          <Plus className="size-4" /> New quick meal
        </button>
      </div>

      <div className="relative mt-3">
        <Search aria-hidden className="pointer-events-none absolute left-3.5 top-1/2 size-5 -translate-y-1/2 text-subtle" />
        <input
          {...noAutofill}
          ref={searchRef}
          type="search"
          aria-label="Search my foods"
          placeholder="Search my foods"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          className="h-11 w-full rounded-full border border-line bg-page pl-11 pr-11 text-ink outline-none placeholder:text-inactive focus:border-action focus:ring-2 focus:ring-action/25 [&::-webkit-search-cancel-button]:appearance-none"
        />
        {query && (
          <IconButton
            label="Clear search"
            onClick={() => {
              setQuery("");
              searchRef.current?.focus();
            }}
            className="absolute right-0.5 top-1/2 flex size-10 -translate-y-1/2 items-center justify-center rounded-full text-subtle hover:bg-pressed hover:text-ink"
          >
            <X className="size-5" />
          </IconButton>
        )}
      </div>

      <div className="mt-2 flex flex-wrap items-center gap-1.5">
        <div role="group" aria-label="Show" className="flex flex-wrap gap-1.5">
          {KINDS.map((k) => (
            <button key={k.value} type="button" aria-pressed={kind === k.value} onClick={() => pick(setKind)(k.value)} className={pillClass(kind === k.value)}>
              {k.label} {counts[k.value]}
            </button>
          ))}
        </div>
        {kind !== "favorites" && <label className="relative ml-auto inline-flex h-9 items-center gap-1 rounded-full border border-line bg-page pl-3 pr-8 text-sm text-subtle">
          Sort:
          <select
            aria-label="Sort"
            value={sortValue}
            onChange={(e) => pick(setSort)(e.target.value as Sort)}
            className="cursor-pointer appearance-none bg-transparent font-semibold text-ink outline-none"
          >
            {sortValue === "match" && <option value="match">Best match</option>}
            {SORTS.map((o) => (
              <option key={o.value} value={o.value}>
                {o.label}
              </option>
            ))}
          </select>
          <ChevronDown aria-hidden className="pointer-events-none absolute right-2.5 size-4 text-ink" />
        </label>}
      </div>

      <Notice msg={msg} />

      {shown && shown.length === 0 && <p className="mt-6 px-2 text-center text-subtle">{query.trim() ? "Nothing here matches." : kind === "favorites" ? "Tap the star on any food to keep it here." : "Nothing here yet. Foods, recipes and meals you make show up here."}</p>}
      {shown && shown.length > 0 && (
        <ul aria-label="My foods" className="mt-3 flex flex-col gap-2">
          {shown.map((f) => {
            const tag = tagOf(f.foodKind);
            return (
              <li key={`${f.kind}${f.id}`} className="flex items-center gap-1 rounded-2xl bg-container p-2">
                <button type="button" onClick={() => open(f)} className="flex min-w-0 flex-1 items-center gap-3 rounded-xl px-1 py-1 text-left hover:bg-pressed">
                  <FoodPic icon={f.icon} imageUrl={f.imageUrl} />
                  <span className="min-w-0 flex-1">
                    <span className="flex min-w-0 items-center gap-1.5">
                      <span className="truncate font-semibold">{f.name}</span>
                      {tag && <Tag text={tag} />}
                    </span>
                    <span className="block truncate text-sm text-subtle">
                      {f.servings[0]?.label ?? ""}
                      {f.brand && ` · ${f.brand}`}
                    </span>
                    <span className="mt-1 block">
                      <Pills n={f.nutrients} />
                    </span>
                  </span>
                </button>
                <FavoriteButton name={f.name} on={favorites.isOn(f)} onClick={() => favorites.toggle(f)} />
                {f.kind === "user_food" && <IconButton label={`Delete ${f.name}`} onClick={() => setDeleting(f)} className="flex size-10 shrink-0 items-center justify-center rounded-full text-subtle hover:bg-pressed hover:text-error">
                  <Trash2 className="size-5" />
                </IconButton>}
              </li>
            );
          })}
        </ul>
      )}

      {deleting && (
        <Confirm
          title={`Delete ${deleting.name}?`}
          text="If it's been logged or is part of a recipe or meal, it's hidden instead, so your log stays as it is."
          confirmLabel="Delete"
          onConfirm={() => remove(deleting)}
          onCancel={() => setDeleting(null)}
        />
      )}
    </div>
  );
}

// My Foods › New food: typed in, or filled from a photo of the nutrition label (2026-12-14). The label's values fill
// the form; what the person typed that the label lacks (name, brand, barcode, other nutrients) is kept, read when the
// label arrives (they may type while it's read)
function NewFood({ onSaved, onBack }: { onSaved: (f: FoodResult) => void; onBack: () => void }) {
  const [draft, setDraft] = useState<FoodDraft>(() => emptyDraft());
  const typed = useRef<Typed>({ name: "", brand: "", barcode: "", nutrients: {} });
  const onTyped = useCallback((t: Typed) => (typed.current = t), []);
  const [fills, setFills] = useState(0);
  return (
    <div className="pt-2">
      <EditorHeader title="New food" onBack={onBack} />
      <div className="mt-4 flex flex-col gap-4 rounded-2xl bg-container p-4">
        <NewFoodPhoto
          onDraft={(d) => {
            setDraft(mergeTyped(photoDraft(d), typed.current));
            setFills((n) => n + 1);
          }}
        />
        <FoodForm key={fills} mode={{ kind: "create" }} draft={draft} onSaved={onSaved} onTyped={onTyped} />
      </div>
    </div>
  );
}
