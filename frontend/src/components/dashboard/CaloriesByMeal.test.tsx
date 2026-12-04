import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { screen, within } from "@testing-library/react";
import CaloriesByMeal from "./CaloriesByMeal";
import { fakeServer } from "../../test/fakeServer";
import { renderWithSession } from "../../test/renderWithSession";
import { settingsMe } from "../../test/fixtures";
import { caloriesWeekJson, emptyWeekJson } from "../../test/caloriesWeekFixtures";
import type { CaloriesWeek } from "../../types";

function show(week: CaloriesWeek = caloriesWeekJson()) {
  fakeServer({ "GET /api/stats/calories-week": () => week, "GET /api/settings/me": () => settingsMe });
  renderWithSession(<CaloriesByMeal day="2026-12-04" data={null} isToday wide={false} />, { timezone: "America/Denver" });
}
const card = () => screen.findByRole("region", { name: "Calories by meal" });
const rows = async () => (await within(await card()).findByRole("table")).querySelectorAll("tbody tr");

beforeEach(() => {
  vi.useFakeTimers({ toFake: ["Date"] });
  vi.setSystemTime(new Date("2026-12-04T19:00:00Z"));
});
afterEach(() => void vi.useRealTimers());

describe("Calories by meal", () => {
  it("each meal's average per logged day and share of the week", async () => {
    show();
    const r = [...(await rows())].map((tr) => [...tr.querySelectorAll("td")].map((td) => td.textContent?.trim()));
    expect(r).toEqual([
      ["Breakfast", "312", "19%"],
      ["Lunch", "402", "25%"],
      ["Dinner", "714", "44%"],
      ["Snacks/Other", "196", "12%"],
    ]);
  });

  it("the biggest meal stands out", async () => {
    show();
    const r = await rows();
    expect(r[2]).toHaveClass("font-semibold");
    expect(r[0]).not.toHaveClass("font-semibold");
  });

  it("headline: the week's total and the range", async () => {
    show();
    const c = await card();
    expect(await within(c).findByText("8,120")).toBeInTheDocument();
    expect(within(c).getByText("Range 1,500–2,000")).toBeInTheDocument();
  });

  it("an empty week: no table, says so", async () => {
    show(emptyWeekJson());
    const c = await card();
    expect(await within(c).findByText("Nothing logged this week yet")).toBeInTheDocument();
    expect(within(c).queryByRole("table")).toBeNull();
  });

  it("draws the week stacked by meal", async () => {
    show();
    const c = await card();
    expect(await within(c).findByRole("img", { name: /calories by meal each day/i })).toBeInTheDocument();
    expect(c.querySelectorAll("[data-meal]")).toHaveLength(20);
  });
});
