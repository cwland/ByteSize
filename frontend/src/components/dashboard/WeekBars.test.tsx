import { describe, expect, it } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import WeekBars from "./WeekBars";
import { caloriesWeekJson } from "../../test/caloriesWeekFixtures";

const w = caloriesWeekJson();
const compareChart = (range = w.range) =>
  render(<WeekBars days={w.thisWeek} range={range} today={w.today} mode="compare" ghost={w.lastWeek} label="This week against last week" />);

describe("WeekBars", () => {
  it("draws last week as outlines only", () => {
    const { container } = compareChart();
    const ghosts = container.querySelectorAll("[data-ghost]");
    expect(ghosts).toHaveLength(7);
    for (const g of ghosts) {
      expect(g.getAttribute("fill")).toBe("none");
      expect(g.getAttribute("stroke-dasharray")).toBeTruthy();
    }
  });

  it("colours this week's days by range: under light, in, over red; nothing for days not logged", () => {
    const { container } = compareChart();
    const bars = [...container.querySelectorAll("[data-bar]")];
    expect(bars).toHaveLength(5);
    expect(bars.map((b) => b.getAttribute("fill"))).toEqual(["var(--color-success)", "var(--color-success)", "var(--color-success)", "var(--color-error)", "var(--color-success)"]);
    expect(bars.map((b) => b.getAttribute("fill-opacity"))).toEqual(["0.45", "0.45", "1", "1", "1"]);
  });

  it("shades the range, and without one: no band and plain bars", () => {
    const { container, unmount } = compareChart();
    expect(container.querySelector("[data-band]")).not.toBeNull();
    unmount();
    const none = compareChart(null).container;
    expect(none.querySelector("[data-band]")).toBeNull();
    expect(none.querySelector("[data-bar]")!.getAttribute("fill")).toBe("var(--color-brand)");
  });

  it("names the chart and marks today", () => {
    compareChart();
    expect(screen.getByRole("img", { name: "This week against last week" })).toBeInTheDocument();
    expect(screen.getByTestId("today-label")).toHaveTextContent("Fri");
  });

  it("focusing a day shows its figures", () => {
    compareChart();
    fireEvent.focus(screen.getByRole("button", { name: /Tue/ }));
    expect(screen.getByRole("tooltip")).toHaveTextContent("Tue · 1,410");
    expect(screen.getByRole("tooltip")).toHaveTextContent("Last week 1,880");
  });

  it("meals: each logged day stacks breakfast, lunch, dinner, snacks from the bottom", () => {
    const { container } = render(<WeekBars days={w.thisWeek} range={w.range} today={w.today} mode="meals" label="Calories by meal" />);
    const tue = [...container.querySelectorAll('[data-day="2026-12-01"] [data-meal]')];
    expect(tue.map((r) => r.getAttribute("data-meal"))).toEqual(["breakfast", "lunch", "dinner", "snacks"]);
    const ys = tue.map((r) => Number(r.getAttribute("y")));
    expect([...ys].sort((a, b) => b - a)).toEqual(ys); // each one higher up than the one before
    expect(container.querySelectorAll("[data-meal]")).toHaveLength(20);
  });

  describe("nutrient mode", () => {
    const nutrient = (moreIsFine?: boolean) =>
      render(<WeekBars days={w.thisWeek} range={w.range} today="2026-12-04" mode="nutrient" moreIsFine={moreIsFine} label="Protein this week" />).container;
    const bar = (c: HTMLElement, day: string) => c.querySelector(`[data-day="${day}"] [data-bar]`)!;
    it("above is info blue when more is fine, error red otherwise", () => {
      expect(bar(nutrient(true), "2026-12-03").getAttribute("fill")).toBe("var(--color-info)");
      expect(bar(nutrient(false), "2026-12-03").getAttribute("fill")).toBe("var(--color-error)");
      expect(bar(nutrient(), "2026-12-03").getAttribute("fill")).toBe("var(--color-error)");
    });
    it("today's bar is an outline only, dashed", () => {
      const c = nutrient(true);
      expect(c.querySelector('[data-day="2026-12-04"] [data-bar]')).toBeNull();
      const t = c.querySelector('[data-day="2026-12-04"] [data-today-bar]')!;
      expect(t.getAttribute("fill")).toBe("none");
      expect(t.getAttribute("stroke-dasharray")).toBeTruthy();
    });
  });

  describe("steps mode", () => {
    const steps = (goalLine?: number) =>
      render(<WeekBars days={w.thisWeek} range={null} today="2026-12-05" mode="steps" goalLine={goalLine} label="Steps" />).container;
    it("draws a dashed warning goal line at the goal, none without one", () => {
      const line = steps(8000).querySelector("[data-goal-line]")!;
      expect(line.getAttribute("stroke")).toBe("var(--color-warning)");
      expect(line.getAttribute("stroke-dasharray")).toBeTruthy();
      expect(steps(undefined).querySelector("[data-goal-line]")).toBeNull();
    });
    it("at or over the goal is full info blue; under is 45%", () => {
      const days = w.thisWeek.map((d, i) => ({ ...d, total: i === 1 ? 9000 : 3000 }));
      const c = render(<WeekBars days={days} range={null} today="2026-12-05" mode="steps" goalLine={8000} label="Steps" />).container;
      const hit = c.querySelector('[data-day="2026-12-01"] [data-bar]')!;
      const under = c.querySelector('[data-day="2026-12-02"] [data-bar]')!;
      expect([hit.getAttribute("fill"), hit.getAttribute("fill-opacity")]).toEqual(["var(--color-info)", "1"]);
      expect([under.getAttribute("fill"), under.getAttribute("fill-opacity")]).toEqual(["var(--color-info)", "0.45"]);
    });
  });

  it("steps mode: today's bar is a dashed outline, other days solid", () => {
    const days = ["2026-12-14", "2026-12-15", "2026-12-16"].map((day) => ({ day, logged: true, total: 6000, status: null }));
    const { container } = render(<WeekBars days={days} range={null} today="2026-12-16" mode="steps" goalLine={8000} unit="steps" label="Steps" />);
    expect(container.querySelectorAll("[data-bar]")).toHaveLength(2);
    const t = container.querySelector("[data-today-bar]")!;
    expect(t.getAttribute("fill")).toBe("none");
    expect(t.getAttribute("stroke-dasharray")).toBeTruthy();
  });
});
