import { MEAL_NAMES } from "./meals";
import type { Meal } from "./types";

// 2026-12-01: every way of adding food says so the same way — the button reads "Add to <Meal>" and, once added,
// a pill "✓ Added to <Meal>" fades in, stays ADDED_TOAST_MS and fades out (AddedToast, in the app shell).
// Whoever logs calls notifyAdded after the server said yes.
export const ADDED_TOAST_MS = 1500;

const n = (count: number) => (count > 1 ? `${count} ` : "");
export const addedText = (meal: Meal, count = 1) => `Added ${n(count)}to ${MEAL_NAMES[meal]}`;
export const addLabel = (meal: Meal, count = 1) => `Add ${n(count)}to ${MEAL_NAMES[meal]}`;

const EVENT = "bytesize:added";
export const notifyAdded = (meal: Meal, count = 1) =>
  window.dispatchEvent(new CustomEvent<string>(EVENT, { detail: addedText(meal, count) }));
export const onAdded = (on: (text: string) => void) => {
  const handler = (e: Event) => on((e as CustomEvent<string>).detail);
  window.addEventListener(EVENT, handler);
  return () => window.removeEventListener(EVENT, handler);
};
