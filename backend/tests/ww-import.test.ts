import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { and, eq } from "drizzle-orm";
import { setupTestApp, type TestApp } from "./helpers.js";
import { logEntries, userFoods, users } from "../src/db/schema.js";
import { convertWwExport, importWw, parseWwArgs, type WwExport } from "../src/lib/wwImport.js";

// npm run import-ww: food log history from a Weight Watchers export (raw my-day + food API responses),
// logged as entries that keep their own copy of each food (source "import"); never adds foods.

type Portion = { _id: string; name: string; size: number; weight?: number | null; weightType?: string; nutrition: Record<string, number | boolean | null> };
type Food = { name: string; section?: string; portions: Portion[] };

const CHICKEN: Food = {
  name: "Hawaiian-Style Chicken",
  section: "Acme Foods",
  portions: [
    { _id: "p-oz", name: "oz", size: 5, weight: 140, weightType: "g", nutrition: { calories: 160, protein: 20, fat: 2.5, carbs: 13, fiber: 1, sugar: 9, addedSugar: 0, saturatedFat: 0, sodium: 650, carbsWithoutFiber: 12, salt: 0, alcohol: 0, isEstimatedSugar: false } },
    { _id: "p-cup", name: "cup(s)", size: 1, weight: 200, weightType: "g", nutrition: { calories: 230, protein: 29 } },
  ],
};
const MILK: Food = { name: "2% ultra-filtered milk", section: "Dairyco", portions: [{ _id: "p-ml", name: "ml", size: 200, weight: 200, weightType: "ml", nutrition: { calories: 100, protein: 13 } }] };
const ROLL: Food = { name: "Spring Roll", section: "", portions: [{ _id: "p-roll", name: "item(s)", size: 2, weight: 3.5, weightType: "oz", nutrition: { calories: 240 } }] };
const TACO: Food = { name: "street taco", portions: [{ _id: "p-taco", name: "taco(s)", size: 1, weight: 1, weightType: "serving", nutrition: { calories: 166, sugarAlcohol: 1 } }] };
const FOODS: Record<string, Food> = { chicken: CHICKEN, milk: MILK, roll: ROLL, taco: TACO };

type Logged = { food: string; portion: string; qty: number; at?: string; id?: string };
let seq = 0;
function exportOf(days: Record<string, Partial<Record<"morning" | "midday" | "evening" | "anytime", Logged[]>>>): WwExport {
  const entry = (day: string, meal: string, l: Logged) => {
    const f = FOODS[l.food];
    const p = f.portions.find((x) => x._id === l.portion)!;
    return { entryId: l.id ?? `e${++seq}`, _id: l.food, trackedDate: day, timeOfDay: meal, eventAt: l.at ?? `${day}T15:00:00.000Z`, portionId: p._id, portionSize: l.qty, quantity: l.qty, portionName: p.name, name: f.name, nutritionData: {} };
  };
  return {
    exportInfo: { range: ["2026-09-13", "2026-09-20"] },
    days: Object.fromEntries(
      Object.entries(days).map(([day, meals]) => [
        day,
        { today: { pointsDetails: { localDate: day }, trackedFoods: Object.fromEntries(Object.entries(meals).map(([m, list]) => [m, list!.map((l) => entry(day, m, l))])) } },
      ])
    ),
    foods: Object.fromEntries(Object.entries(FOODS).map(([id, f]) => [id, { data: { _id: id, name: f.name, _sectionName: f.section ?? "", portions: f.portions } }])),
  } as unknown as WwExport;
}

