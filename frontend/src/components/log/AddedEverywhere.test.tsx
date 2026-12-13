import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import AddedToast from "../ui/AddedToast";
import userEvent from "@testing-library/user-event";
import FoodHost from "../../test/FoodHost";
import AddFoodSheet from "./AddFoodSheet";
import { SelectedDayProvider } from "../../selectedDay";
import { fakeServer } from "../../test/fakeServer";
import { renderWithSession } from "../../test/renderWithSession";
import { barFood, culuryOff, dayJson, entryJson, restaurantRoutes, settingsMe } from "../../test/fixtures";
import { onAdded } from "../../added";

// 2026-12-01: every way of adding food says "Added to <Meal>" (the pill in the app shell listens for it), and the
// big add buttons read "Add to <Meal>". A failed add says nothing of the kind.

let seen: string[] = [];
let stop = () => {};
beforeEach(() => {
  vi.useFakeTimers({ toFake: ["Date"] });
  vi.setSystemTime(new Date("2026-11-16T19:00:00Z"));
  seen = [];
  stop = onAdded((t) => seen.push(t));
});
afterEach(() => {
  stop();
  vi.useRealTimers();
});

const last = { servingIndex: 1, unit: "serving", quantity: 1, fraction: 1 };

function open(routes: Record<string, (b: any, path: string) => unknown> = {}) {
  const server = fakeServer({
    ...culuryOff,
    "GET /api/day/:date": () => dayJson(),
    "GET /api/settings/me": () => settingsMe,
    "GET /api/foods/recent": () => ({ foods: [{ ...barFood, last }] }),
    "GET /api/foods/search": () => ({ groups: [{ source: "off", label: "Open Food Facts", foods: [barFood] }], errors: [], searched: ["off"] }),
    ...restaurantRoutes,
    "POST /api/log": (b) => ({ entry: { id: 3, ...b } }),
    ...routes,
  });
  renderWithSession(
    <SelectedDayProvider timeZone="America/Denver">
      <FoodHost />
    </SelectedDayProvider>,
  );
  return server;
}
async function openSnacks(user: ReturnType<typeof userEvent.setup>) {
  const card = await screen.findByRole("region", { name: "Snacks" });
  await user.click(within(card).getByRole("button", { name: "Add Food" }));
  return screen.getByRole("dialog", { name: "Add food to Snacks" });
}

describe("Added, everywhere food is added", () => {
  it("the + on a recent food says Added to Snacks", async () => {
    open();
    const user = userEvent.setup();
    const sheet = await openSnacks(user);
    const recents = await within(sheet).findByRole("region", { name: "Recently tracked" });
    const plus = within(recents).getByRole("button", { name: "Quick add Peanut butter bar" });
    expect(plus.className).toContain("size-11"); // a 44 px target, the same as the iPhone's
    await user.click(plus);
    await waitFor(() => expect(seen).toEqual(["Added to Snacks"]));
  });

  it("Track food's button reads Add to Snacks, and adding says so", async () => {
    open();
    const user = userEvent.setup();
    const sheet = await openSnacks(user);
    const recents = await within(sheet).findByRole("region", { name: "Recently tracked" });
    await user.click(within(recents).getByRole("button", { name: /^Peanut butter bar/ }));
    expect(within(sheet).queryByRole("button", { name: "Track" })).toBeNull();
    await user.click(within(sheet).getByRole("button", { name: "Add to Snacks" }));
    await waitFor(() => expect(seen).toEqual(["Added to Snacks"]));
  });

  it("Same as yesterday adds all of them and says how many", async () => {
    open({
      "GET /api/foods/recent": () => ({ foods: [] }),
      "GET /api/day/:date": (_b, path) =>
        path.endsWith("2026-11-15")
          ? dayJson({ day: "2026-11-15", entries: [entryJson({ id: 7, day: "2026-11-15", name: "Toast" }), entryJson({ id: 8, day: "2026-11-15", name: "Egg" })] })
          : dayJson(),
      "POST /api/log/move": () => ({ entries: [] }),
    });
    const user = userEvent.setup();
    const card0 = await screen.findByRole("region", { name: "Breakfast" });
    await user.click(within(card0).getByRole("button", { name: "Add Food" }));
    const sheet = screen.getByRole("dialog", { name: "Add food to Breakfast" });
    const card = await within(sheet).findByRole("region", { name: "Same as yesterday?" });
    await user.click(within(card).getByRole("button", { name: "Add all of yesterday's Breakfast" }));
    await waitFor(() => expect(seen).toEqual(["Added 2 to Breakfast"]));
  });

  it("an add the server refuses takes its ✓ and Added back and says why (2026-12-13)", async () => {
    open({ "POST /api/log": () => ({ status: 500, json: { error: "Database is down" } }) });
    render(<AddedToast />);
    const user = userEvent.setup();
    const sheet = await openSnacks(user);
    const recents = await within(sheet).findByRole("region", { name: "Recently tracked" });
    await user.click(within(recents).getByRole("button", { name: "Quick add Peanut butter bar" }));
    expect(await within(sheet).findByText(/Database is down|went wrong/)).toBeInTheDocument();
    expect(within(recents).queryByRole("img", { name: "Added" })).toBeNull();
    expect(screen.queryByText("Added to Snacks")).toBeNull();
  });
});

