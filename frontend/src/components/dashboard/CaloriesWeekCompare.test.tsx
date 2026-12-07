import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { screen, within } from "@testing-library/react";
import CaloriesWeekCompare from "./CaloriesWeekCompare";
import { fakeServer } from "../../test/fakeServer";
import { renderWithSession } from "../../test/renderWithSession";
import { settingsMe } from "../../test/fixtures";
import { caloriesWeekJson, emptyWeekJson } from "../../test/caloriesWeekFixtures";
import type { CaloriesWeek } from "../../types";

function show(week: CaloriesWeek = caloriesWeekJson(), day = "2026-12-04") {
  const server = fakeServer({ "GET /api/stats/calories-week": () => week, "GET /api/settings/me": () => settingsMe });
  renderWithSession(<CaloriesWeekCompare day={day} data={null} isToday wide={false} />, { timezone: "America/Denver" });
  return server;
}
const card = () => screen.findByRole("region", { name: "Calories vs last week" });

beforeEach(() => {
  vi.useFakeTimers({ toFake: ["Date"] });
  vi.setSystemTime(new Date("2026-12-04T19:00:00Z"));
});
afterEach(() => void vi.useRealTimers());

describe("Calories vs last week", () => {
  it("asks for the selected day's week", async () => {
    const server = show(caloriesWeekJson(), "2026-12-02");
    await card();
    expect(server.sent.some((r) => r.path === "/api/stats/calories-week?day=2026-12-02")).toBe(true);
  });

  it("headline: the week's total, its average and dates", async () => {
    show();
    const c = await card();
    expect(within(c).getByText("8,120")).toBeInTheDocument();
    expect(within(c).getByText("1,624 avg/day")).toBeInTheDocument();
    expect(within(c).getByText("Nov 30 – Dec 6")).toBeInTheDocument();
  });

  it("says how it compares with last week so far, in words", async () => {
    show();
    const c = await card();
    expect(within(c).getByText("1,110 less than last week by Friday")).toBeInTheDocument();
  });

  it("has no comparison line while there's no finished day to compare (the first day of the week)", async () => {
    const w = caloriesWeekJson();
    show({ ...w, summary: { ...w.summary, diff: null } });
    const c = await card();
    expect(within(c).getByText("8,120")).toBeInTheDocument();
    expect(within(c).queryByText("Nothing logged last week to compare")).not.toBeInTheDocument();
  });

  it("says so when last week has nothing logged", async () => {
    const w = caloriesWeekJson();
    show({ ...w, lastWeek: w.lastWeek.map((d) => ({ ...d, logged: false, total: 0 })), summary: { ...w.summary, diff: null, lastWeekAvg: null } });
    expect(within(await card()).getByText("Nothing logged last week to compare")).toBeInTheDocument();
  });

  it("counts the days under, in and over the range, and last week's average", async () => {
    show();
    const c = await card();
    expect(within(c).getByTestId("day-counts")).toHaveTextContent("2 in range · 2 under · 1 over");
    expect(within(c).getByText("Last week avg 1,846")).toBeInTheDocument();
  });

  it("with no plan: no counts", async () => {
    show(caloriesWeekJson({ range: null }));
    const c = await card();
    await within(c).findByText("8,120");
    expect(within(c).queryByTestId("day-counts")).toBeNull();
  });

  it("an empty week says so", async () => {
    show(emptyWeekJson());
    const c = await card();
    expect(await within(c).findByText("Nothing logged this week yet")).toBeInTheDocument();
    expect(within(c).queryByText(/avg\/day/)).toBeNull();
  });

  it("draws the week against last week", async () => {
    show();
    const c = await card();
    expect(await within(c).findByRole("img", { name: /this week against last week/i })).toBeInTheDocument();
  });
});