describe("converting (pure)", () => {
  it("maps WW meals to breakfast, lunch, dinner and snacks", () => {
    const x = exportOf({ "2026-09-13": { morning: [{ food: "milk", portion: "p-ml", qty: 200 }], midday: [{ food: "milk", portion: "p-ml", qty: 200 }], evening: [{ food: "milk", portion: "p-ml", qty: 200 }], anytime: [{ food: "milk", portion: "p-ml", qty: 200 }] } });
    expect(convertWwExport(x).entries.map((e) => e.meal).sort()).toEqual(["breakfast", "dinner", "lunch", "snacks"]);
  });

  it("logs the WW portion as the serving, the amount as servings of it, and scales the nutrients", () => {
    const [e] = convertWwExport(exportOf({ "2026-09-13": { evening: [{ food: "chicken", portion: "p-cup", qty: 1.5 }] } })).entries;
    expect(e).toMatchObject({ day: "2026-09-13", name: "Hawaiian-Style Chicken", brand: "Acme Foods", servings: [{ label: "1 cup(s)", grams: 200 }], servingIndex: 0, unit: "serving", quantity: 1.5, fraction: 1 });
    expect(e.perServing.calories).toBe(230);
    expect(e.nutrients.calories).toBe(345);
    expect(e.nutrients.protein_g).toBeCloseTo(43.5);
  });

  it("uses the portion the entry was logged in, not the food's first one", () => {
    const [e] = convertWwExport(exportOf({ "2026-09-13": { midday: [{ food: "chicken", portion: "p-cup", qty: 2 }] } })).entries;
    expect(e.servings).toEqual([{ label: "1 cup(s)", grams: 200 }]);
    expect(e.nutrients.calories).toBeCloseTo(460);
  });

  it("renames WW nutrients to ByteSize's and drops the ones ByteSize doesn't keep", () => {
    const [e] = convertWwExport(exportOf({ "2026-09-13": { evening: [{ food: "chicken", portion: "p-oz", qty: 5 }] } })).entries;
    expect(e.perServing).toEqual({ calories: 160, protein_g: 20, fat_g: 2.5, carbs_g: 13, fiber_g: 1, sugar_g: 9, added_sugar_g: 0, saturated_fat_g: 0, sodium_mg: 650 });
    const [taco] = convertWwExport(exportOf({ "2026-09-13": { evening: [{ food: "taco", portion: "p-taco", qty: 1 }] } })).entries;
    expect(taco.perServing).toEqual({ calories: 166, sugar_alcohol_g: 1 });
  });

  it("keeps a weight in ml as ml, turns oz into grams, and leaves a serving-only portion without a weight", () => {
    const one = (food: string, portion: string, qty: number) => convertWwExport(exportOf({ "2026-09-13": { evening: [{ food, portion, qty }] } })).entries[0];
    expect(one("milk", "p-ml", 400).servings).toEqual([{ label: "200 ml", ml: 200 }]);
    expect(one("roll", "p-roll", 2).servings[0].grams).toBeCloseTo(99.22, 2);
    expect(one("taco", "p-taco", 1).servings).toEqual([{ label: "1 taco(s)" }]);
  });

  it("logs a portion that is itself a weight or volume unit in that unit, so it reads '50 g' not '50 × 1 gm'", () => {
    FOODS.turkey = { name: "Deli turkey", portions: [{ _id: "p-g", name: "gm", size: 1, weight: 1, weightType: "g", nutrition: { calories: 0.98 } }] };
    FOODS.cantaloupe = { name: "Cantaloupe", portions: [{ _id: "p-1oz", name: "oz", size: 1, weight: 28.35, weightType: "g", nutrition: { calories: 9.6 } }] };
    FOODS.shake = { name: "Shake", portions: [{ _id: "p-floz", name: "fl oz", size: 1, weight: 29.57, weightType: "ml", nutrition: { calories: 15 } }] };
    const one = (food: string, portion: string, qty: number) => convertWwExport(exportOf({ "2026-09-13": { evening: [{ food, portion, qty }] } })).entries[0];
    expect(one("turkey", "p-g", 50)).toMatchObject({ unit: "g", quantity: 50, servings: [{ label: "1 g", grams: 1 }] });
    expect(one("turkey", "p-g", 50).nutrients.calories).toBe(49);
    expect(one("cantaloupe", "p-1oz", 6.38)).toMatchObject({ unit: "oz", quantity: 6.38 });
    expect(one("cantaloupe", "p-1oz", 6.38).nutrients.calories).toBe(61);
    expect(one("shake", "p-floz", 4)).toMatchObject({ unit: "fl_oz", quantity: 4 });
    expect(one("shake", "p-floz", 4).nutrients.calories).toBe(60);
    expect(one("chicken", "p-oz", 7.5)).toMatchObject({ unit: "oz", quantity: 7.5, servings: [{ label: "5 oz", grams: 141.75 }] }); // the unit's own weight, so totals match WW
    expect(one("chicken", "p-oz", 7.5).nutrients.calories).toBe(240);
  });

  it("leaves the brand empty when WW has none", () => {
    const [e] = convertWwExport(exportOf({ "2026-09-13": { evening: [{ food: "roll", portion: "p-roll", qty: 2 }] } })).entries;
    expect(e.brand).toBeNull();
  });

  it("keeps when each entry was logged", () => {
    const [e] = convertWwExport(exportOf({ "2026-09-13": { evening: [{ food: "milk", portion: "p-ml", qty: 200, at: "2026-09-14T01:56:44.014Z" }] } })).entries;
    expect(e.loggedAt.toISOString()).toBe("2026-09-14T01:56:44.014Z");
  });

  it("takes only the days from..to, inclusive", () => {
    const x = exportOf({ "2026-09-13": { morning: [{ food: "milk", portion: "p-ml", qty: 200 }] }, "2026-09-14": { morning: [{ food: "milk", portion: "p-ml", qty: 200 }] }, "2026-09-15": { morning: [{ food: "milk", portion: "p-ml", qty: 200 }] } });
    expect(convertWwExport(x, { to: "2026-09-14" }).entries.map((e) => e.day)).toEqual(["2026-09-13", "2026-09-14"]);
    expect(convertWwExport(x, { from: "2026-09-14" }).entries.map((e) => e.day)).toEqual(["2026-09-14", "2026-09-15"]);
  });

  it("refuses an entry whose food or portion isn't in the export, naming it", () => {
    const x = exportOf({ "2026-09-13": { morning: [{ food: "milk", portion: "p-ml", qty: 200 }] } });
    (x.days["2026-09-13"].today.trackedFoods!.morning[0] as { portionId: string }).portionId = "gone";
    expect(() => convertWwExport(x)).toThrow(/2% ultra-filtered milk.*2026-09-13/);
  });
});

