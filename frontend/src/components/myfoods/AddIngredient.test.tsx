import { describe, expect, it } from "vitest";
import { screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import RecipeEditor from "./RecipeEditor";
import { fakeServer } from "../../test/fakeServer";
import { renderWithSession } from "../../test/renderWithSession";
import { culuryOff, dayJson, restaurantRoutes, settingsMe } from "../../test/fixtures";
import { banana, beef, breakfastDetail, breakfastMeal, chili } from "../../test/myFoodsFixtures";

// CR-3 (2026-12-15): Add ingredient is Add food for a recipe: the search (or a barcode), Photo, Describe it and
// the tabs, with no meal and no + (they log). A food goes in after Choose an amount; a quick meal puts in its
// foods; Describe's foods are saved as yours first. Nothing is logged to the day.

const last = { servingIndex: 0, unit: "serving", quantity: 1, fraction: 1 };
const aiFood = (name: string, label: string, grams: number, calories: number) => ({
  name,
  brand: null,
  icon: "🍽️",
  barcode: null,
  servings: [{ label, grams }],
  nutrients: { calories },
  aiFields: ["calories"],
  imageUrl: null,
  override: false,
  source: "ai",
  category: "",
});

function open(routes: Record<string, (b: any, path: string) => unknown> = {}) {
  let nextId = 600;
  const server = fakeServer({
    ...culuryOff,
    ...restaurantRoutes,
    "GET /api/settings/me": () => settingsMe,
    "GET /api/day/:date": () => dayJson(),
    "GET /api/foods/recent": () => ({ foods: [{ ...banana, last }, { ...chili, last }] }),
    "GET /api/foods/same-as-yesterday": () => ({ foods: [] }),
    "GET /api/foods/favorites": () => ({ foods: [] }),
    "GET /api/my-foods": (_b, path) => ({ foods: path.includes("kind=meals") ? [breakfastMeal] : [] }),
    "GET /api/my-foods/:id": () => ({ food: breakfastDetail }),
    "GET /api/foods/barcode/:code": () => ({ code: "0012345678905", food: beef }),
    "POST /api/ai/estimate-items": () => ({ items: [{ food: aiFood("Egg, fried", "1 large egg", 46, 90), servingIndex: 0, quantity: 2 }, { food: aiFood("Toast", "1 slice", 30, 80), servingIndex: 0, quantity: 1 }], mealName: null, assumed: false }),
    "POST /api/my-foods": (b) => ({ food: { kind: "user_food", id: ++nextId, name: b.name, brand: b.brand, icon: "🍽️", barcode: null, servings: b.servings, nutrients: b.nutrients, aiFields: b.aiFields, imageUrl: null, override: false, source: "mine", foodKind: "custom" } }),
    ...routes,
  });
  // Editing the recipe Chili (id 32): it can't go into itself
  renderWithSession(<RecipeEditor onDone={() => {}} onBack={() => {}} />);
  return server;
}
const sheet = () => screen.getByRole("dialog", { name: "Add ingredient" });
const ingredients = () => screen.getByRole("list", { name: "Ingredients" });
const logged = (server: ReturnType<typeof fakeServer>) => server.writes().filter((w) => w.path.startsWith("/api/log"));

async function openPicker(user: ReturnType<typeof userEvent.setup>) {
  await user.click(screen.getByRole("button", { name: "Add ingredient" }));
  return sheet();
}

describe("Add ingredient works like Add food (CR-3)", () => {
  it("has the search, Photo, Describe it and the five tabs, and no meal or +", async () => {
    open();
    const user = userEvent.setup();
    const s = await openPicker(user);
    expect(within(s).getByRole("searchbox", { name: "Search foods" })).toBeInTheDocument();
    expect(within(s).getByRole("button", { name: "Photo" })).toBeInTheDocument();
    expect(within(s).getByRole("button", { name: "Barcode" })).toBeInTheDocument();
    expect(within(s).getByRole("button", { name: "Describe it" })).toBeInTheDocument();
    expect(within(within(s).getByRole("group", { name: "Show" })).getAllByRole("button").map((b) => b.textContent)).toEqual(["Recents", "Favorites", "Quick meals", "Recipes", "My Foods"]);
    expect(within(s).queryByRole("combobox", { name: /meal/i })).toBeNull();
    expect(within(s).queryByRole("button", { name: "Meal plan" })).toBeNull();
    await within(s).findByRole("region", { name: "Recently tracked" });
    expect(within(s).queryAllByRole("button", { name: /^Quick add / })).toEqual([]);
  });

  it("a food from Recents goes in after Choose an amount, without searching", async () => {
    const server = open();
    const user = userEvent.setup();
    const s = await openPicker(user);
    const recents = await within(s).findByRole("region", { name: "Recently tracked" });
    await user.click(within(recents).getByRole("button", { name: /^Banana/ }));
    expect(within(sheet()).getByRole("heading", { name: "Choose an amount" })).toBeInTheDocument();
    await user.click(within(sheet()).getByRole("button", { name: "Add" }));
    await waitFor(() => expect(screen.queryByRole("dialog", { name: "Add ingredient" })).toBeNull());
    expect(within(ingredients()).getByText("Banana")).toBeInTheDocument();
    expect(logged(server)).toEqual([]);
  });

  it("a barcode's food goes in after its amount", async () => {
    open();
    const user = userEvent.setup();
    const s = await openPicker(user);
    await user.click(within(s).getByRole("button", { name: "Barcode" }));
    await user.type(within(s).getByRole("textbox", { name: "Barcode number" }), "0012345678905");
    await user.click(await within(s).findByRole("button", { name: /^Ground beef/ }));
    await user.click(within(sheet()).getByRole("button", { name: "Add" }));
    await waitFor(() => expect(within(ingredients()).getByText("Ground beef 85%")).toBeInTheDocument());
  });

  it("a quick meal puts in its foods at their saved amounts", async () => {
    const server = open();
    const user = userEvent.setup();
    const s = await openPicker(user);
    await user.click(within(within(s).getByRole("group", { name: "Show" })).getByRole("button", { name: "Quick meals" }));
    await user.click(await within(s).findByRole("button", { name: /^Usual breakfast/ }));
    await waitFor(() => expect(screen.queryByRole("dialog", { name: "Add ingredient" })).toBeNull());
    expect(within(ingredients()).getAllByRole("listitem")).toHaveLength(breakfastDetail.items.length);
    expect(within(ingredients()).getByText("Banana")).toBeInTheDocument();
    expect(logged(server)).toEqual([]);
  });

  it("Describe it: the checked foods are saved as yours and go in at the amounts in the list", async () => {
    const server = open();
    const user = userEvent.setup();
    const s = await openPicker(user);
    await user.click(within(s).getByRole("button", { name: "Describe it" }));
    await user.type(within(sheet()).getByRole("textbox", { name: "Describe the food" }), "2 fried eggs and toast");
    await user.click(within(sheet()).getByRole("button", { name: "Estimate" }));
    await user.click(await within(sheet()).findByRole("button", { name: "Add 2 foods" }));
    await waitFor(() => expect(screen.queryByRole("dialog", { name: "Add ingredient" })).toBeNull());
    const saved = server.writes().filter((w) => w.path === "/api/my-foods");
    expect(saved.map((w) => w.body.name)).toEqual(["Egg, fried", "Toast"]);
    expect(saved[0].body.aiFields).toEqual(["calories"]);
    expect(within(ingredients()).getByText("Egg, fried")).toBeInTheDocument();
    expect(within(ingredients()).getByText(/^2 large egg/)).toBeInTheDocument(); // the amount set in the list
    expect(logged(server)).toEqual([]);
  });

  it("search shows what can go in: your foods and other recipes", async () => {
    open({
      "GET /api/foods/search": () => ({ groups: [{ source: "mine", label: "My foods", foods: [beef, chili] }], errors: [], searched: ["mine"] }),
    });
    const user = userEvent.setup();
    const s = await openPicker(user);
    await user.type(within(s).getByRole("searchbox", { name: "Search foods" }), "chili");
    expect(await within(s).findByRole("button", { name: /^Ground beef/ })).toBeInTheDocument();
    expect(within(s).getByRole("button", { name: /^Chili/ })).toBeInTheDocument(); // another recipe can go in a new one
  });
});
