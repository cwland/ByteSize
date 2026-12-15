import AddFoodSheet from "../log/AddFoodSheet";
import { useSettingsMe } from "../../day";
import { mealFor } from "../../meals";
import { todayIn } from "../../selectedDay";
import { useSession } from "../../session";
import type { FoodResult } from "../../types";
import type { EditItem } from "./items";

// Add ingredient / Add food in the recipe and quick meal editors (CR-3, 2026-12-15): Add food itself, for the recipe
// (as on the iPhone): its Recents are today's meal of the moment, as the + would open it.
export default function AddIngredientSheet({ title, allowed, onAdd, onClose }: { title: string; allowed: (f: FoodResult) => boolean; onAdd: (items: EditItem[]) => void; onClose: () => void }) {
  const { user } = useSession();
  const settings = useSettingsMe();
  return (
    <AddFoodSheet
      day={todayIn(user.timezone)}
      meal={mealFor(user.timezone, new Date(), settings.mealWindows)}
      onClose={onClose}
      ingredient={{ title, allowed, onAdd }}
    />
  );
}
