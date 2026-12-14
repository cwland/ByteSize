import { afterAll, beforeAll, beforeEach, describe, expect, it, vi } from "vitest";
import { setupTestApp, type TestApp } from "./helpers.js";
import { asUser } from "./isolation.js";
import { foodCache } from "../src/db/schema.js";
import { HOME_AI, aiAnswers, aiSettings, lastAiPrompt, offKnows, offProduct } from "./foodFakes.js";

let t: TestApp;
beforeAll(async () => (t = await setupTestApp()));
beforeEach(async () => {
  await t.reset();
  await t.login(); // admin "alex"
});
afterAll(async () => t.close());

const shake = { name: "Morning protein shake", brand: "Fairlife", servings: [{ label: "1 bottle", ml: 340 }], nutrients: { calories: 150, protein_g: 30 } };

describe("my foods", () => {
  it("custom foods: create, find by a word from the middle of the name, edit, remove", async () => {
    const made = await t.api("POST", "/api/my-foods", shake);
    expect(made.status).toBe(200);
    expect(made.body.food).toEqual({
      kind: "user_food",
      id: expect.any(Number),
      name: "Morning protein shake",
      brand: "Fairlife",
      restaurant: false,
      icon: "🥤",
      barcode: null,
      servings: [{ label: "1 bottle", ml: 340 }],
      nutrients: { calories: 150, protein_g: 30 },
      aiFields: [],
      imageUrl: null,
      override: false,
      source: "mine",
      foodKind: "custom",
      start: { servingIndex: 0, unit: "serving", quantity: 1 },
    });
    const id = made.body.food.id;

    const found = await t.api("GET", "/api/my-foods?q=protein");
    expect(found.body.foods.map((f: any) => f.id)).toEqual([id]);
    expect((await t.api("GET", "/api/my-foods?q=lasagna")).body.foods).toEqual([]);
    expect((await t.api("GET", "/api/my-foods")).body.foods.map((f: any) => f.id)).toEqual([id]);
    const s = await t.api("GET", "/api/foods/search?q=protein");
    expect(s.body.groups[0]).toMatchObject({ source: "mine", foods: [{ id }] });

    const edited = await t.api("PATCH", `/api/my-foods/${id}`, { nutrients: { calories: 160, protein_g: 30, fiber_g: 1 }, brand: null });
    expect(edited.status).toBe(200);
    expect(edited.body.food).toMatchObject({ id, brand: null, nutrients: { calories: 160, protein_g: 30, fiber_g: 1 } });

    expect(await t.api("DELETE", `/api/my-foods/${id}`)).toMatchObject({ status: 200, body: { archived: false } }); // never logged: deleted
    expect((await t.api("GET", "/api/my-foods")).body.foods).toEqual([]);
    expect((await t.api("GET", "/api/foods/search?q=protein")).body.groups).toEqual([]);
    expect((await t.api("PATCH", `/api/my-foods/${id}`, { name: "Back" })).status).toBe(404);
  });

  it("rejects foods with made-up nutrients or no name", async () => {
    expect((await t.api("POST", "/api/my-foods", { ...shake, nutrients: { calories: -5 } })).status).toBe(400);
    expect((await t.api("POST", "/api/my-foods", { ...shake, nutrients: { vitamin_q: 5 } })).status).toBe(400);
    expect((await t.api("POST", "/api/my-foods", { ...shake, name: " " })).status).toBe(400);
    const bad = await t.api("POST", "/api/my-foods", { ...shake, barcode: "12ab" });
    expect([bad.status, bad.body.error]).toEqual([400, "That doesn't look like a barcode"]);
  });

  describe("only a name is needed (New food from a label photo, 2026-12-14)", () => {
    const servingsOf = async (body: object) => {
      const r = await t.api("POST", "/api/my-foods", { name: "Oat bar", nutrients: {}, ...body });
      expect(r.status, JSON.stringify(r.body)).toBe(200);
      return r.body.food.servings;
    };
    it('no servings at all saves one "1 serving"', async () => {
      expect(await servingsOf({ servings: [] })).toEqual([{ label: "1 serving" }]);
      expect(await servingsOf({})).toEqual([{ label: "1 serving" }]);
    });
    it('a blank first serving becomes "1 serving" and keeps its grams', async () => {
      expect(await servingsOf({ servings: [{ label: "  ", grams: 40 }] })).toEqual([{ label: "1 serving", grams: 40 }]);
    });
    it("renaming a food (no servings sent) keeps its servings", async () => {
      const made = await t.api("POST", "/api/my-foods", shake);
      const renamed = await t.api("PATCH", `/api/my-foods/${made.body.food.id}`, { name: "Shake" });
      expect(renamed.body.food.servings).toEqual([{ label: "1 bottle", ml: 340 }]);
    });
    it("blank later servings are dropped", async () => {
      expect(await servingsOf({ servings: [{ label: "1 bar", grams: 40 }, { label: "" }] })).toEqual([{ label: "1 bar", grams: 40 }]);
    });
  });

  it("same barcode twice for one user is 409, but two users may each have one", async () => {
    const first = await t.api("POST", "/api/my-foods", { ...shake, barcode: "012345678905" });
    expect(first.body.food.barcode).toBe("0012345678905");
    const dup = await t.api("POST", "/api/my-foods", { ...shake, name: "Other", barcode: "0012345678905" });
    expect([dup.status, dup.body.error]).toEqual([409, "You already have a food with this barcode"]);
    const other = await t.api("POST", "/api/my-foods", { ...shake, name: "Other" });
    const patch = await t.api("PATCH", `/api/my-foods/${other.body.food.id}`, { barcode: "0 12345 67890 5" });
    expect([patch.status, patch.body.error]).toEqual([409, "You already have a food with this barcode"]);
    // Keeping its own barcode isn't a conflict
    expect((await t.api("PATCH", `/api/my-foods/${first.body.food.id}`, { barcode: "012345678905", name: "Shake" })).status).toBe(200);

    const ben = asUser(t, (await t.createUser("ben")).token);
    expect((await ben("POST", "/api/my-foods", { ...shake, barcode: "012345678905" })).status).toBe(200);

    // Once archived, the barcode is free again
    await t.api("DELETE", `/api/my-foods/${first.body.food.id}`);
    expect((await t.api("POST", "/api/my-foods", { ...shake, barcode: "012345678905" })).status).toBe(200);
  });

  it("an override copies the cached food and keeps the rest", async () => {
    offKnows(t, { "0012345678905": offProduct("0012345678905", "Crunchy bar", 400) });
    const cached = (await t.api("GET", "/api/foods/barcode/012345678905")).body.food;
    const o = await t.api("POST", "/api/my-foods/override", { cacheId: cached.id, name: "Crunchy bar (real)", servings: [{ label: "1 bar", grams: 45 }] });
    expect(o.body.food).toMatchObject({ kind: "user_food", override: true, foodKind: "override", name: "Crunchy bar (real)", brand: "Acme", barcode: "0012345678905", icon: "🍿", servings: [{ label: "1 bar", grams: 45 }], nutrients: cached.nutrients });
    expect((await t.api("GET", "/api/my-foods")).body.foods.map((f: any) => f.id)).toEqual([o.body.food.id]);
    expect((await t.api("POST", "/api/my-foods/override", { cacheId: 999999 })).status).toBe(404);
  });
});