// 2026-12-13: a + says Added the moment it's clicked (the save goes on behind it); a big Add button waits,
// reading "Adding…", and says Added once the server has it
describe("Added at once", () => {
  const never = () => new Promise(() => {}); // a server still working on it

  it("a + shows ✓ and Added to Snacks before the server answers", async () => {
    open({ "POST /api/log": never });
    const user = userEvent.setup();
    const sheet = await openSnacks(user);
    const recents = await within(sheet).findByRole("region", { name: "Recently tracked" });
    await user.click(within(recents).getByRole("button", { name: "Quick add Peanut butter bar" }));
    expect(within(recents).getByRole("img", { name: "Added" })).toBeInTheDocument();
    expect(seen).toEqual(["Added to Snacks"]);
  });

  it("Add all of yesterday's says Added before the server answers", async () => {
    open({
      "GET /api/foods/recent": () => ({ foods: [] }),
      "GET /api/day/:date": (_b, path) =>
        path.endsWith("2026-11-15")
          ? dayJson({ day: "2026-11-15", entries: [entryJson({ id: 7, day: "2026-11-15", name: "Toast" }), entryJson({ id: 8, day: "2026-11-15", name: "Egg" })] })
          : dayJson(),
      "POST /api/log/move": never,
    });
    const user = userEvent.setup();
    const card0 = await screen.findByRole("region", { name: "Breakfast" });
    await user.click(within(card0).getByRole("button", { name: "Add Food" }));
    const sheet = screen.getByRole("dialog", { name: "Add food to Breakfast" });
    const card = await within(sheet).findByRole("region", { name: "Same as yesterday?" });
    await user.click(within(card).getByRole("button", { name: "Add all of yesterday's Breakfast" }));
    expect(seen).toEqual(["Added 2 to Breakfast"]);
  });

  it("the food's Add button reads Adding… until the server answers, then says Added", async () => {
    let answer = (_v: unknown) => {};
    open({ "POST /api/log": (b) => new Promise((r) => (answer = () => r({ entry: { id: 3, ...b } }))) });
    const user = userEvent.setup();
    const sheet = await openSnacks(user);
    const recents = await within(sheet).findByRole("region", { name: "Recently tracked" });
    await user.click(within(recents).getByRole("button", { name: /^Peanut butter bar/ }));
    await user.click(within(sheet).getByRole("button", { name: "Add to Snacks" }));
    expect(within(sheet).getByRole("button", { name: "Adding…" })).toBeDisabled();
    expect(seen).toEqual([]);
    answer(null);
    await waitFor(() => expect(seen).toEqual(["Added to Snacks"]));
  });
});

describe("Restaurants: a + on every menu item", () => {
  const hit = { source: "spoonacular", sourceId: "101", chain: "Chipotle", name: "Chicken Burrito Bowl", calories: 665, cacheId: null, imageUrl: null };
  const bowl = { ...barFood, id: 900, name: "Chicken Burrito Bowl", brand: "Chipotle", barcode: null, servings: [{ label: "1 item" }], nutrients: { calories: 665 }, source: "spoonacular", foodKind: "custom" };

  it("+ fetches the item and adds one to the meal, then says so", async () => {
    const server = fakeServer({
      "GET /api/day/:date": () => dayJson(),
      "GET /api/foods/recent": () => ({ foods: [] }),
      ...restaurantRoutes,
      "GET /api/restaurants/status": () => ({ sources: ["spoonacular"], lookupsLeft: 44, turnedOff: false }),
      "GET /api/restaurants/search": () => ({ items: [hit], lookupsLeft: 40, errors: [] }),
      "POST /api/restaurants/item": () => ({ food: bowl, lookupsLeft: 39 }),
      "POST /api/log": (b) => ({ entry: { id: 3, ...b } }),
    });
    renderWithSession(<AddFoodSheet day="2026-11-16" meal="lunch" onClose={() => {}} />);
    const user = userEvent.setup();
    await user.click(await screen.findByRole("button", { name: "Restaurants" }));
    await user.type(screen.getByRole("searchbox", { name: "Search restaurants" }), "chicken bowl{Enter}");
    await user.click(await screen.findByRole("button", { name: "Quick add Chicken Burrito Bowl" }));
    await waitFor(() => expect(server.sent.find((s) => s.path === "/api/log")?.body).toMatchObject({ meal: "lunch", food: { kind: "cache", id: 900 } }));
    await waitFor(() => expect(seen).toEqual(["Added to Lunch"]));
  });
});
