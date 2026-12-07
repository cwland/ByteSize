import { useCallback, useEffect, useRef, useState } from "react";
import { api } from "./api";
import type { FoodResult, Portion } from "./types";

// The person's starred foods (the same list the iPhone app uses): database foods, their own foods, recipes, quick meals
export type Favorite = FoodResult & { last?: Portion };

export const byName = <T extends { name: string }>(foods: readonly T[]): T[] => [...foods].sort((a, b) => a.name.localeCompare(b.name, undefined, { sensitivity: "base", numeric: true }));

type Ref = Pick<FoodResult, "kind" | "id" | "baseCacheId">;
// A correction and the database food it corrects count as one food, whichever of them was starred
const baseOf = (f: Ref) => (f.kind === "cache" ? f.id : f.baseCacheId);
const same = (a: Ref, b: Ref) => (a.kind === b.kind && a.id === b.id) || (baseOf(a) !== undefined && baseOf(a) === baseOf(b));

/** A RecipeHub recipe can't be starred (it lives in RecipeHub). */
export const canStar = (f: Ref) => f.kind !== "culury";

export function useFavorites(onError: (e: unknown) => void) {
  const [foods, setFoods] = useState<Favorite[]>([]);
  const now = useRef(foods); // two quick clicks: the second sees what the first did
  const changes = useRef(0);
  const put = useCallback((next: Favorite[]) => setFoods((now.current = next)), []);

  const reload = useCallback(() => {
    const mine = changes.current;
    api<{ foods: Favorite[] }>("GET", "/api/foods/favorites").then(
      (r) => mine === changes.current && put(r.foods), // a star changed while this was loading: keep what it shows
      () => {},
    );
  }, [put]);
  useEffect(reload, [reload]);

  // Shown at once; put back, with the reason, if the server says no
  const queue = useRef(Promise.resolve());
  const toggle = (food: Favorite) => {
    changes.current++;
    const before = now.current;
    const stored = before.filter((f) => same(f, food));
    put(stored.length ? before.filter((f) => !same(f, food)) : [food, ...before]);
    const refs = new Set([...stored, food].flatMap((f) => [`${f.kind}/${f.id}`, ...(f.baseCacheId ? [`cache/${f.baseCacheId}`] : [])]));
    queue.current = queue.current.then(async () => {
      try {
        if (stored.length) for (const ref of refs) await api("DELETE", `/api/foods/favorites/${ref}`);
        else await api("PUT", "/api/foods/favorites", { food: { kind: food.kind, id: food.id } });
      } catch (e) {
        const others = now.current.filter((f) => !same(f, food));
        put(stored.length ? [...stored, ...others] : others);
        onError(e);
      }
    });
  };

  return { foods, isOn: (food: Ref) => foods.some((f) => same(f, food)), toggle, reload };
}
