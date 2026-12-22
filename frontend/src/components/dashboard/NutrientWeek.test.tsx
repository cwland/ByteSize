import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import NutrientWeek from "./NutrientWeek";
import { fakeServer } from "../../test/fakeServer";
import { renderWithSession } from "../../test/renderWithSession";
import { settingsMe } from "../../test/fixtures";
import type { NutrientWeek as Week, StatNutrient } from "../../types";

// GET /api/stats/nutrient-week as the server sends it: the mockup week (Mon Dec 14 – Sun Dec 20, today Saturday Dec 19)
const AVAILABLE: Week["available"] = [
  { nutrient: "calories", avgPerLoggedDay: 1784, status: "in" },
  { nutrient: "protein_g", avgPerLoggedDay: 108, status: "below" },
  { nutrient: "fiber_g", avgPerLoggedDay: 31, status: "above" },
];
const PROTEIN = [124, 98, 131, 115, 108, 72];
const STATUS = ["in", "below", "above", "in", "below", "in"] as const;
const DAYS = ["2026-12-14", "2026-12-15", "2026-12-16", "2026-12-17", "2026-12-18", "2026-12-19", "2026-12-20"];

function weekJson(nutrient: StatNutrient = "calories", over: Partial<Week> = {}): Week {
  const protein = nutrient === "protein_g";
  return {
    weekStart: "2026-12-14",
    weekEnd: "2026-12-20",
    today: "2026-12-19",
    nutrient,
    moreIsFine: nutrient !== "calories",
    range: protein ? { min: 110, max: 130 } : nutrient === "fiber_g" ? { min: 25, max: 35 } : { min: 1500, max: 2000 },
    days: DAYS.map((day, i) => ({
      day,
      logged: i < 6,
      total: i < 6 ? (protein ? PROTEIN[i] : 1700) : 0,
      rangeMin: protein ? 110 : null,
      rangeMax: protein ? 130 : null,
      status: i < 6 ? STATUS[i] : null,
      isToday: i === 5,
    })),
    summary: { avgPerLoggedDay: protein ? 108 : 1784, loggedDays: 6, daysBelow: 2, daysIn: 2, daysAbove: 1 },
    available: AVAILABLE,
    ...over,
  };
}

function show(wide = false, week: (n: StatNutrient) => Week = weekJson) {
  const server = fakeServer({
    "GET /api/stats/nutrient-week": (_b, path) => week(new URL(path, "http://x").searchParams.get("nutrient") as StatNutrient),
    "GET /api/settings/me": () => settingsMe,
  });
  const view = renderWithSession(<NutrientWeek day="2026-12-19" data={null} isToday wide={wide} />, { timezone: "America/Denver" });
  return { server, ...view };
}
const card = () => screen.findByRole("region", { name: "Nutrients this week" });

beforeEach(() => {
  localStorage.clear();
  vi.useFakeTimers({ toFake: ["Date"] });
  vi.setSystemTime(new Date("2026-12-19T19:00:00Z"));
});
afterEach(() => void vi.useRealTimers());

