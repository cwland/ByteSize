import { useState } from "react";
import { ArrowRightLeft, Copy, Trash2 } from "lucide-react";
import { api } from "../../api";
import { notifyDayChanged } from "../../day";
import { useFavorites } from "../../favorites";
import { amountFactor } from "../../nutrition";
import type { FoodResult, LogEntry, Nutrients } from "../../types";
import FoodDetail from "./FoodDetail";
import { FavoriteButton } from "./FoodRow";
import { Sheet } from "../ui/Sheet";
import { Notice, errorMsg, type Msg } from "../ui/Notice";
import { Toggle } from "../ui/Toggle";

// What one base serving of a logged food has (entries keep the scaled numbers; the preview needs per-serving)
function perServing(e: LogEntry): Nutrients {
  try {
    const f = amountFactor(e.servings, e.servingIndex, e.unit, e.quantity) * e.fraction;
    if (!(f > 0)) return e.nutrients;
    return Object.fromEntries(Object.entries(e.nutrients).map(([k, v]) => [k, (v as number) / f]));
  } catch {
    return e.nutrients;
  }
}

// The food a logged entry came from, enough to star it; none for an AI estimate, water or a RecipeHub recipe
function foodOf(e: LogEntry): FoodResult | null {
  const ref = /^(cache|user_food):(\d+)$/.exec(e.sourceRef ?? "");
  if (!ref) return null;
  const mine = ref[1] === "user_food";
  return { kind: mine ? "user_food" : "cache", id: Number(ref[2]), name: e.name, brand: e.brand, icon: e.icon, barcode: null, servings: e.servings, nutrients: perServing(e), aiFields: [], imageUrl: e.imageUrl, override: false, source: mine ? "mine" : "off", foodKind: "custom" };
}

// Edit entry: change a logged food's portion (Save at the bottom). Move, Copy and Delete are icons in the
// title row, left of the X (§28); Delete still asks before deleting.
// bank: the weekly workout bank's balance when the day is on it (§40b: a Treat switch), else none
export default function EditEntrySheet({ entry, onClose, onMove, onDelete, bank = null }: { entry: LogEntry; onClose: () => void; onMove: (copy: boolean) => void; onDelete: () => void; bank?: number | null }) {
  const icon = (label: string, el: JSX.Element, onClick: () => void, className = "text-subtle hover:text-ink") => (
    <button type="button" aria-label={label} title={label} onClick={onClick} className={`flex size-11 shrink-0 items-center justify-center rounded-full hover:bg-pressed ${className}`}>
      {el}
    </button>
  );
  // Restaurant tags: the person's own say on this brand (a switch, for every food of the brand)
  const [restaurant, setRestaurant] = useState(!!entry.restaurant);
  const [markMsg, setMarkMsg] = useState<Msg>(null);
  const [marking, setMarking] = useState(false);
  const favorites = useFavorites((e) => setMarkMsg(errorMsg(e)));
  const food = foodOf(entry);
  async function mark(brand: string, on: boolean) {
    setMarkMsg(null);
    setMarking(true);
    setRestaurant(on); // shown at once; back if the server says no
    try {
      await api("PUT", "/api/restaurant-brands", { brand, restaurant: on });
      notifyDayChanged();
    } catch (err) {
      setRestaurant(!on);
      setMarkMsg(errorMsg(err));
    } finally {
      setMarking(false);
    }
  }
  const heading = (
    <div className="flex items-center gap-1">
      <h2 className="flex-1 truncate text-lg font-bold">Edit entry</h2>
      {food && <FavoriteButton name={entry.name} on={favorites.isOn(food)} onClick={() => favorites.toggle(food)} />}
      {icon("Move to another meal or day", <ArrowRightLeft aria-hidden="true" className="size-5" />, () => onMove(false))}
      {icon("Copy", <Copy aria-hidden="true" className="size-5" />, () => onMove(true))}
      {icon("Delete", <Trash2 aria-hidden="true" className="size-5" />, onDelete, "text-error")}
    </div>
  );
  return (
    <Sheet label="Edit portion" heading={heading} onClose={onClose}>
      <Notice msg={markMsg} />
      {entry.brand && (
        <div className="mb-3 flex items-center justify-between gap-3 rounded-2xl border border-line px-4 py-2.5">
          <div className="min-w-0">
            <p className="font-semibold">Restaurant</p>
            <p className="truncate text-sm text-subtle">For everything from {entry.brand}</p>
          </div>
          <Toggle label={`${entry.brand} is a restaurant`} checked={restaurant} disabled={marking} onChange={(on) => void mark(entry.brand!, on)} />
        </div>
      )}
      <FoodDetail
        food={{ name: entry.name, brand: entry.brand, restaurant, icon: entry.icon, imageUrl: entry.imageUrl, servings: entry.servings, nutrients: perServing(entry) }}
        initial={{ servingIndex: entry.servingIndex, unit: entry.unit, quantity: entry.quantity, fraction: entry.fraction }}
        submitLabel="Save"
        treat={bank !== null || entry.treat ? { initial: !!entry.treat, bank: bank ?? 0 } : undefined}
        onSubmit={async (p, treat) => {
          await api("PATCH", `/api/log/${entry.id}`, bank !== null || entry.treat ? { ...p, treat } : p);
          notifyDayChanged();
          onClose();
        }}
      />
    </Sheet>
  );
}
