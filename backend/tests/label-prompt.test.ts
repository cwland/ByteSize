import { describe, expect, it } from "vitest";
import { LABEL_ASK, LABEL_SYSTEM } from "../src/lib/ai.js";

// The label reader (photo AI): US Nutrition Facts and UK/EU labels, answered in ByteSize's keys (2026-12-14)
describe("LABEL_SYSTEM", () => {
  it("is no longer US-only", () => {
    expect(LABEL_SYSTEM).not.toMatch(/sold in the United States/);
  });
  it("tells the AI how to read a UK label: portion or 100 g, kcal not kJ, salt to sodium, carbs with fibre", () => {
    for (const s of ["UK", "per portion", "100 g", "kJ", "salt", "× 400", "fibre", "of which sugars", "of which saturates"]) expect(LABEL_SYSTEM, s).toContain(s);
  });
});

describe("LABEL_ASK", () => {
  it("asks for any nutrition label, not just a US Nutrition Facts label", () => {
    expect(LABEL_ASK).not.toMatch(/Read the nutrition facts label/);
    expect(LABEL_ASK).toMatch(/nutrition label/);
  });
  it("a per-100 g serving carries its weight, so the food can be weighed", () => {
    expect(LABEL_ASK).toMatch(/"grams": 100/);
  });
  it("uses a per-portion column only when it lists the nutrients, not just energy", () => {
    expect(LABEL_SYSTEM).toMatch(/only energy/);
  });
});
