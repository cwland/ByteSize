import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { screen, within } from "@testing-library/react";
import ShotCycle from "./ShotCycle";
import { fakeServer } from "../../test/fakeServer";
import { renderWithSession } from "../../test/renderWithSession";
import { settingsMe } from "../../test/fixtures";
import type { AfterInjection } from "../../types";

const CAL = [1380, 1290, 1420, 1560, 1720, 1850, 1910];
function cycle(over: Partial<AfterInjection> = {}): AfterInjection {
  return {
    enough: true,
    days: CAL.map((avgCalories, offset) => ({ offset, avgCalories, avgProtein: 90, daysCounted: 8 })),
    sideEffects: [{}, { nausea: 2.6, fatigue: 2.6 }, { nausea: 2.6, fatigue: 1.5 }, { nausea: 1.5 }, {}, {}, {}],
    nextShot: "2026-12-21",
    ...over,
  };
}

function show(a: AfterInjection = cycle(), glp1On = true) {
  const server = fakeServer({ "GET /api/glp1/after-injection": () => a, "GET /api/settings/me": () => ({ ...settingsMe, glp1On }) });
  const view = renderWithSession(<ShotCycle day="2026-12-19" data={null} isToday wide={false} />, { timezone: "America/Denver" });
  return { server, ...view };
}
const card = () => screen.findByRole("region", { name: "Your shot cycle" });

beforeEach(() => {
  localStorage.clear();
  vi.useFakeTimers({ toFake: ["Date"] });
  vi.setSystemTime(new Date("2026-12-19T19:00:00Z"));
});
afterEach(() => void vi.useRealTimers());

describe("Your shot cycle", () => {
  it("labels the days Shot and +1 to +6", async () => {
    show();
    const c = await card();
    const svg = await within(c).findByRole("img", { name: /calories by days since shot/i });
    const labels = Array.from(svg.querySelectorAll("text")).map((t) => t.textContent);
    for (const l of ["Shot", "+1", "+2", "+3", "+4", "+5", "+6"]) expect(labels).toContain(l);
  });

  it("names the lowest and highest days", async () => {
    show();
    const c = await card();
    expect(await within(c).findByText("Lowest: day +1 · 1,290 avg")).toBeInTheDocument();
    expect(within(c).getByText("Highest: day +6 · 1,910 avg")).toBeInTheDocument();
  });

  it("draws side-effect dots in the side-effect colour, bigger when stronger", async () => {
    show();
    const c = await card();
    await within(c).findByText(/Lowest/);
    const dots = Array.from(c.querySelectorAll<SVGCircleElement>('circle[fill="var(--color-side-effect)"]'));
    expect(dots.length).toBeGreaterThan(0);
    const radii = dots.map((d) => Number(d.getAttribute("r")));
    expect(Math.max(...radii)).toBeGreaterThan(Math.min(...radii));
  });

  it("says when the next shot is due", async () => {
    show();
    const c = await card();
    expect(await within(c).findByText(/Next shot .*Dec 21/)).toBeInTheDocument();
  });

  it("a shot date before today says overdue", async () => {
    show(cycle({ nextShot: "2026-12-10" }));
    const c = await card();
    expect(await within(c).findByText(/Shot overdue since .*Dec 10/)).toBeInTheDocument();
    expect(within(c).queryByText(/Next shot/)).toBeNull();
  });

  it("no next shot: no line", async () => {
    show(cycle({ nextShot: null }));
    const c = await card();
    await within(c).findByText(/Lowest/);
    expect(within(c).queryByText(/Next shot/)).toBeNull();
  });

  it("not enough shots yet", async () => {
    show(cycle({ enough: false, days: [], sideEffects: [] }));
    const c = await card();
    expect(await within(c).findByText("Log two or more shots to see your cycle")).toBeInTheDocument();
    expect(c.textContent).not.toMatch(/NaN/);
  });

  it("renders nothing and asks for nothing when GLP-1 is off", async () => {
    const { server, container } = show(cycle(), false);
    await new Promise((r) => setTimeout(r, 0));
    expect(container).toBeEmptyDOMElement();
    expect(server.sent.some((r) => r.path.includes("after-injection"))).toBe(false);
  });
});
