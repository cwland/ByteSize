import { describe, expect, it, vi } from "vitest";
import { renderHook, waitFor } from "@testing-library/react";
import { countsText, useStats } from "./stats";
import { notifyDayChanged } from "./day";
import { api } from "./api";

vi.mock("./api", () => ({ api: vi.fn() }));

describe("countsText", () => {
  it("joins the non-zero parts with a middle dot", () => {
    expect(countsText({ daysIn: 2, daysBelow: 2, daysAbove: 1 })).toBe("2 in range · 2 under · 1 above");
    expect(countsText({ daysIn: 2, daysBelow: 2, daysAbove: 1 }, "over")).toBe("2 in range · 2 under · 1 over");
  });
  it("leaves zero parts out; all zero is empty", () => {
    expect(countsText({ daysIn: 0, daysBelow: 3, daysAbove: 0 })).toBe("3 under");
    expect(countsText({ daysIn: 0, daysBelow: 0, daysAbove: 0 })).toBe("");
  });
});

describe("useStats", () => {
  it("loads, refetches when the key changes or the day changes, and keeps what's shown while reloading", async () => {
    const spy = vi.mocked(api);
    spy.mockReset();
    spy.mockImplementation((async () => ({ n: spy.mock.calls.length })) as never);
    const { result, rerender } = renderHook(({ k }) => useStats<{ n: number }>("/api/stats/x", k), { initialProps: { k: "a" } });
    await waitFor(() => expect(result.current.data).toEqual({ n: 1 }));
    expect(spy).toHaveBeenCalledWith("GET", "/api/stats/x");
    rerender({ k: "a" });
    expect(spy).toHaveBeenCalledTimes(1);
    rerender({ k: "b" });
    expect(result.current.data).toEqual({ n: 1 }); // still shown
    await waitFor(() => expect(result.current.data).toEqual({ n: 2 }));
    notifyDayChanged();
    await waitFor(() => expect(result.current.data).toEqual({ n: 3 }));
    spy.mockRejectedValueOnce(new Error("boom"));
    rerender({ k: "c" });
    await waitFor(() => expect(result.current.error).toBe("boom"));
  });
});