describe("arguments", () => {
  it("needs a file and a user, and reads the rest", () => {
    expect(parseWwArgs(["--file", "/x.json", "--user", "member"])).toEqual({ file: "/x.json", username: "member", from: undefined, to: undefined, replace: false, dryRun: false });
    expect(parseWwArgs(["--file=/x.json", "--user=member", "--to", "2026-11-20", "--from", "2026-09-13", "--replace", "--dry-run"])).toEqual({ file: "/x.json", username: "member", from: "2026-09-13", to: "2026-11-20", replace: true, dryRun: true });
    expect(() => parseWwArgs(["--user", "member"])).toThrow(/--file/);
    expect(() => parseWwArgs(["--file", "/x.json"])).toThrow(/--user/);
    expect(() => parseWwArgs(["--file", "/x.json", "--user", "member", "--to", "Nov 20"])).toThrow(/YYYY-MM-DD/);
    expect(() => parseWwArgs(["--file", "/x.json", "--user", "member", "--nope"])).toThrow();
  });
});

describe("importing", () => {
  let t: TestApp;
  beforeAll(async () => (t = await setupTestApp()));
  beforeEach(async () => {
    await t.reset();
    await t.login();
  });
  afterAll(async () => t.close());

  const x = () =>
    exportOf({
      "2026-09-13": { morning: [{ food: "milk", portion: "p-ml", qty: 200 }], evening: [{ food: "chicken", portion: "p-oz", qty: 5 }, { food: "chicken", portion: "p-oz", qty: 5 }] },
      "2026-09-14": { midday: [{ food: "roll", portion: "p-roll", qty: 2 }] },
    });
  const rows = (userId: number) => t.db.select().from(logEntries).where(eq(logEntries.userId, userId));
  const opts = (o: Partial<Parameters<typeof importWw>[2]> = {}) => ({ username: "member", replace: false, dryRun: false, ...o });

  it("writes one entry per WW entry to that account only, as imported copies, adding no foods", async () => {
    const member = await t.createUser("member");
    const other = await t.createUser("someone");
    const r = await importWw(t.db, x(), opts());
    expect(r).toMatchObject({ username: "member", written: 4, days: 2, removed: 0 });
    const mine = await rows(member.id);
    expect(mine).toHaveLength(4); // the same food twice in one meal stays two lines
    expect(mine.every((e) => e.source === "import" && e.sourceRef === null && e.aiEstimated === false)).toBe(true);
    expect(mine.find((e) => e.meal === "breakfast")).toMatchObject({ day: "2026-09-13", name: "2% ultra-filtered milk", unit: "ml", quantity: 200, icon: expect.any(String) });
    expect(await rows(other.id)).toHaveLength(0);
    expect(await t.db.select().from(userFoods)).toHaveLength(0);
  });

  it("writes nothing on a dry run but says what it would do", async () => {
    const member = await t.createUser("member");
    const r = await importWw(t.db, x(), opts({ dryRun: true }));
    expect(r).toMatchObject({ written: 0, wouldWrite: 4, days: 2 });
    expect(await rows(member.id)).toHaveLength(0);
  });

  it("refuses to import twice, and --replace swaps the earlier import without touching other entries", async () => {
    const member = await t.createUser("member");
    await importWw(t.db, x(), opts());
    await expect(importWw(t.db, x(), opts())).rejects.toThrow(/already.*--replace/);
    await t.db.insert(logEntries).values({ userId: member.id, day: "2026-09-15", meal: "lunch", name: "Typed in ByteSize", icon: "🍽️", source: "ai", unit: "serving", quantity: 1, perServing: {}, servings: [{ label: "1" }], nutrients: {} });
    const r = await importWw(t.db, x(), opts({ replace: true }));
    expect(r).toMatchObject({ removed: 4, written: 4 });
    expect(await rows(member.id)).toHaveLength(5);
  });

  it("refuses when the account already has its own food on an imported day, naming the days", async () => {
    const member = await t.createUser("member");
    await t.db.insert(logEntries).values({ userId: member.id, day: "2026-09-14", meal: "lunch", name: "Typed in ByteSize", icon: "🍽️", source: "ai", unit: "serving", quantity: 1, perServing: {}, servings: [{ label: "1" }], nutrients: {} });
    await expect(importWw(t.db, x(), opts())).rejects.toThrow(/2026-09-14/);
    expect(await rows(member.id)).toHaveLength(1);
  });

  it("shows imported entries in the account's day view with their totals, and they can be edited", async () => {
    const member = await t.createUser("member");
    t.setToken(member.token);
    await importWw(t.db, x(), opts());
    const day = (await t.api("GET", "/api/day/2026-09-13")).body;
    expect(day.entries).toHaveLength(3);
    expect(day.totals.calories).toBe(420); // 100 milk + 160 + 160 chicken
    const roll = (await t.api("GET", "/api/day/2026-09-14")).body.entries[0];
    expect(roll).toMatchObject({ name: "Spring Roll", source: "import", quantity: 1 });
    const edited = await t.api("PATCH", `/api/log/${roll.id}`, { quantity: 2 });
    expect(edited.status).toBe(200);
    expect(edited.body.entry.nutrients.calories).toBe(480);
  });

  it("refuses an account that doesn't exist", async () => {
    await expect(importWw(t.db, x(), opts({ username: "nobody" }))).rejects.toThrow(/nobody/);
  });

  it("finds the account whatever the case of its name", async () => {
    const member = await t.createUser("member");
    await importWw(t.db, x(), opts({ username: "Member" }));
    expect(await rows(member.id)).toHaveLength(4);
    expect((await t.db.select().from(users).where(and(eq(users.id, member.id)))).length).toBe(1);
  });
});
