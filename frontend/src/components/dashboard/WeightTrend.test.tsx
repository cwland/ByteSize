import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { screen, within } from "@testing-library/react";
import WeightTrend from "./WeightTrend";
import { fakeServer } from "../../test/fakeServer";
import { renderWithSession } from "../../test/renderWithSession";
import { settingsMe } from "../../test/fixtures";
import { emptyWeightJson, weightJson } from "../../test/weightFixtures";

function show(weight: unknown = weightJson(), units: "imperial" | "metric" = "imperial") {
  const server = fakeServer({ "GET /api/weight": () => weight, "GET /api/settings/me": () => settingsMe });
  renderWithSession(<WeightTrend day="2026-11-17" data={null} isToday wide={false} />, { timezone: "America/Denver", units });
  return server;
}
const card = () => screen.findByRole("region", { name: "Weight trend" });
const KG = 0.45359237;

beforeEach(() => {
  vi.useFakeTimers({ toFake: ["Date"] });
  vi.setSystemTime(new Date("2026-11-17T19:00:00Z"));
});
afterEach(() => void vi.useRealTimers());

describe("Weight trend", () => {
  it("asks for 16 weeks back from the selected day", async () => {
    const server = show();
    await card();
    expect(server.sent.some((r) => r.path === "/api/weight?from=2026-07-28")).toBe(true);
  });

  it("headline: latest weight, loss since start, goal-date range", async () => {
    show(weightJson({ lostKg: 26.6 * KG, goalDate: { status: "ok", kgPerWeek: 1.6 * KG, toGoKg: 26 * KG, weeks: { min: 20, max: 24 }, date: "2027-04-20", earliest: "2027-04-12", latest: "2027-05-03" } }));
    const c = await card();
    expect(await within(c).findByText("221.4 lb")).toBeInTheDocument();
    expect(within(c).getByText("↓ 26.6 lb since start")).toBeInTheDocument();
    expect(within(c).getByText("Est. goal date Apr 12 – May 3, 2027")).toBeInTheDocument();
  });

  it("writes both years when the range crosses one", async () => {
    show(weightJson({ goalDate: { status: "ok", kgPerWeek: 1 * KG, toGoKg: 26 * KG, weeks: { min: 20, max: 24 }, date: "2027-01-02", earliest: "2026-12-20", latest: "2027-01-20" } }));
    const c = await card();
    expect(await within(c).findByText("Est. goal date Dec 20, 2026 – Jan 20, 2027")).toBeInTheDocument();
  });

  it("follows the metric setting", async () => {
    show(weightJson(), "metric");
    const c = await card();
    expect(await within(c).findByText("100.4 kg")).toBeInTheDocument();
  });

  it("no goal: no goal date line", async () => {
    show(weightJson({ goalKg: null, goalDate: { status: "no_goal" } }));
    const c = await card();
    await within(c).findByText("221.4 lb");
    expect(within(c).queryByText(/Est. goal date/)).toBeNull();
    expect(c.querySelector('[data-testid="goal-line"]')).toBeNull();
  });

  it("fewer than two weigh-ins: asks for a few more, no NaN", async () => {
    show(emptyWeightJson);
    const c = await card();
    expect(await within(c).findByText("Log a few weigh-ins to see your trend")).toBeInTheDocument();
    expect(c.textContent).not.toMatch(/NaN/);
  });

  it("draws the chart", async () => {
    show();
    expect(await within(await card()).findByRole("img", { name: /Weight from/ })).toBeInTheDocument();
  });
});
