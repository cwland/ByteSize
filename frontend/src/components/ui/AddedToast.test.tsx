import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { act, render, screen } from "@testing-library/react";
import AddedToast from "./AddedToast";
import { addLabel, addedText, notifyAdded, ADDED_TOAST_MS } from "../../added";

// 2026-12-01: every add shows "✓ Added to <Meal>", which fades in, stays 1.5 s and fades out

describe("Added wording", () => {
  it("one food: Added to <Meal>", () => {
    expect(addedText("breakfast")).toBe("Added to Breakfast");
  });
  it("several foods: Added <n> to <Meal>", () => {
    expect(addedText("lunch", 3)).toBe("Added 3 to Lunch");
  });
  it("the add button says Add to <Meal>, or Add <n> to <Meal>", () => {
    expect(addLabel("dinner")).toBe("Add to Dinner");
    expect(addLabel("snacks", 2)).toBe("Add 2 to Snacks");
    expect(addLabel("supplements")).toBe("Add to Supplements & water");
  });
  it("shows for 1.5 s", () => {
    expect(ADDED_TOAST_MS).toBe(1500);
  });
});

describe("AddedToast", () => {
  beforeEach(() => vi.useFakeTimers());
  afterEach(() => vi.useRealTimers());

  it("is hidden until something is added", () => {
    render(<AddedToast />);
    expect(screen.queryByText(/Added/)).toBeNull();
  });

  it("shows the text after an add, as a status, and is gone after it fades", () => {
    render(<AddedToast />);
    act(() => notifyAdded("dinner"));
    expect(screen.getByRole("status")).toHaveTextContent("Added to Dinner");
    act(() => vi.advanceTimersByTime(ADDED_TOAST_MS + 400));
    expect(screen.queryByText("Added to Dinner")).toBeNull();
  });

  it("a second add replaces the first and restarts the time", () => {
    render(<AddedToast />);
    act(() => notifyAdded("dinner"));
    act(() => vi.advanceTimersByTime(1000));
    act(() => notifyAdded("lunch", 2));
    expect(screen.getByRole("status")).toHaveTextContent("Added 2 to Lunch");
    expect(screen.queryByText("Added to Dinner")).toBeNull();
    act(() => vi.advanceTimersByTime(1000));
    expect(screen.getByRole("status")).toHaveTextContent("Added 2 to Lunch");
  });
});