describe("Nutrients this week", () => {
  it("shows a chip per available nutrient, Calories selected first, asking for calories", async () => {
    const { server } = show();
    const c = await card();
    const chips = await within(c).findAllByRole("button", { pressed: true });
    expect(chips.map((b) => b.textContent)).toEqual(["Calories"]);
    expect(within(c).getByRole("button", { name: "Protein", pressed: false })).toBeInTheDocument();
    expect(within(c).getByRole("button", { name: "Fiber", pressed: false })).toBeInTheDocument();
    expect(server.sent.some((r) => r.path === "/api/stats/nutrient-week?day=2026-12-19&nutrient=calories")).toBe(true);
  });

  it("each day's hover name says its status in words, over for calories and above for protein", async () => {
    show();
    const c = await card();
    // calories: Mon in, Tue under, Wed over (all 1,700 in this fixture; the statuses are the server's)
    expect(await within(c).findByRole("button", { name: "Mon: 1,700 calories, in range" })).toBeInTheDocument();
    expect(within(c).getByRole("button", { name: "Tue: 1,700 calories, under" })).toBeInTheDocument();
    expect(within(c).getByRole("button", { name: "Wed: 1,700 calories, over" })).toBeInTheDocument();
    expect(within(c).getByRole("button", { name: "Sun: nothing logged" })).toBeInTheDocument();
    (await within(c).findByRole("button", { name: "Protein" })).click();
    expect(await within(c).findByRole("button", { name: "Wed: 131 g, above" })).toBeInTheDocument();
    expect(within(c).getByRole("button", { name: "Fri: 108 g, under" })).toBeInTheDocument();
  });

  it("the chip row wraps and never scrolls sideways", async () => {
    show();
    const c = await card();
    const row = (await within(c).findByRole("button", { name: "Protein" })).parentElement!;
    expect(row.className).toContain("flex-wrap");
    expect(row.className).not.toContain("overflow-x");
  });

  it("clicking Protein fetches protein and shows its average, range, today and counts", async () => {
    const { server } = show();
    const c = await card();
    await userEvent.click(await within(c).findByRole("button", { name: "Protein" }));
    expect(await within(c).findByText("108 g avg/day")).toBeInTheDocument();
    expect(within(c).getByText("Range 110–130 g · today 72 g so far")).toBeInTheDocument();
    expect(within(c).getByText("2 in range · 2 under · 1 above")).toBeInTheDocument();
    expect(server.sent.some((r) => r.path.includes("nutrient=protein_g"))).toBe(true);
  });

  it("remembers the chip after a remount", async () => {
    const first = show();
    await userEvent.click(await within(await card()).findByRole("button", { name: "Protein" }));
    await screen.findByText("108 g avg/day");
    first.unmount();
    const second = show();
    expect(await screen.findByRole("button", { name: "Protein", pressed: true })).toBeInTheDocument();
    expect(second.server.sent.some((r) => r.path.includes("nutrient=protein_g"))).toBe(true);
    expect(localStorage.getItem("bytesize.nutrientWeekChip")).toBe("protein_g");
  });

  it("falls back to the first chip when the remembered nutrient isn't available", async () => {
    localStorage.setItem("bytesize.nutrientWeekChip", "sodium_mg");
    show(false, (n) => weekJson(n === "calories" ? "calories" : "calories"));
    expect(await screen.findByRole("button", { name: "Calories", pressed: true })).toBeInTheDocument();
  });

  it("leaves out the today part when today isn't logged", async () => {
    show(false, (n) => {
      const w = weekJson(n);
      return { ...w, days: w.days.map((d) => (d.isToday ? { ...d, logged: false, total: 0, status: null } : d)) };
    });
    const c = await card();
    await userEvent.click(await within(c).findByRole("button", { name: "Protein" }));
    expect(await within(c).findByText("Range 110–130 g")).toBeInTheDocument();
  });

  // A limit: a range from 0
  const sodium = (over: Partial<Week> = {}): Week => {
    const w = weekJson("calories");
    return {
      ...w,
      nutrient: "sodium_mg",
      moreIsFine: false,
      range: { min: 0, max: 2300 },
      days: w.days.map((d, i) => ({ ...d, total: i < 6 ? 2400 : 0, status: i < 6 ? (i === 2 ? "above" : "in") : null, missing: i === 1 ? 2 : i === 5 ? 1 : 0 })),
      summary: { avgPerLoggedDay: 2100, loggedDays: 6, daysBelow: 0, daysIn: 4, daysAbove: 1 },
      available: [...AVAILABLE, { nutrient: "fat_g", avgPerLoggedDay: 90, status: "above", missing: 0 }, { nutrient: "sodium_mg", avgPerLoggedDay: 2100, status: "in", missing: 3 }],
      ...over,
    };
  };

  it("a limit reads as under its number, has no Under swatch, and says which foods had no data", async () => {
    localStorage.setItem("bytesize.nutrientWeekChip", "sodium_mg");
    const errors = vi.spyOn(console, "error").mockImplementation(() => {});
    show(true, () => sodium());
    const c = await card();
    expect(await within(c).findByText("2,100 mg avg/day")).toBeInTheDocument();
    expect(within(c).getByText("Under 2,300 mg · today 2,400 mg so far")).toBeInTheDocument();
    expect(within(c).getByText("4 in range · 1 over")).toBeInTheDocument();
    expect(within(c).getByText("3 foods had no sodium data")).toBeInTheDocument();
    expect(within(c).getByRole("button", { name: "Tue: 2,400 mg, in range, 2 foods had no sodium data" })).toBeInTheDocument();
    expect(within(c).getByRole("button", { name: "Wed: 2,400 mg, over" })).toBeInTheDocument();
    expect([...c.querySelectorAll("span[aria-hidden]")].map((s) => s.parentElement!.textContent)).toEqual(["In range", "Over", "Today so far"]);
    // The side list: its status, and that the figure has gaps; over a fat range is a warning, unlike protein
    expect(within(c).getByRole("button", { name: /Sodium 2,100 mg In range 3 foods had no data/ })).toBeInTheDocument();
    expect(within(within(c).getByRole("button", { name: /Fat 90 g Above/ })).getByText("Above").className).toContain("text-error");
    expect(errors.mock.calls.filter((x) => String(x[0]).includes("same key"))).toEqual([]);
    errors.mockRestore();
  });

  it("the wide layout lists every nutrient with its status word; clicking a row selects it", async () => {
    show(true);
    const c = await card();
    const row = await within(c).findByRole("button", { name: /Calories 1,784 cal In range/ });
    expect(within(c).getByRole("button", { name: /Protein 108 g Under/ })).toBeInTheDocument();
    expect(within(c).getByRole("button", { name: /Fiber 31 g Above/ })).toBeInTheDocument();
    await userEvent.click(within(c).getByRole("button", { name: /Fiber 31 g Above/ }));
    expect(await within(c).findAllByRole("button", { name: "Fiber", pressed: true })).toHaveLength(1);
    expect(row).toBeInTheDocument();
  });

  it("legend swatches; side list rows say which is selected; no empty counts line", async () => {
    show(true, (n) => {
      const w = weekJson(n);
      return { ...w, summary: { ...w.summary, daysIn: 0, daysBelow: 0, daysAbove: 0 } };
    });
    const c = await card();
    const row = await within(c).findByRole("button", { name: /Calories 1,784 cal In range/ });
    expect(row).toHaveAttribute("aria-pressed", "true");
    expect(within(c).getByRole("button", { name: /Protein 108 g Under/ })).toHaveAttribute("aria-pressed", "false");
    expect(c.querySelectorAll("span[aria-hidden] ").length).toBe(4);
    expect([...c.querySelectorAll("span[aria-hidden]")].map((s) => s.parentElement!.textContent)).toEqual(["Under", "In range", "Over", "Today so far"]);
    expect(c.querySelector("p.border-t")).toBeNull();
  });

  it("the layout follows the card's own width: a container, and a container-query side-by-side grid (not a viewport sm:)", async () => {
    show(true);
    const c = await card();
    await within(c).findByRole("button", { name: /Calories 1,784 cal In range/ });
    expect(c.className).toContain("@container");
    const grid = c.querySelector("div.grid")!;
    expect(grid.className).toMatch(/@2xl:grid-cols-\[/);
    expect(grid.className).not.toMatch(/(^|\s)sm:/);
  });

  it("narrow has no side list", async () => {
    show(false);
    const c = await card();
    await within(c).findByRole("button", { name: "Protein" });
    expect(within(c).queryByRole("button", { name: /1,784 cal/ })).toBeNull();
  });

  it("no plan: no chips, says to pick a plan", async () => {
    show(false, (n) => weekJson(n, { available: [], range: null }));
    const c = await card();
    expect(await within(c).findByText("Pick a plan to see your ranges")).toBeInTheDocument();
    expect(within(c).queryByRole("button")).toBeNull();
  });

  it("an empty week says so, with no NaN", async () => {
    show(false, (n) =>
      weekJson(n, {
        days: DAYS.map((day) => ({ day, logged: false, total: 0, rangeMin: null, rangeMax: null, status: null, isToday: false })),
        summary: { avgPerLoggedDay: null, loggedDays: 0, daysBelow: 0, daysIn: 0, daysAbove: 0 },
        available: AVAILABLE.map((a) => ({ ...a, avgPerLoggedDay: null, status: null })),
      }),
    );
    const c = await card();
    expect(await within(c).findByText("Nothing logged this week yet")).toBeInTheDocument();
    expect(c.textContent).not.toMatch(/NaN/);
  });

  it("draws the week", async () => {
    show();
    expect(await within(await card()).findByRole("img", { name: /per day this week/i })).toBeInTheDocument();
  });
});