describe("AI estimate", () => {
  const burrito = {
    name: "Chicken burrito",
    brand: null,
    category: "burrito",
    servings: [{ label: "1 burrito", grams: 300 }],
    nutrients: { calories: 650, protein_g: 35, fiber_g: 8, carbs_g: 70, fat_g: 22, sodium_mg: 1400 },
  };

  it("AI estimate drafts a food and flags every value", async () => {
    await t.api("PUT", "/api/settings/ai", aiSettings);
    aiAnswers(t, burrito);
    const r = await t.api("POST", "/api/ai/estimate", { text: "a chicken burrito from the food truck" });
    expect(r.status).toBe(200);
    expect(r.body.food).toEqual({
      name: "Chicken burrito",
      brand: null,
      category: "burrito",
      icon: "🍗", // no rule for burritos, so the name decides
      barcode: null,
      servings: [{ label: "1 burrito", grams: 300 }],
      nutrients: burrito.nutrients,
      aiFields: ["calories", "protein_g", "fiber_g", "carbs_g", "fat_g", "sodium_mg"],
      imageUrl: null,
      override: false,
      source: "ai",
    });
    expect(lastAiPrompt(t)).toContain("a chicken burrito from the food truck");
    expect(lastAiPrompt(t)).toMatch(/nutrition label/i);

    // Saved as is it stays "ai"; once a value is edited, it's the person's and that value isn't flagged
    const d = r.body.food;
    const saved = await t.api("POST", "/api/my-foods", { name: d.name, brand: d.brand, barcode: null, servings: d.servings, nutrients: d.nutrients, category: d.category, aiFields: d.aiFields });
    expect(saved.body.food).toMatchObject({ source: "ai", aiFields: r.body.food.aiFields, foodKind: "custom" }); // an AI estimate is one of my foods
    const edited = await t.api("PATCH", `/api/my-foods/${saved.body.food.id}`, { nutrients: { ...burrito.nutrients, calories: 700 } });
    expect(edited.body.food.source).toBe("mine");
    expect(edited.body.food.aiFields).toEqual(["protein_g", "fiber_g", "carbs_g", "fat_g", "sodium_mg"]);
    // The web app sends the subset itself (fields the person edited removed), with blank brand/barcode as null
    const web = await t.api("PATCH", `/api/my-foods/${saved.body.food.id}`, { name: "Burrito", brand: null, barcode: null, servings: burrito.servings, nutrients: { ...burrito.nutrients, calories: 700, fat_g: 25 }, aiFields: ["protein_g", "fiber_g"] });
    expect(web.status).toBe(200);
    expect(web.body.food).toMatchObject({ brand: null, barcode: null, aiFields: ["protein_g", "fiber_g"], source: "mine" });
  });

  describe("a branded product a food database knows: its serving, not the AI's guess", () => {
    const mixGuess = {
      name: "Hills Sugar-Free French Vanilla Instant Cappuccino Mix", brand: "Hills Bros", category: "beverage mix",
      servings: [{ label: "3 tablespoons (dry mix)", grams: 21 }], nutrients: { calories: 70, carbs_g: 14 }, assumed: false,
    };
    const keep = (row: Record<string, unknown>) => t.db.insert(foodCache).values({ source: "fatsecret", sourceId: "2099813", name: "Sugar Free French Vanilla Cappuccino", brand: "Hills Bros.", servings: [{ label: "2.5 tbsp" }], nutrients: { calories: 70 }, ...row });

    it("takes the kept database food's serving when its calories agree", async () => {
      await t.api("PUT", "/api/settings/ai", aiSettings);
      await keep({});
      aiAnswers(t, mixGuess);
      const r = await t.api("POST", "/api/ai/estimate", { text: "hills sugar free french vanilla cappuccino" });
      expect(r.status).toBe(200);
      expect(r.body.food.servings[0]).toEqual({ label: "2.5 tbsp" });
      expect(r.body.food.nutrients.calories).toBe(70);
      const saved = await t.api("POST", "/api/my-foods", { name: r.body.food.name, brand: r.body.food.brand, servings: r.body.food.servings, nutrients: r.body.food.nutrients });
      expect(saved.body.food.start).toEqual({ servingIndex: 1, unit: "serving", quantity: 2.5 }); // saved, it opens at 2½ | tbsp
    });

    it("keeps the AI's serving when the calories disagree, or nothing kept is that product", async () => {
      await t.api("PUT", "/api/settings/ai", aiSettings);
      await keep({ nutrients: { calories: 140 } });
      await keep({ sourceId: "x", name: "Sugar Free Hazelnut Coffee", nutrients: { calories: 70 } });
      aiAnswers(t, mixGuess);
      const r = await t.api("POST", "/api/ai/estimate", { text: "hills cappuccino" });
      expect(r.body.food.servings[0]).toEqual({ label: "3 tablespoons (dry mix)", grams: 21 });
    });

    it("a food with no brand is left as the AI drafted it", async () => {
      await t.api("PUT", "/api/settings/ai", aiSettings);
      await keep({ name: "Chicken burrito", brand: null, servings: [{ label: "1 burrito", grams: 250 }], nutrients: { calories: 650 } });
      aiAnswers(t, burrito);
      const r = await t.api("POST", "/api/ai/estimate", { text: "chicken burrito" });
      expect(r.body.food.servings).toEqual([{ label: "1 burrito", grams: 300 }]);
    });
  });

  it("an AI answer that isn't a food is a clear error", async () => {
    await t.api("PUT", "/api/settings/ai", aiSettings);
    aiAnswers(t, { hello: "there" });
    const r = await t.api("POST", "/api/ai/estimate", { text: "a chicken burrito" });
    expect(r.status).toBe(502);
    expect(r.body.error).toMatch(/AI/);
  });

  it("room to answer: 4,000 tokens, and OpenRouter is asked to think only a little", async () => {
    await t.api("PUT", "/api/settings/ai", { ...aiSettings, services: [{ name: "Cloud", provider: "openrouter", apiKey: "or-key", model: "thinker" }] });
    aiAnswers(t, burrito);
    expect((await t.api("POST", "/api/ai/estimate", { text: "a chicken burrito" })).status).toBe(200);
    expect(t.ai.calls[0].body).toMatchObject({ max_tokens: 4000, reasoning: { effort: "low" } });
  });

  it("the AI assumes the most likely food; a guess worth confirming comes back as Did you mean", async () => {
    await t.api("PUT", "/api/settings/ai", aiSettings);
    aiAnswers(t, { ...burrito, name: "Cheerios", brand: "General Mills", category: "cereal", assumed: true, interpretedAs: "Cheerios" });
    const r = await t.api("POST", "/api/ai/estimate", { text: "cherios" });
    expect(r.status).toBe(200);
    expect(r.body).toMatchObject({ assumed: true, interpretedAs: "Cheerios", food: { name: "Cheerios", source: "ai" } });
    expect(lastAiPrompt(t)).toMatch(/most likely food/i);
    expect(lastAiPrompt(t)).toMatch(/misspell/i);
    expect(lastAiPrompt(t)).toContain("interpretedAs");
    // only when it changed or guessed what was typed, never when it merely reworded clear words (§37)
    expect(lastAiPrompt(t)).toMatch(/only when you changed or guessed what was typed/i);
    expect(lastAiPrompt(t)).toMatch(/not when you only reworded/i);
    expect(lastAiPrompt(t)).toMatch(/a large banana\W+named as\W+Banana, large\W+is not assumed/);

    // What it was typed as: nothing to confirm
    aiAnswers(t, burrito);
    const plain = await t.api("POST", "/api/ai/estimate", { text: "a chicken burrito" });
    expect(plain.body.assumed).toBe(false);
    expect(plain.body).not.toHaveProperty("interpretedAs");

    // assumed without saying what it took it to mean: its name is what it understood
    aiAnswers(t, { ...burrito, name: "Cheerios", assumed: true });
    expect((await t.api("POST", "/api/ai/estimate", { text: "cherios" })).body).toMatchObject({ assumed: true, interpretedAs: "Cheerios" });
    // a wrong-shaped assumed / interpretedAs is ignored, the estimate still stands
    aiAnswers(t, { ...burrito, assumed: "yes", interpretedAs: 42 });
    expect((await t.api("POST", "/api/ai/estimate", { text: "a chicken burrito" })).body).toMatchObject({ assumed: false, food: { name: "Chicken burrito" } });
  });

  it("when the AI truly can't guess: says so plainly", async () => {
    await t.api("PUT", "/api/settings/ai", aiSettings);
    aiAnswers(t, { unknown: true });
    const r = await t.api("POST", "/api/ai/estimate", { text: "zxqv blorp" });
    expect(r).toMatchObject({ status: 422, body: { error: "Couldn't work out what that is. Try describing it differently." } });
  });

  it("errors don't name the AI service", async () => {
    await t.api("PUT", "/api/settings/ai", aiSettings);
    t.ai.respond = () => ({ status: 200, json: { choices: [{ finish_reason: "length", message: { content: '{"name": "Chee' } }] } });
    const r = await t.api("POST", "/api/ai/estimate", { text: "cherios" });
    expect(r).toMatchObject({ status: 502, body: { error: "The AI couldn't estimate that. Try again, or describe it differently." } });
    t.ai.down = true;
    expect((await t.api("POST", "/api/ai/estimate", { text: "cherios" })).body.error).toBe("The AI couldn't estimate that. Try again, or describe it differently.");
  });

  it("progress as it works (asked for as lines): says when another AI is tried, then the estimate", async () => {
    await t.api("PUT", "/api/settings/ai", { ...aiSettings, services: [...aiSettings.services, { name: "Cloud", provider: "openrouter", apiKey: "or-key", model: "small" }] });
    t.ai.respond = (url: string) =>
      url.startsWith(HOME_AI) ? { status: 503, json: { error: { message: "loading model" } } } : { status: 200, json: { choices: [{ message: { content: JSON.stringify(burrito) } }] } };
    const r = await t.api("POST", "/api/ai/estimate", { text: "a chicken burrito" }, { accept: "application/x-ndjson" });
    expect(r.status).toBe(200);
    expect(r.headers["content-type"]).toMatch(/application\/x-ndjson/);
    // not held back by a reverse proxy (nginx buffers answers unless told not to), never cached
    expect(r.headers["x-accel-buffering"]).toBe("no");
    expect(r.headers["cache-control"]).toBe("no-store");
    const lines = String(r.body).trim().split("\n").map((l) => JSON.parse(l));
    expect(lines).toEqual([{ progress: "another" }, { food: expect.objectContaining({ name: "Chicken burrito" }), assumed: false }]);
    expect(String(r.body)).not.toMatch(/Home AI|Cloud/); // no service names

    // A failure comes as the last line (the status line was already sent)
    t.ai.down = true;
    const bad = await t.api("POST", "/api/ai/estimate", { text: "a chicken burrito" }, { accept: "application/x-ndjson" });
    const last = String(bad.body).trim().split("\n").map((l) => JSON.parse(l)).at(-1);
    expect(last).toEqual({ error: "The AI couldn't estimate that. Try again, or describe it differently.", status: 502 });
    // ...but problems found before it starts are plain errors as before
    expect((await t.api("POST", "/api/ai/estimate", { text: "" }, { accept: "application/x-ndjson" })).status).toBe(400);
  });

  it("Cancel: the person going away stops the AI request too", async () => {
    await t.api("PUT", "/api/settings/ai", aiSettings);
    t.ai.respond = () => new Promise<never>(() => {}); // thinking for a long time
    const address = await t.app.listen({ port: 0, host: "127.0.0.1" }); // closed with the app after these tests
    {
      const stop = new AbortController();
      const asking = fetch(`${address}/api/ai/estimate`, {
        method: "POST",
        headers: { "content-type": "application/json", accept: "application/x-ndjson", authorization: `Bearer ${t.getToken()}` },
        body: JSON.stringify({ text: "a chicken burrito" }),
        signal: stop.signal,
      }).then((res) => res.text());
      asking.catch(() => {});
      await vi.waitFor(() => expect(t.ai.calls).toHaveLength(1));
      stop.abort();
      await vi.waitFor(() => expect(t.ai.calls[0].signal?.aborted).toBe(true));
    }
  });

  it("AI off → 503 'Set up an AI service first'", async () => {
    const r = await t.api("POST", "/api/ai/estimate", { text: "a chicken burrito" });
    expect(r).toMatchObject({ status: 503, body: { error: "Set up an AI service first" } });
    const food = (await t.api("POST", "/api/my-foods", shake)).body.food;
    const g = await t.api("POST", "/api/ai/fill-gaps", { food: { kind: "user_food", id: food.id } });
    expect(g).toMatchObject({ status: 503, body: { error: "Set up an AI service first" } });
    expect(t.ai.calls).toEqual([]);
  });

  it("fill gaps returns only the missing nutrients", async () => {
    await t.api("PUT", "/api/settings/ai", aiSettings);
    const food = (await t.api("POST", "/api/my-foods", shake)).body.food; // calories and protein known
    aiAnswers(t, { nutrients: { calories: 999, protein_g: 1, fiber_g: 0.5, sodium_mg: 230, potassium_mg: null } });
    const r = await t.api("POST", "/api/ai/fill-gaps", { food: { kind: "user_food", id: food.id } });
    expect(r.status).toBe(200);
    expect(r.body).toEqual({ nutrients: { fiber_g: 0.5, sodium_mg: 230 }, aiFields: ["fiber_g", "sodium_mg"] });
    expect(lastAiPrompt(t)).toContain("fiber_g");
    expect(lastAiPrompt(t)).toContain("Morning protein shake");
    // A draft: nothing is saved
    expect((await t.api("GET", "/api/my-foods")).body.foods[0].nutrients).toEqual({ calories: 150, protein_g: 30 });

    // Cached foods can be filled too
    offKnows(t, { "0012345678905": offProduct("0012345678905", "Crunchy bar", 400) });
    const cached = (await t.api("GET", "/api/foods/barcode/0012345678905")).body.food;
    aiAnswers(t, { nutrients: { fiber_g: 3, calories: 1 } });
    const c = await t.api("POST", "/api/ai/fill-gaps", { food: { kind: "cache", id: cached.id } });
    expect(c.body).toEqual({ nutrients: { fiber_g: 3 }, aiFields: ["fiber_g"] });
    expect((await t.api("POST", "/api/ai/fill-gaps", { food: { kind: "cache", id: 999999 } })).status).toBe(404);
  });
});
