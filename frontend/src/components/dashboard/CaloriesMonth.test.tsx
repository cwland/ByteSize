import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import CaloriesMonth from "./CaloriesMonth";
import { fakeServer } from "../../test/fakeServer";
import { renderWithSession } from "../../test/renderWithSession";
import { settingsMe } from "../../test/fixtures";
import type { CaloriesMonth as Month, CaloriesMonthDay } from "../../types";

// GET /api/stats/calories-month for the mockup month: December 2026, today Saturday the 19th
function monthJson(over: Partial<Month> = {}): Month {
  const days: CaloriesMonthDay[] = Array.from({ length: 31 }, (_, i) => {
    const n = i + 1;
    const future = n > 19;
    const status = n === 6 || n === 14 ? "above" : n === 3 || n === 10 || n === 17 ? "below" : "in";
    return { day: `2026-12-${String(n).padStart(2, "0")}`, logged: !future && n !== 18, total: future || n === 18 ? 0 : 1700, status: future || n === 18 ? null : status, future };
  });
  return { month: "2026-12", today: "2026-12-19", days, summary: { inRange: 13, under: 3, over: 2, notLogged: 1, daysSoFar: 19 }, ...over };
}

function show(json: Month = monthJson(), setDay = vi.fn(), day = "2026-12-19") {
  const server = fakeServer({ "GET /api/stats/calories-month": () => json, "GET /api/settings/me": () => settingsMe });
  renderWithSession(<CaloriesMonth day={day} data={null} isToday wide={false} setDay={setDay} />, { timezone: "America/Denver" });
  return { server, setDay };
}
const card = () => screen.findByRole("region", { name: "Month calendar" });

beforeEach(() => {
  vi.useFakeTimers({ toFake: ["Date"] });
  vi.setSystemTime(new Date("2026-12-19T19:00:00Z"));
});
afterEach(() => void vi.useRealTimers());

describe("Month calendar", () => {
  it("asks for the month of the selected day", async () => {
    const { server } = show(monthJson(), vi.fn(), "2026-12-19");
    await card();
    expect(server.sent.some((r) => r.path === "/api/stats/calories-month?month=2026-12")).toBe(true);
  });

  it("draws 31 day buttons, with the status in words", async () => {
    show();
    const c = await card();
    await within(c).findByRole("button", { name: "December 6: over" });
    expect(within(c).getAllByRole("button")).toHaveLength(31);
    expect(within(c).getByRole("button", { name: "December 3: under" })).toBeInTheDocument();
    expect(within(c).getByRole("button", { name: "December 1: in range" })).toBeInTheDocument();
    expect(within(c).getByRole("button", { name: "December 18: not logged" })).toBeInTheDocument();
  });

  it("clicking Dec 6 moves the Dashboard to that day", async () => {
    const { setDay } = show();
    await userEvent.click(await screen.findByRole("button", { name: "December 6: over" }));
    expect(setDay).toHaveBeenCalledWith("2026-12-06");
  });

  it("days after today are disabled; today is marked", async () => {
    show();
    const c = await card();
    const future = await within(c).findByRole("button", { name: "December 20: future" });
    expect(future).toBeDisabled();
    expect(within(c).getByRole("button", { name: "December 19: in range" })).toHaveAttribute("aria-current", "date");
  });

  it("headline and counts", async () => {
    show();
    const c = await card();
    expect(await within(c).findByText("19 days so far")).toBeInTheDocument();
    expect(within(c).getByText("13 in range · 3 under · 2 over · 1 not logged · tap a day to open its log")).toBeInTheDocument();
  });

  it("the legend has a swatch for each status", async () => {
    show();
    const c = await card();
    for (const word of ["Under", "In range", "Over", "Not logged"]) expect((await within(c).findByText(word, { selector: "span" })).querySelector("span[aria-hidden]")).not.toBeNull();
  });

  it("a brand-new account: every day not logged, no NaN", async () => {
    const days = monthJson().days.map((d) => ({ ...d, logged: false, total: 0, status: null }));
    show(monthJson({ days, summary: { inRange: 0, under: 0, over: 0, notLogged: 19, daysSoFar: 19 } }));
    const c = await card();
    expect(await within(c).findByText("19 not logged · tap a day to open its log")).toBeInTheDocument();
    expect(c.textContent).not.toContain("NaN");
  });
});
