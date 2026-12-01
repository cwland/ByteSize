import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { setupTestApp, type TestApp } from "./helpers.js";
import { aiAnswers, aiSettings } from "./foodFakes.js";
import { plainPhoto, photoUpload } from "./photoFakes.js";

// A photo of a plate of food (iOS design §6.7 change 5): the photo AI lists the foods on it, as drafts with
// an amount each, for the person to adjust before logging. Nothing is saved but the photo.
let t: TestApp;
beforeAll(async () => (t = await setupTestApp()));
beforeEach(async () => {
  await t.reset();
  await t.login();
});
afterAll(async () => t.close());

const photoAi = { ...aiSettings, services: [{ ...aiSettings.services[0], photos: true }] };
const plate = {
  items: [
    { name: "Grilled chicken breast", category: "poultry", servings: [{ label: "1 breast", grams: 170 }], nutrients: { calories: 280, protein_g: 53, fat_g: 6 }, quantity: 1 },
    { name: "Steamed broccoli", category: "vegetables", servings: [{ label: "1 cup", grams: 90 }], nutrients: { calories: 30, protein_g: 2.5, fiber_g: 2.4 }, quantity: 1.5 },
  ],
};

async function analyzePlate() {
  const { payload, headers } = photoUpload([await plainPhoto(800, 600)], "plate");
  return t.api("POST", "/api/photos/analyze", payload, headers);
}

describe("plate photos", () => {
  it("lists the foods on the plate with how much of each", async () => {
    await t.api("PUT", "/api/settings/ai", photoAi);
    aiAnswers(t, plate);
    const r = await analyzePlate();
    expect(r.status).toBe(200);
    expect(r.body.photoIds).toHaveLength(1);
    expect(r.body.labelReading).toBe(true);
    expect(r.body.plate.items).toHaveLength(2);
    expect(r.body.plate.items[0]).toMatchObject({
      servingIndex: 0,
      quantity: 1,
      food: { name: "Grilled chicken breast", icon: expect.any(String), servings: [{ label: "1 breast", grams: 170 }], nutrients: { calories: 280, protein_g: 53, fat_g: 6 } },
    });
    expect(r.body.plate.items[1].quantity).toBe(1.5);
    expect(t.ai.calls).toHaveLength(1);
    expect(JSON.stringify(t.ai.calls[0].body)).toMatch(/foods on (this|the) plate/i);
    expect(JSON.stringify(t.ai.calls[0].body)).toMatch(/data:image\/jpeg;base64,/);
  });

  it("a missing amount is one serving", async () => {
    await t.api("PUT", "/api/settings/ai", photoAi);
    aiAnswers(t, { items: [{ ...plate.items[0], quantity: undefined }] });
    expect((await analyzePlate()).body.plate.items[0].quantity).toBe(1);
  });

  it("an answer it can't use: no items and a plain message", async () => {
    await t.api("PUT", "/api/settings/ai", photoAi);
    aiAnswers(t, { items: [{ name: "Mystery", servings: [], nutrients: {} }] });
    const r = await analyzePlate();
    expect(r.status).toBe(200);
    expect(r.body.plate.items).toEqual([]);
    expect(r.body.errors).toContainEqual({ source: "ai", message: "Couldn't make out the food in that photo" });
  });

  it("a packaged product counts as what's served, not the servings in the package", async () => {
    await t.api("PUT", "/api/settings/ai", photoAi);
    aiAnswers(t, plate);
    await analyzePlate();
    expect(JSON.stringify(t.ai.calls[0].body)).toMatch(/package.*1.*never the servings in the (package|container)/i);
  });

  it("more than 6 servings of one food is read as 1, marked to check the amount", async () => {
    await t.api("PUT", "/api/settings/ai", photoAi);
    // a canister of drink mix: the AI counted the 30.9 servings in the container
    aiAnswers(t, { items: [{ ...plate.items[0], name: "Cappuccino drink mix", quantity: 30.9 }, { ...plate.items[1], quantity: 6 }] });
    const items = (await analyzePlate()).body.plate.items;
    expect(items[0]).toMatchObject({ quantity: 1, checkAmount: true });
    expect(items[1].quantity).toBe(6);
    expect(items[1].checkAmount).toBeUndefined();
  });

  it("keeps at most 12 foods", async () => {
    await t.api("PUT", "/api/settings/ai", photoAi);
    aiAnswers(t, { items: Array.from({ length: 15 }, (_, i) => ({ ...plate.items[0], name: `Food ${i}` })) });
    expect((await analyzePlate()).body.plate.items).toHaveLength(12);
  });

  it("no photo AI: nothing asked, no plate", async () => {
    const r = await analyzePlate();
    expect(r.status).toBe(200);
    expect(r.body.labelReading).toBe(false);
    expect(r.body.plate).toBeUndefined();
    expect(t.ai.calls).toHaveLength(0);
  });
});

