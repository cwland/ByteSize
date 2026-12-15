import { useEffect, useRef, useState, type ReactNode } from "react";
import { Check, Plus, Star, Utensils } from "lucide-react";
import type { FoodKind, Nutrients } from "../../types";
import Pills from "./Pills";
import FoodPic from "./FoodPic";
import { IconButton } from "../ui/IconButton";

// The small tag on a recipe or quick meal row (database and own foods have none)
export const tagOf = (k: FoodKind | undefined) => (k === "recipe" ? "Recipe" : k === "quick_meal" ? "Meal" : null);

// A restaurant's name as a teal tag with a fork (2026-11-25 §3, Option B), the same look as on the iPhone
export function RestaurantTag({ brand }: { brand: string }) {
  return (
    <span title={`Restaurant: ${brand}`} className="inline-flex max-w-full items-center gap-1 rounded-full bg-restaurant/15 px-1.5 py-px align-middle text-xs font-bold text-restaurant">
      <Utensils aria-hidden="true" className="size-3 shrink-0" strokeWidth={2.5} />
      <span className="truncate">{brand}</span>
    </span>
  );
}

// "· Daisy" for a grocery brand; a restaurant's name as its tag
export function BrandText({ brand, restaurant }: { brand: string; restaurant?: boolean }) {
  return restaurant ? (
    <>
      {" · "}
      <RestaurantTag brand={brand} />
    </>
  ) : (
    <span>{` · ${brand}`}</span>
  );
}

export function Tag({ text }: { text: string }) {
  return <span className="shrink-0 rounded-full bg-active px-1.5 py-px text-[10px] font-bold text-action">{text}</span>;
}

export const ADDED_MS = 2000; // how long the ✓ shows before the + comes back

// Quick add: every tap logs (a second tap grows the same entry: the server combines them); each success shows ✓ for a moment, a failure says why.
// 2026-12-13: an add that calls started() shows its ✓ right then (the save goes on behind it) and takes it back if the save fails;
// one that never does (a RecipeHub recipe opening) shows ✓ once it's done, as before.
export type QuickAdd = (started: () => void) => Promise<void>;
export function useQuickAdd(add: QuickAdd) {
  const [checks, setChecks] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const live = useRef(true);
  useEffect(() => {
    live.current = true; // set again on mount: StrictMode (npm run dev) unmounts and remounts once
    return () => void (live.current = false);
  }, []);
  const run = async () => {
    setError(null);
    let shown = false;
    const show = () => {
      if (shown || !live.current) return;
      shown = true;
      setChecks((c) => c + 1);
    };
    const hide = () => live.current && setChecks((c) => c - 1);
    try {
      await add(show);
      show();
      setTimeout(hide, ADDED_MS);
    } catch (e) {
      if (shown) hide();
      if (live.current) setError((e as Error)?.message || "Something went wrong");
    }
  };
  return { added: checks > 0, error, run };
}

export function QuickAddButton({ label, added, onClick }: { label: string; added: boolean; onClick: () => void }) {
  return (
    <IconButton
      label={label}
      onClick={onClick}
      className={`flex size-11 shrink-0 items-center justify-center rounded-full ${added ? "bg-success text-on-primary" : "bg-primary text-on-primary hover:bg-primary-pressed"}`}
    >
      {added ? (
        <span role="img" aria-label="Added">
          <Check aria-hidden="true" className="size-5" strokeWidth={3} />
        </span>
      ) : <Plus aria-hidden="true" className="size-5" strokeWidth={3} />}
    </IconButton>
  );
}

// On or off with one click (the same favorites as the iPhone app)
export function FavoriteButton({ name, on, onClick }: { name: string; on: boolean; onClick: () => void }) {
  return (
    <IconButton label={on ? `Remove ${name} from favorites` : `Add ${name} to favorites`} aria-pressed={on} onClick={onClick} className="flex size-11 shrink-0 items-center justify-center rounded-full text-subtle hover:bg-strong hover:text-ink">
      <Star aria-hidden="true" className={`size-5 ${on ? "fill-warning text-warning" : ""}`} />
    </IconButton>
  );
}

// A food to add: icon, name, amount, pills; tap to open it, + to log it as shown (no + in Add ingredient: it would log)
export default function FoodRow({
  name,
  icon,
  imageUrl,
  amount,
  brand,
  restaurant,
  tag,
  nutrients,
  onOpen,
  onQuickAdd,
  busy = false,
  note,
  favorite,
}: {
  name: string;
  icon: string;
  imageUrl?: string | null;
  amount: string;
  brand?: string | null;
  restaurant?: boolean;
  tag?: string | null;
  nutrients: Nutrients;
  onOpen?: () => void; // none: nothing to open (yesterday's estimate has no food behind it)
  onQuickAdd?: QuickAdd;
  busy?: boolean; // being opened (a RecipeHub recipe loading): disabled, "Opening…" for the amount
  favorite?: { on: boolean; toggle: () => void }; // none: can't be starred
  note?: ReactNode; // under the row (a kept copy's "Saved copy from …" with its own button)
}) {
  const quick = useQuickAdd(onQuickAdd ?? (async () => {}));
  return (
    <li className="rounded-2xl bg-pressed">
      <div className="flex items-center gap-2 p-2">
        <button type="button" onClick={onOpen} disabled={busy || !onOpen} className={`flex min-w-0 flex-1 items-center gap-3 rounded-xl px-1 py-1 text-left ${busy ? "opacity-60" : ""}`}>
          <FoodPic icon={icon} imageUrl={imageUrl} />
          <span className="min-w-0 flex-1">
            <span className="flex min-w-0 items-center gap-1.5">
              <span className="truncate font-semibold">{name}</span>
              {tag && <Tag text={tag} />}
            </span>
            <span className="block truncate text-sm text-subtle">
              <span>{busy ? "Opening…" : amount}</span>
              {brand && !busy && <BrandText brand={brand} restaurant={restaurant} />}
            </span>
            <span className="mt-1 block">
              <Pills n={nutrients} />
            </span>
          </span>
        </button>
        {favorite && <FavoriteButton name={name} on={favorite.on} onClick={favorite.toggle} />}
        {onQuickAdd && <QuickAddButton label={`Quick add ${name}`} added={quick.added} onClick={quick.run} />}
      </div>
      {note && <div className="-mt-1 px-4 pb-2">{note}</div>}
      {quick.error && (
        <p role="alert" className="mx-3 mb-2 rounded-xl bg-error-subtle px-3 py-1.5 text-sm text-error">
          {quick.error}
        </p>
      )}
    </li>
  );
}
