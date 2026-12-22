// Migration 0035 (nutrient targets) on accounts saved in the 0034 shape: today's plan gains the five targets as a new
// row, older rows stay as they were.
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { asc, eq, sql } from "drizzle-orm";
import { migrate } from "drizzle-orm/node-postgres/migrator";
import { runMigrations } from "../src/db/migrate.js";
import { targets } from "../src/db/schema.js";
import { addDays, localDay } from "../src/lib/days.js";
import { nutrientTargets } from "../src/lib/plans.js";
import { setupTestApp, type TestApp } from "./helpers.js";

const drizzleDir = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../drizzle");

function migrationsUpTo(tag: string): string {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "bytesize-mig-"));
  fs.cpSync(drizzleDir, dir, { recursive: true });
  const journalPath = path.join(dir, "meta/_journal.json");
  const journal = JSON.parse(fs.readFileSync(journalPath, "utf8"));
  const end = journal.entries.findIndex((e: { tag: string }) => e.tag === tag);
  if (end < 0) throw new Error(`No migration ${tag}`);
  journal.entries = journal.entries.slice(0, end + 1);
  fs.writeFileSync(journalPath, JSON.stringify(journal));
  return dir;
}

// Two calorie/protein pairs, so the SQL is held to the same answers as lib/plans.ts
const OLD = { calories: { min: 1500, max: 1700 }, protein: { min: 110.5, max: 130 } };
const NOW = { calories: { min: 1937, max: 2037 }, protein: { min: 162, max: 180 } };

let t: TestApp;
const ids: Record<string, number> = {};
const zones: Record<string, string> = { two: "Pacific/Kiritimati", today: "America/Denver", odd: "Not/AZone", none: "UTC", extreme: "UTC", ahead: "UTC" };
const todayIn = (name: string) => localDay(name === "odd" ? "UTC" : zones[name], new Date());

beforeAll(async () => {
  t = await setupTestApp({}, undefined, async (db) => {
    await migrate(db, { migrationsFolder: migrationsUpTo("0034_combine_same_food") });
    for (const [name, zone] of Object.entries(zones)) {
      const r = await db.execute<{ id: number }>(sql`insert into users (username, password_hash, timezone) values (${name}, 'x', ${zone}) returning id`);
      ids[name] = r.rows[0].id;
    }
    const add = (name: string, day: string, plan: string | null, x: typeof OLD) =>
      db.execute(sql`insert into targets (user_id, effective_from, plan, calories_min, calories_max, protein_min, protein_max, fiber_min, fiber_max, water_min, water_max)
        values (${ids[name]}, ${day}, ${plan}, ${x.calories.min}, ${x.calories.max}, ${x.protein.min}, ${x.protein.max}, 30, 35, 1893, 3785)`);
    await add("two", "2026-11-01", null, OLD);
    await add("two", "2026-11-20", "steady", NOW);
    await add("today", todayIn("today"), null, OLD);
    await add("odd", "2026-11-01", null, OLD);
    await add("extreme", "2026-11-01", null, { calories: { min: 800, max: 900 }, protein: { min: 250, max: 300 } });
    // Picked a plan, then moved to a time zone further west: the row in force from tomorrow
    await add("ahead", "2026-11-01", null, OLD);
    await add("ahead", addDays(todayIn("ahead"), 2), "steady", NOW);
    await runMigrations(db);
  });
});
afterAll(async () => t.close());

const rowsOf = (name: string) => t.db.select().from(targets).where(eq(targets.userId, ids[name])).orderBy(asc(targets.id));
const five = (r: typeof targets.$inferSelect) => ({
  carbs_g: { min: r.carbsMin, max: r.carbsMax },
  fat_g: { min: r.fatMin, max: r.fatMax },
  saturated_fat_g: { min: r.saturatedFatMin, max: r.saturatedFatMax },
  added_sugar_g: { min: r.addedSugarMin, max: r.addedSugarMax },
  sodium_mg: { min: r.sodiumMin, max: r.sodiumMax },
});

describe("migration 0035", () => {
  it("adds one row from the person's own today, copying the plan in force; older rows keep no nutrient targets", async () => {
    const rows = await rowsOf("two");
    expect(rows).toHaveLength(3);
    for (const r of rows.slice(0, 2)) expect(Object.values(five(r)).every((x) => x.min === null && x.max === null)).toBe(true);
    // The day may turn while the test runs
    expect([todayIn("two"), addDays(todayIn("two"), -1)]).toContain(rows[2].effectiveFrom);
    expect(rows[2]).toMatchObject({ plan: "steady", caloriesMin: 1937, caloriesMax: 2037, proteinMin: 162, proteinMax: 180, fiberMin: 30, fiberMax: 35, waterMin: 1893, waterMax: 3785 });
    expect(five(rows[2])).toEqual(nutrientTargets(NOW.calories, NOW.protein));
  });
  it("a plan set today is followed by the filled-in one", async () => {
    const rows = await rowsOf("today");
    expect(rows).toHaveLength(2);
    expect(rows[1].effectiveFrom >= rows[0].effectiveFrom).toBe(true);
    expect(five(rows[1])).toEqual(nutrientTargets(OLD.calories, OLD.protein));
  });
  it("a plan that starts after today gets the targets on its own row, so they don't vanish when it starts", async () => {
    const [past, future, today] = await rowsOf("ahead");
    expect(past.sodiumMax).toBeNull();
    expect(future.effectiveFrom > today.effectiveFrom).toBe(true);
    expect(five(future)).toEqual(nutrientTargets(NOW.calories, NOW.protein));
    expect(five(today)).toEqual(nutrientTargets(OLD.calories, OLD.protein));
  });
  it("a time zone PostgreSQL doesn't know uses UTC; carbs stay at 0 when protein takes it all; no plan stays no plan", async () => {
    expect((await rowsOf("odd"))).toHaveLength(2);
    expect(five((await rowsOf("extreme"))[1]).carbs_g).toEqual({ min: 0, max: 0 });
    expect(await rowsOf("none")).toEqual([]);
  });
});