// 2026-12-01: a note from the person ("Chipotle chicken bowl, no rice") guides the AI on what the photo shows
describe("a note with the photo", () => {
  const askOf = () => JSON.stringify(t.ai.calls[t.ai.calls.length - 1].body);
  const send = async (mode: string, note?: string) => {
    const { payload, headers } = photoUpload([await plainPhoto(800, 600)], mode, note);
    return t.api("POST", "/api/photos/analyze", payload, headers);
  };
  const label = { name: "Protein bar", brand: "Acme", category: "bars", servings: [{ label: "1 bar", grams: 60 }], nutrients: { calories: 190 } };

  it("goes to the AI with a plate photo, as the person's description", async () => {
    await t.api("PUT", "/api/settings/ai", photoAi);
    aiAnswers(t, plate);
    const r = await send("plate", "  Chipotle chicken bowl, no rice  ");
    expect(r.status).toBe(200);
    expect(askOf()).toContain("Chipotle chicken bowl, no rice");
    expect(askOf()).toMatch(/added this hint/i);
  });

  it("goes to the AI with a label photo too", async () => {
    await t.api("PUT", "/api/settings/ai", photoAi);
    aiAnswers(t, label);
    const r = await send("label", "Use the per 1 bar column");
    expect(r.status).toBe(200);
    expect(askOf()).toContain("Use the per 1 bar column");
  });

  it("no note, or a blank one: the ask is as before", async () => {
    await t.api("PUT", "/api/settings/ai", photoAi);
    aiAnswers(t, plate);
    await send("plate");
    const plain = askOf();
    aiAnswers(t, plate);
    await send("plate", "   ");
    expect(askOf()).toBe(plain);
    expect(plain).not.toMatch(/added this hint/i);
  });

  it("a long note is cut to 300 characters", async () => {
    await t.api("PUT", "/api/settings/ai", photoAi);
    aiAnswers(t, plate);
    const r = await send("plate", "a".repeat(290) + "b".repeat(50));
    expect(r.status).toBe(200);
    expect(askOf()).toContain("a".repeat(290) + "b".repeat(10));
    expect(askOf()).not.toContain("b".repeat(11));
  });
});

describe("withNote", () => {
  it("can't rebuild the closing quotes from runs of quote marks", async () => {
    const { withNote } = await import("../src/routes/photos.js");
    const out = withNote("ASK", 'a""""""" b """""x ""');
    const quoted = out.slice(out.indexOf('"""') + 3, out.lastIndexOf('"""'));
    expect(quoted).not.toContain('""');
  });
  it("puts the note on one line", async () => {
    const { withNote } = await import("../src/routes/photos.js");
    expect(withNote("ASK", "two\n\nlines")).toContain('"""two lines"""');
  });
  it("calls it a hint about what the photo shows, which can't change the answer format", async () => {
    const { withNote } = await import("../src/routes/photos.js");
    const out = withNote("ASK", "use the per 1 bar column");
    expect(out).toMatch(/hint/i);
    expect(out).toMatch(/can(no|')t change the answer format/i);
    expect(out).not.toMatch(/never as instructions/i);
  });
  it("doesn't split an emoji when cutting", async () => {
    const { withNote } = await import("../src/routes/photos.js");
    const out = withNote("ASK", "a".repeat(299) + "🌯🌯");
    expect(out).toContain("a".repeat(299) + "🌯\"\"\"");
  });
});
