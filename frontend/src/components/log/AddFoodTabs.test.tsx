import { describe, expect, it } from "vitest";
import { screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import AddFoodSheet from "./AddFoodSheet";
import { fakeServer } from "../../test/fakeServer";
import { renderWithSession } from "../../test/renderWithSession";
import { barFood, culuryOff, dayJson, entryJson, restaurantRoutes } from "../../test/fixtures";
import { breakfastMeal } from "../../test/myFoodsFixtures";

// 2026-12-07 design: Recents · Favorites · Quick meals on Add food, and a star on every food
const last = { servingIndex: 0, unit: "serving", quantity: 1, fraction: 1 };
const food = (id: number, name: string, over = {}) => ({ ...barFood, id, name, brand: null, barcode: null, last, ...over });

function open(routes: Record<string, (b: any, path: string) => unknown> = {}) {
  const server = fakeServer({
    ...culuryOff,
    ...restaurantRoutes,
    "GET /api/day/:date": () => dayJson(),
    "GET /api/foods/recent": () => ({ foods: [food(3, "Yogurt"), food(1, "apple"), food(2, "Banana")] }),
    "GET /api/foods/same-as-yesterday": () => ({ foods: [] }),
    "GET /api/foods/favorites": () => ({ foods: [food(9, "Prunes"), food(2, "Banana")] }),
    "PUT /api/foods/favorites": () => ({ refs: [] }),
    "DELETE /api/foods/favorites/:kind/:id": () => ({ refs: [] }),
    "GET /api/my-foods": () => ({ foods: [breakfastMeal] }),
    ...routes,
  });
  renderWithSession(<AddFoodSheet day="2026-11-16" meal="lunch" onClose={() => {}} />);
  return server;
}
const names = (region: HTMLElement) => within(region).getAllByRole("button", { name: /^Quick add / }).map((b) => b.getAttribute("aria-label")!.replace("Quick add ", ""));
const tab = (name: string) => within(screen.getByRole("group", { name: "Show" })).getByRole("button", { name });

describe("Add food: Recents, Favorites, Quick meals", () => {
  it("opens on Recents, in A–Z order", async () => {
    open();
    expect(names(await screen.findByRole("region", { name: "Recently tracked" }))).toEqual(["apple", "Banana", "Yogurt"]);
    expect(tab("Recents")).toHaveAttribute("aria-pressed", "true");
    expect(screen.queryByRole("region", { name: "Favorites" })).not.toBeInTheDocument();
  });

  it("Favorites lists the starred foods A–Z in place of the recents", async () => {
    open();
    await userEvent.setup().click(tab("Favorites"));
    expect(names(await screen.findByRole("region", { name: "Favorites" }))).toEqual(["Banana", "Prunes"]);
    expect(screen.queryByRole("region", { name: "Recently tracked" })).not.toBeInTheDocument();
  });

  it("Favorites with none says how to add one", async () => {
    open({ "GET /api/foods/favorites": () => ({ foods: [] }) });
    await userEvent.setup().click(tab("Favorites"));
    expect(await screen.findByText("Tap the star on any food to keep it here.")).toBeInTheDocument();
  });

  it("Quick meals lists them, and + logs the whole meal", async () => {
    const server = open({ "POST /api/log/meal": () => ({ entries: [] }) });
    const user = userEvent.setup();
    await user.click(tab("Quick meals"));
    const region = await screen.findByRole("region", { name: "Quick meals" });
    expect(server.sent.some((s) => s.path === "/api/my-foods?kind=meals&sort=az")).toBe(true);
    await user.click(within(region).getByRole("button", { name: "Quick add Usual breakfast" }));
    await waitFor(() => expect(server.writes()).toContainEqual(expect.objectContaining({ path: "/api/log/meal", body: { day: "2026-11-16", meal: "lunch", foodId: breakfastMeal.id } })));
  });

  it("one click stars a food, another takes it off", async () => {
    const server = open();
    const user = userEvent.setup();
    await user.click(await screen.findByRole("button", { name: "Add apple to favorites" }));
    await user.click(await screen.findByRole("button", { name: "Remove apple from favorites" }));
    expect(await screen.findByRole("button", { name: "Add apple to favorites" })).toBeInTheDocument();
    expect(server.writes().map((w) => [w.method, w.path, w.body])).toEqual([
      ["PUT", "/api/foods/favorites", { food: { kind: "cache", id: 1 } }],
      ["DELETE", "/api/foods/favorites/cache/1", undefined],
    ]);
  });

  it("a star the server refuses goes back, and says why", async () => {
    open({ "PUT /api/foods/favorites": () => ({ status: 500, json: { error: "Database is down" } }) });
    await userEvent.setup().click(await screen.findByRole("button", { name: "Add apple to favorites" }));
    expect(await screen.findByText(/Database is down|went wrong/)).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Add apple to favorites" })).toBeInTheDocument();
  });

  it("a correction of a starred database food is starred too, and comes off however it's stored", async () => {
    const fixed = food(50, "Banana (mine)", { kind: "user_food", foodKind: "override", baseCacheId: 2 });
    const server = open({ "GET /api/foods/recent": () => ({ foods: [fixed] }) });
    await userEvent.setup().click(await screen.findByRole("button", { name: "Remove Banana (mine) from favorites" }));
    await waitFor(() => expect(server.writes().map((w) => w.path).sort()).toEqual(["/api/foods/favorites/cache/2", "/api/foods/favorites/user_food/50"]));
  });

  it("Same as yesterday: each food on its own row, A–Z, with its own + and Add all", async () => {
    const entries = [entryJson({ id: 7, day: "2026-11-15", meal: "lunch", name: "Toast", sourceRef: "cache:70" }), entryJson({ id: 8, day: "2026-11-15", meal: "lunch", name: "Egg", sourceRef: null })];
    const server = open({
      "GET /api/day/:date": (_b, path) => (path.endsWith("2026-11-15") ? dayJson({ day: "2026-11-15", entries }) : dayJson()),
      "GET /api/foods/same-as-yesterday": () => ({ foods: [food(70, "Toast")] }),
      "POST /api/log/move": () => ({ entries: [] }),
    });
    const user = userEvent.setup();
    const region = await screen.findByRole("region", { name: "Same as yesterday?" });
    expect(within(region).getAllByRole("listitem").map((li) => within(li).getByRole("button", { name: /^Quick add / }).getAttribute("aria-label"))).toEqual(["Quick add Egg", "Quick add Toast"]);
    await user.click(within(region).getByRole("button", { name: "Quick add Egg" }));
    await waitFor(() => expect(server.writes().at(-1)).toMatchObject({ path: "/api/log/move", body: { ids: [8], day: "2026-11-16", meal: "lunch", copy: true } }));
    expect(await within(region).findByRole("button", { name: "Add Toast to favorites" })).toBeInTheDocument();
    expect(within(region).queryByRole("button", { name: "Add Egg to favorites" })).not.toBeInTheDocument(); // an estimate: no food behind it
  });

  // CR-2 (2026-12-15), as on the iPhone: Recipes and My Foods in a row of chips that scrolls sideways
  it("the tabs run Recents, Favorites, Quick meals, Recipes, My Foods", async () => {
    open();
    await screen.findByRole("region", { name: "Recently tracked" });
    expect(within(screen.getByRole("group", { name: "Show" })).getAllByRole("button").map((b) => b.textContent)).toEqual(["Recents", "Favorites", "Quick meals", "Recipes", "My Foods"]);
  });

  it("Recipes lists your saved recipes A–Z, and + logs one", async () => {
    const recipe = (id: number, name: string) => food(id, name, { kind: "user_food", foodKind: "recipe" });
    const server = open({
      "GET /api/my-foods": (_b, path) => ({ foods: path.includes("kind=recipes") ? [recipe(61, "Granola with Yoghurt"), recipe(60, "Chili")] : [breakfastMeal] }),
      "POST /api/log": () => ({ entry: entryJson() }),
    });
    const user = userEvent.setup();
    await user.click(tab("Recipes"));
    const region = await screen.findByRole("region", { name: "Recipes" });
    expect(names(region)).toEqual(["Chili", "Granola with Yoghurt"]);
    expect(server.sent.some((s) => s.path === "/api/my-foods?kind=recipes&sort=az")).toBe(true);
    await user.click(within(region).getByRole("button", { name: "Quick add Chili" }));
    await waitFor(() => expect(server.writes().at(-1)).toMatchObject({ path: "/api/log", body: { meal: "lunch", food: { kind: "user_food", id: 60 } } }));
  });

  it("My Foods lists the foods you made, not corrections", async () => {
    const server = open({
      "GET /api/my-foods": (_b, path) => ({
        foods: path.includes("kind=foods")
          ? [food(71, "Protein bar", { kind: "user_food", foodKind: "custom" }), food(72, "Banana (mine)", { kind: "user_food", foodKind: "override" }), food(70, "Oat bake", { kind: "user_food", foodKind: "custom" })]
          : [breakfastMeal],
      }),
    });
    await userEvent.setup().click(tab("My Foods"));
    expect(names(await screen.findByRole("region", { name: "My Foods" }))).toEqual(["Oat bake", "Protein bar"]);
    expect(server.sent.some((s) => s.path === "/api/my-foods?kind=foods&sort=az")).toBe(true);
  });

  it("Recipes and My Foods with none say where to make one", async () => {
    open({ "GET /api/my-foods": () => ({ foods: [] }) });
    const user = userEvent.setup();
    await user.click(tab("Recipes"));
    expect(await screen.findByText("No recipes yet. Make one in My Foods.")).toBeInTheDocument();
    await user.click(tab("My Foods"));
    expect(await screen.findByText("No foods yet. Make one in My Foods.")).toBeInTheDocument();
  });

  it("a search takes the tabs' place", async () => {
    open({ "GET /api/foods/search": () => ({ groups: [{ source: "off", label: "Open Food Facts", foods: [food(5, "Oats")] }], errors: [], searched: ["off"] }) });
    await userEvent.setup().type(screen.getByRole("searchbox", { name: "Search foods" }), "oats");
    expect(await screen.findByRole("button", { name: "Add Oats to favorites" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Recents" })).not.toBeInTheDocument();
  });
});
