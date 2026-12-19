import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { screen, within } from "@testing-library/react";
import StepsWeek from "./StepsWeek";
import { fakeServer } from "../../test/fakeServer";
import { renderWithSession } from "../../test/renderWithSession";
import { settingsMe } from "../../test/fixtures";
import type { StepsWeek as Week } from "../../types";

// The mockup week: Mon Dec 14 – Sun Dec 20, today Saturday Dec 19
const DAYS = ["2026-12-14", "2026-12-15", "2026-12-16", "2026-12-17", "2026-12-18", "2026-12-19", "2026-12-20"];
const STEPS = [9100, 6500, 10300, 8200, 7700, 4100, null];
function weekJson(over: Partial<Week> = {}): Week {
  return {
    weekStart: "2026-12-14",
    weekEnd: "2026-12-20",
    today: "2026-12-19",
    goalPerDay: 8000,
    days: DAYS.map((day, i) => ({ day, steps: STEPS[i], workoutCalories: 0, workouts: 0, isToday: i === 5 })),
    summary: { avgSteps: 7653, daysHit: 3, fullDays: 5, workouts: 3, workoutCalories: 640 },
    ...over,
  };
}

function show(json: Week = weekJson()) {
  const server = fakeServer({ "GET /api/stats/steps-week": () => json, "GET /api/settings/me": () => settingsMe });
  renderWithSession(<StepsWeek day="2026-12-19" data={null} isToday wide={false} />, { timezone: "America/Denver" });
  return server;
}
const card = () => screen.findByRole("region", { name: "Steps & workouts" });

beforeEach(() => {
  vi.useFakeTimers({ toFake: ["Date"] });
  vi.setSystemTime(new Date("2026-12-19T19:00:00Z"));
});
afterEach(() => void vi.useRealTimers());

describe("Steps & workouts", () => {
  it("asks for the selected day's week", async () => {
    const server = show();
    await card();
    await screen.findByText("avg steps/day");
    expect(server.sent.some((r) => r.path === "/api/stats/steps-week?day=2026-12-19")).toBe(true);
  });

  it("headline, goal line and footer", async () => {
    show();
    const c = await card();
    expect(await within(c).findByText("7,653", { exact: false })).toBeInTheDocument();
    expect(within(c).getByText("avg steps/day")).toBeInTheDocument();
    expect(within(c).getByText("Goal 8,000/day · 3 of 5 full days hit")).toBeInTheDocument();
    expect(c.querySelector("[data-goal-line]")).not.toBeNull();
    expect(within(c).getByText("3 workouts · 640 cal earned this week")).toBeInTheDocument();
  });

  it("a day with no steps recorded is not a zero bar", async () => {
    show();
    const c = await card();
    expect(await within(c).findByRole("button", { name: "Sun: nothing logged" })).toBeInTheDocument();
    expect(within(c).getByRole("button", { name: "Mon: 9,100 steps" })).toBeInTheDocument();
  });

  it("shades each bar by the server's hit, judged against the exact goal (1428.4 a day: 1428 missed, 1429 hit)", async () => {
    const steps = [1428, 1429, null, null, null, null, null];
    const hit = [false, true, false, false, false, false, false];
    show(weekJson({ goalPerDay: 1428, days: DAYS.map((day, i) => ({ day, steps: steps[i], hit: hit[i], workoutCalories: 0, workouts: 0, isToday: i === 5 })) }));
    const c = await card();
    await within(c).findByRole("button", { name: "Mon: 1,428 steps" });
    const bars = c.querySelectorAll("[data-bar]");
    expect([...bars].map((b) => b.getAttribute("fill-opacity"))).toEqual(["0.45", "1"]);
  });

  it("an older server without hit: shaded against the goal line", async () => {
    show();
    const c = await card();
    await within(c).findByRole("button", { name: "Mon: 9,100 steps" });
    // 9100, 6500, 10300, 8200, 7700 against 8,000 (Saturday is today's outline)
    expect([...c.querySelectorAll("[data-bar]")].map((b) => b.getAttribute("fill-opacity"))).toEqual(["1", "0.45", "1", "1", "0.45"]);
  });

  it("no goal: says so and draws no line", async () => {
    show(weekJson({ goalPerDay: null }));
    const c = await card();
    expect(await within(c).findByText("No steps goal")).toBeInTheDocument();
    expect(c.querySelector("[data-goal-line]")).toBeNull();
  });

  it("the legend has swatches; at the start of a week it doesn't say 0 of 0", async () => {
    show(weekJson({ summary: { avgSteps: 4100, daysHit: 0, fullDays: 0, workouts: 0, workoutCalories: 0 } }));
    const c = await card();
    expect(await within(c).findByText("Goal 8,000/day")).toBeInTheDocument();
    for (const word of ["Goal hit", "Under goal", "Today so far"]) expect(within(c).getByText(word).querySelector("span[aria-hidden]")).not.toBeNull();
    expect(c.querySelector("[data-today-bar]")).not.toBeNull();
  });

  it("one workout is singular", async () => {
    show(weekJson({ summary: { avgSteps: 7653, daysHit: 3, fullDays: 5, workouts: 1, workoutCalories: 210 } }));
    expect(await screen.findByText("1 workout · 210 cal earned this week")).toBeInTheDocument();
  });

  it("a brand-new account: plain empty state, no NaN", async () => {
    show(weekJson({ goalPerDay: null, days: DAYS.map((day) => ({ day, steps: null, workoutCalories: 0, workouts: 0, isToday: false })), summary: { avgSteps: null, daysHit: 0, fullDays: 0, workouts: 0, workoutCalories: 0 } }));
    const c = await card();
    expect(await within(c).findByText("No steps recorded this week yet")).toBeInTheDocument();
    expect(within(c).getByText("0 workouts · 0 cal earned this week")).toBeInTheDocument();
    expect(c.textContent).not.toContain("NaN");
  });
});
