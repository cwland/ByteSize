import { MEAL_NAMES } from "./meals";
import type { Meal } from "./types";

// 2026-12-01: every way of adding food says so the same way — the button reads "Add to <Meal>" and, once added,
// a pill "✓ Added to <Meal>" fades in, stays ADDED_TOAST_MS and fades out (AddedToast, in the app shell).
// Whoever logs calls notifyAdded after the server said yes — or, for a + (2026-12-13), as it's clicked, taking it
// back with retractAdded if the server then says no.
export const ADDED_TOAST_MS = 1500;

const n = (count: number) => (count > 1 ? `${count} ` : "");
export const addedText = (meal: Meal, count = 1) => `Added ${n(count)}to ${MEAL_NAMES[meal]}`;
export const addLabel = (meal: Meal, count = 1) => `Add ${n(count)}to ${MEAL_NAMES[meal]}`;

const EVENT = "bytesize:added";
const RETRACT = "bytesize:added-retracted";
type Detail = { text: string; token: number };
let tokens = 0;
// Returns the token retractAdded takes
export const notifyAdded = (meal: Meal, count = 1) => {
  const token = ++tokens;
  window.dispatchEvent(new CustomEvent<Detail>(EVENT, { detail: { text: addedText(meal, count), token } }));
  return token;
};
export const retractAdded = (token: number) => window.dispatchEvent(new CustomEvent<number>(RETRACT, { detail: token }));
export const onAdded = (on: (text: string, token: number) => void) => {
  const handler = (e: Event) => on((e as CustomEvent<Detail>).detail.text, (e as CustomEvent<Detail>).detail.token);
  window.addEventListener(EVENT, handler);
  return () => window.removeEventListener(EVENT, handler);
};
export const onRetracted = (on: (token: number) => void) => {
  const handler = (e: Event) => on((e as CustomEvent<number>).detail);
  window.addEventListener(RETRACT, handler);
  return () => window.removeEventListener(RETRACT, handler);
};
