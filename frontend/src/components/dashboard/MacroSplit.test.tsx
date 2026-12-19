import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { act, screen, within } from "@testing-library/react";
import { useState } from "react";
import MacroSplit from "./MacroSplit";
import { fakeServer } from "../../test/fakeServer";
import { renderWithSession } from "../../test/renderWithSession";
import { settingsMe } from "../../test/fixtures";
import type { MacroSplit as Split, MacrosStats } from "../../types";

const split = (calories: number, p: number, c: number, f: number, shares: Split["shares"]): Split => ({ calories, protein_g: p, carbs_g: c, fat_g: f, shares, loggedDays: shares ? 1 : 0 });
const EMPTY = split(0, 0, 0, 0, null);
const stats = (over: Partial<MacrosStats> = {}): MacrosStats => ({
  day: split(1412, 134, 127, 41, { protein: 38, carbs: 36, fat: 26 }),
  thisWeek: split(1690, 144, 169, 49, { protein: 34, carbs: 40, fat: 26 }),
  lastWeek: split(1812, 140, 195, 52, { protein: 31, carbs: 43, fat: 26 }),
  ...over,
});

function show(json: MacrosStats = stats()) {
  const server = fakeServer({ "GET /api/stats/macros": () => json, "GET /api/settings/me": () => settingsMe });
  renderWithSession(<MacroSplit day="2026-12-19" data={null} isToday wide={false} />, { timezone: "America/Denver" });
  return server;
}
const card = () => screen.findByRole("region", { name: "Macro split" });

beforeEach(() => {
  vi.useFakeTimers({ toFake: ["Date"] });
  vi.setSystemTime(new Date("2026-12-19T19:00:00Z"));
});
afterEach(() => void vi.useRealTimers());

describe("Macro split", () => {
  it("asks for the selected day", async () => {
    const server = show();
    await card();
    await screen.findByText("Today");
    expect(server.sent.some((r) => r.path === "/api/stats/macros?day=2026-12-19")).toBe(true);
  });

  it("three rows with their percents and grams", async () => {
    show();
    const c = await card();
    for (const name of ["Today", "This week avg", "Last week avg"]) expect(await within(c).findByText(name)).toBeInTheDocument();
    expect(within(c).getByRole("img", { name: "Today: protein 38 percent, carbs 36 percent, fat 26 percent" })).toBeInTheDocument();
    expect(within(c).getByText("38%", { selector: "[data-share]" })).toBeInTheDocument();
    expect(within(c).getByText("Protein 134 g")).toBeInTheDocument();
    expect(within(c).getByText("1,690 cal/day")).toBeInTheDocument();
    expect(within(c).getByText("↑ 3 points on last week", { exact: false })).toBeInTheDocument();
  });

  it("a past day: the first row is that date, not Today", async () => {
    const server = fakeServer({ "GET /api/stats/macros": () => stats(), "GET /api/settings/me": () => settingsMe });
    renderWithSession(<MacroSplit day="2026-12-06" data={null} isToday={false} wide={false} />, { timezone: "America/Denver" });
    const c = await card();
    expect(await within(c).findByText("Dec 6")).toBeInTheDocument();
    expect(within(c).getByText("1,412 cal")).toBeInTheDocument();
    expect(within(c).queryByText("Today")).toBeNull();
    expect(server.sent.some((r) => r.path === "/api/stats/macros?day=2026-12-06")).toBe(true);
  });

  it("while another day loads, the old day's figures aren't shown under the new day's name", async () => {
    let release: () => void = () => {};
    const later = new Promise<void>((r) => (release = r));
    fakeServer({
      "GET /api/stats/macros": async (_b: unknown, path: string) => {
        if (path.endsWith("day=2026-12-18")) {
          await later;
          return stats({ day: split(900, 50, 100, 20, { protein: 22, carbs: 44, fat: 34 }) });
        }
        return stats();
      },
      "GET /api/settings/me": () => settingsMe,
    });
    function Harness() {
      const [day, setDay] = useState("2026-12-19");
      return (
        <>
          <button type="button" onClick={() => setDay("2026-12-18")}>
            Back a day
          </button>
          <MacroSplit day={day} data={null} isToday={day === "2026-12-19"} wide={false} />
        </>
      );
    }
    renderWithSession(<Harness />, { timezone: "America/Denver" });
    const c = await card();
    expect(await within(c).findByText("1,412 cal so far")).toBeInTheDocument();
    act(() => screen.getByRole("button", { name: "Back a day" }).click());
    expect(within(c).queryByText("Dec 18")).toBeNull(); // not "Dec 18 · 1,412 cal" while Dec 18 loads
    expect(within(c).queryByText(/1,412 cal/)).toBeNull();
    await act(async () => release());
    expect(await within(c).findByText("Dec 18")).toBeInTheDocument();
    expect(within(c).getByText("900 cal")).toBeInTheDocument();
  });

  it("last week empty: that row says No food logged", async () => {
    show(stats({ lastWeek: EMPTY }));
    const c = await card();
    expect(await within(c).findByText("No food logged")).toBeInTheDocument();
    expect(within(c).queryByText(/points on last week/)).toBeNull();
  });

  it("a brand-new account: three empty rows, no NaN", async () => {
    show({ day: EMPTY, thisWeek: EMPTY, lastWeek: EMPTY });
    const c = await card();
    expect(await within(c).findAllByText("No food logged")).toHaveLength(3);
    expect(c.textContent).not.toContain("NaN");
  });
});
