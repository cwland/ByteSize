import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { screen, within } from "@testing-library/react";
import EatingVsScale from "./EatingVsScale";
import { fakeServer } from "../../test/fakeServer";
import { renderWithSession } from "../../test/renderWithSession";
import { settingsMe } from "../../test/fixtures";
import { weightJson } from "../../test/weightFixtures";
import type { WeekTrend } from "../../types";

const OVER = 6; // the Thanksgiving week
function weeks(over: Partial<WeekTrend>[] = []): WeekTrend[] {
  return Array.from({ length: 12 }, (_, i) => {
    const start = new Date(Date.UTC(2026, 8, 28 + i * 7)).toISOString().slice(0, 10);
    const end = new Date(Date.UTC(2026, 8, 28 + i * 7 + 6)).toISOString().slice(0, 10);
    const cal = i === OVER ? 2080 : 1700 + i * 5;
    const status = i === OVER ? "above" : i === 1 ? null : "in";
    return {
      start,
      end,
      daysLogged: i === 1 ? 0 : 6,
      avg: { calories: i === 1 ? null : cal, protein_g: null, fiber_g: null, water_ml: null },
      status: { calories: status, protein_g: null, fiber_g: null, water_ml: null },
      weightChangeKg: null,
      ...over[i],
    } as WeekTrend;
  });
}

function show(w: WeekTrend[] = weeks(), weight: unknown = weightJson()) {
  const server = fakeServer({ "GET /api/trends/weekly": () => ({ weeks: w }), "GET /api/weight": () => weight, "GET /api/settings/me": () => settingsMe });
  renderWithSession(<EatingVsScale day="2026-11-17" data={null} isToday wide={false} />, { timezone: "America/Denver" });
  return server;
}
const card = () => screen.findByRole("region", { name: "Eating vs the scale" });

beforeEach(() => {
  vi.useFakeTimers({ toFake: ["Date"] });
  vi.setSystemTime(new Date("2026-11-17T19:00:00Z"));
});
afterEach(() => void vi.useRealTimers());

describe("Eating vs the scale", () => {
  it("asks for 12 weeks", async () => {
    const server = show();
    await card();
    expect(server.sent.some((r) => r.path === "/api/trends/weekly?weeks=12")).toBe(true);
  });

  it("draws a bar per week with a logged average; the over week is red", async () => {
    show();
    const c = await card();
    await within(c).findByText(/weeks in your calorie range/);
    const bars = c.querySelectorAll("[data-bar]");
    expect(bars).toHaveLength(11);
    expect(c.querySelectorAll('[data-bar][fill="var(--color-error)"]')).toHaveLength(1);
    expect(c.querySelector("[data-weight-line]")).not.toBeNull();
  });

  it("counts the weeks in range among those with a status", async () => {
    show();
    const c = await card();
    expect(await within(c).findByText("10 of 11 weeks in your calorie range")).toBeInTheDocument();
  });

  it("each week's figures are one hover or focus away", async () => {
    show();
    const c = await card();
    await within(c).findByText(/weeks in your calorie range/);
    expect(within(c).getAllByRole("button")).toHaveLength(12);
    expect(within(c).getByRole("button", { name: /2,080 cal\/day/ })).toBeInTheDocument();
  });

  it("each week's label carries its status in words, and the legend has swatches for each", async () => {
    show();
    const c = await card();
    await within(c).findByText(/weeks in your calorie range/);
    expect(within(c).getByRole("button", { name: /2,080 cal\/day avg · over/ })).toBeInTheDocument();
    expect(within(c).getAllByRole("button", { name: /· in range/ }).length).toBeGreaterThan(0);
    for (const word of ["Under", "In range", "Over"]) expect(within(c).getByText(word).querySelector("span[aria-hidden]")).not.toBeNull();
  });

  it("an empty account says so, with no NaN", async () => {
    show(
      weeks().map((w) => ({ ...w, daysLogged: 0, avg: { ...w.avg, calories: null }, status: { ...w.status, calories: null } })),
      { ...weightJson({ weighIns: [], start: null, latest: null }) },
    );
    const c = await card();
    expect(await within(c).findByText("Nothing logged in the last 12 weeks")).toBeInTheDocument();
    expect(c.textContent).not.toMatch(/NaN/);
  });
});
