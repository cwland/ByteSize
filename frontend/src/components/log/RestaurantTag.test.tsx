import { cleanup, render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import FoodRow from "./FoodRow";
import MealCard from "./MealCard";
import EditEntrySheet from "./EditEntrySheet";
import { fakeServer } from "../../test/fakeServer";
import type { LogEntry } from "../../types";

// Restaurant tags (2026-11-25 §3, Option B): a restaurant's name shows as a teal tag with a fork, in search
// results and the food log; other brands stay plain grey text.
const entry = (over: Partial<LogEntry> = {}): LogEntry => ({
  id: 1, day: "2026-11-25", meal: "dinner", name: "Kung Pao Chicken", brand: "Panda Express", icon: "🍗", imageUrl: null,
  servingIndex: 0, unit: "serving", quantity: 2, fraction: 1, servings: [{ label: "1 serving", grams: 160 }],
  nutrients: { calories: 640 }, aiEstimated: false, source: "cache", sourceRef: "cache:5", restaurant: true, ...over,
});
const meal = (entries: LogEntry[]) => (
  <MealCard meal="dinner" entries={entries} totals={{ calories: 0, protein_g: 0, carbs_g: 0, fat_g: 0, fiber_g: 0 } as never} units="imperial"
    selecting={false} selected={new Set()} onAdd={() => {}} onOpen={() => {}} onToggle={() => {}} onLongPress={() => {}} />
);

describe("restaurant tag", () => {
  it("a search result from a restaurant shows its name as a tag", () => {
    render(<ul><FoodRow name="Kung Pao Chicken" icon="🍗" amount="1 serving" brand="Panda Express" restaurant nutrients={{ calories: 290 }} onOpen={() => {}} onQuickAdd={async () => {}} /></ul>);
    const tag = screen.getByTitle("Restaurant: Panda Express");
    expect(tag).toHaveTextContent("Panda Express");
  });

  it("a grocery brand stays plain text", () => {
    render(<ul><FoodRow name="Kung Pao Bowl" icon="🥡" amount="1 cup" brand="Trader Joe's" restaurant={false} nutrients={{ calories: 280 }} onOpen={() => {}} onQuickAdd={async () => {}} /></ul>);
    expect(screen.queryByTitle(/^Restaurant:/)).toBeNull();
    expect(screen.getByText(/Trader Joe's/)).toBeInTheDocument();
  });

  it("food log rows show the brand: a tag for a restaurant, plain for others", () => {
    render(meal([entry(), entry({ id: 2, name: "Light Sour Cream", brand: "Daisy", restaurant: false }), entry({ id: 3, name: "Cucumber Salad", brand: null, restaurant: false })]));
    expect(screen.getByTitle("Restaurant: Panda Express")).toBeInTheDocument();
    expect(screen.getByText(/Daisy/)).toBeInTheDocument();
    expect(screen.getAllByTitle(/^Restaurant:/)).toHaveLength(1);
  });
});

describe("marking a brand from Edit entry", () => {
  const edit = (over: Partial<LogEntry>) => render(<EditEntrySheet entry={entry(over)} onClose={() => {}} onMove={() => {}} onDelete={() => {}} />);

  it("Edit entry has a restaurant switch that goes on, off and on again", async () => {
    const server = fakeServer({ "PUT /api/restaurant-brands": (b) => ({ ...b, key: "joes diner" }) });
    edit({ name: "Smash Burger", brand: "Joe's Diner", restaurant: false });
    const user = userEvent.setup();
    const sw = screen.getByRole("switch", { name: "Joe's Diner is a restaurant" });
    expect(sw).toHaveAttribute("aria-checked", "false");
    for (const on of ["true", "false", "true"]) {
      await user.click(sw);
      await waitFor(() => expect(sw).toHaveAttribute("aria-checked", on));
      await waitFor(() => expect(sw).toBeEnabled());
      expect(screen.queryByTitle("Restaurant: Joe's Diner") !== null).toBe(on === "true"); // the tag follows
    }
    expect(server.writes().map((w) => w.body)).toEqual([true, false, true].map((restaurant) => ({ brand: "Joe's Diner", restaurant })));
  });

  it("a switch the server refuses goes back, and says why", async () => {
    fakeServer({ "PUT /api/restaurant-brands": () => ({ status: 500, json: { error: "Database is down" } }) });
    edit({ restaurant: true });
    await userEvent.setup().click(screen.getByRole("switch", { name: "Panda Express is a restaurant" }));
    expect(await screen.findByText(/Database is down|went wrong/)).toBeInTheDocument();
    expect(screen.getByRole("switch", { name: "Panda Express is a restaurant" })).toHaveAttribute("aria-checked", "true");
  });

  it("no brand, no switch", () => {
    fakeServer({});
    edit({ brand: null, restaurant: false });
    expect(screen.queryByRole("switch")).toBeNull();
  });

  it("Edit entry has the star; an estimate (no food behind it) doesn't", async () => {
    const server = fakeServer({ "GET /api/foods/favorites": () => ({ foods: [] }), "PUT /api/foods/favorites": () => ({ refs: [] }) });
    edit({});
    await userEvent.setup().click(screen.getByRole("button", { name: "Add Kung Pao Chicken to favorites" }));
    expect(await screen.findByRole("button", { name: "Remove Kung Pao Chicken from favorites" })).toBeInTheDocument();
    expect(server.writes()[0].body).toEqual({ food: { kind: "cache", id: 5 } });
    cleanup();
    edit({ sourceRef: null });
    expect(screen.queryByRole("button", { name: /favorites/ })).toBeNull();
  });

  it("Edit entry shows the restaurant tag under the food's name", () => {
    render(<EditEntrySheet entry={entry()} onClose={() => {}} onMove={() => {}} onDelete={() => {}} />);
    expect(screen.getByTitle("Restaurant: Panda Express")).toBeInTheDocument();
  });

  it("the light teal reads at 4.5:1 or better on its 15% tint over the lightest backgrounds", () => {
    const css = readFileSync("src/index.css", "utf8") // tests run from frontend/;
    const light = /--color-restaurant:\s*light-dark\((#[0-9a-f]{6})/i.exec(css)![1];
    const rgb = (h: string) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16));
    const lum = (c: number[]) => {
      const f = (v: number) => ((v /= 255) <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);
      return 0.2126 * f(c[0]) + 0.7152 * f(c[1]) + 0.0722 * f(c[2]);
    };
    for (const bg of ["#ffffff", "#f4f4f6", "#ececf0"]) {
      const tint = rgb(light).map((v, i) => v * 0.15 + rgb(bg)[i] * 0.85);
      const [a, b] = [lum(rgb(light)), lum(tint)].sort((x, y) => y - x);
      expect((a + 0.05) / (b + 0.05), bg).toBeGreaterThanOrEqual(4.5);
    }
  });
});
