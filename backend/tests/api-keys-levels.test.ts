import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { eq } from "drizzle-orm";
import { setupTestApp, type TestApp } from "./helpers.js";
import { asUser, twoUsers } from "./isolation.js";
import { users } from "../src/db/schema.js";
import { logEvent, logsSettled } from "../src/lib/appLog.js";
import { ADMIN_KEY_ONLY, ADMIN_MAKES_ADMIN_KEYS, BAD_KEY, CANT_EDIT_FOODS, KEYS_CANT } from "../src/lib/apiKeys.js";

// The two key levels added with the MCP server: "Read, log and edit foods" and "Admin" (admin keys only for admins)
let t: TestApp;
beforeAll(async () => (t = await setupTestApp()));
beforeEach(async () => {
  await t.reset();
  await t.login(); // admin "alex"
});
afterAll(async () => t.close());

const DAY = "2026-11-10";
type As = (m: string, url: string, body?: unknown) => Promise<{ status: number; body: any }>;
async function newKey(access: string, as: As = t.api) {
  const r = await as("POST", "/api/keys", { name: `${access} key`, access });
  expect(r.status, JSON.stringify(r.body)).toBe(201);
  return r.body.key as string;
}
async function withKey(key: string, method: string, url: string, body?: unknown, headers: Record<string, string> = {}) {
  const res = await t.app.inject({ method: method as "GET", url, payload: body as object, headers: { authorization: `Bearer ${key}`, ...headers } });
  return { status: res.statusCode, body: res.body ? res.json() : null };
}

describe("Read, log and edit foods", () => {
  it("adds and changes My Foods; a log key can't", async () => {
    const edit = await newKey("edit");
    const made = await withKey(edit, "POST", "/api/my-foods", { name: "Test bar", servings: [{ label: "1 bar", grams: 40 }], nutrients: { calories: 180 } });
    expect(made.status, JSON.stringify(made.body)).toBe(200);
    const id = made.body.food.id;
    expect((await withKey(edit, "PATCH", `/api/my-foods/${id}`, { name: "Test bar 2" })).status).toBe(200);
    const log = await newKey("log");
    const refused = await withKey(log, "POST", "/api/my-foods", { name: "Nope" });
    expect(refused).toEqual({ status: 403, body: { error: CANT_EDIT_FOODS } });
  });

  it("does everything a log key does", async () => {
    const edit = await newKey("edit");
    expect((await withKey(edit, "POST", "/api/log", { day: DAY, water_ml: 250 })).status).toBe(200);
  });

  it("reads its owner's own app log lines only; a read key can't read the log", async () => {
    const { a, b } = await twoUsers(t);
    await logEvent(t.db, { category: "api", level: "info", event: "anna's line", userId: a.id });
    await logEvent(t.db, { category: "api", level: "info", event: "ben's line", userId: b.id });
    await logsSettled();
    const edit = await newKey("edit", a.as);
    const lines = await withKey(edit, "GET", "/api/logs");
    expect(lines.status).toBe(200);
    const text = JSON.stringify(lines.body);
    expect(text).toContain("anna's line");
    expect(text).not.toContain("ben's line");
    const read = await newKey("read", a.as);
    expect((await withKey(read, "GET", "/api/logs")).status).toBe(403);
  });
});

describe("Admin keys", () => {
  it("only an admin can make an admin key or switch a key to admin", async () => {
    const { a } = await twoUsers(t);
    const refused = await a.as("POST", "/api/keys", { name: "mine", access: "admin" });
    expect(refused).toEqual({ status: 403, body: { error: ADMIN_MAKES_ADMIN_KEYS } });
    const own = await a.as("POST", "/api/keys", { name: "mine", access: "edit" });
    const patched = await a.as("PATCH", `/api/keys/${own.body.id}`, { access: "admin" });
    expect(patched).toEqual({ status: 403, body: { error: ADMIN_MAKES_ADMIN_KEYS } });
    await newKey("admin"); // alex is an admin
  });

  it("sees the read-only admin views; other levels can't; secrets, backups and restore stay closed", async () => {
    const admin = await newKey("admin");
    expect((await withKey(admin, "GET", "/api/admin/users")).status).toBe(200);
    expect((await withKey(admin, "GET", "/api/admin/backups")).status).toBe(200);
    expect((await withKey(admin, "GET", "/api/admin/food-sources")).status).toBe(200);
    expect((await withKey(admin, "GET", "/api/admin/saved-barcodes")).status).toBe(200);
    const edit = await newKey("edit");
    expect(await withKey(edit, "GET", "/api/admin/users")).toEqual({ status: 403, body: { error: ADMIN_KEY_ONLY } });
    for (const [m, url] of [
      ["GET", "/api/admin/backups/x.tar.gz"],
      ["POST", "/api/admin/backups/restore"],
      ["POST", "/api/admin/backups"],
      ["GET", "/api/settings/ai"],
      ["GET", "/api/admin/food-sources/fatsecret/key"],
      ["PATCH", "/api/admin/users/1"],
      ["GET", "/api/keys"],
    ]) {
      expect((await withKey(admin, m, url)).body, `${m} ${url}`).toEqual({ error: KEYS_CANT });
    }
  });

  it("reads every person's app log lines", async () => {
    const { a } = await twoUsers(t);
    await logEvent(t.db, { category: "api", level: "info", event: "anna's line", userId: a.id });
    await logsSettled();
    const admin = await newKey("admin");
    expect(JSON.stringify((await withKey(admin, "GET", "/api/logs")).body)).toContain("anna's line");
  });

  it("stops working once its owner is no longer an admin", async () => {
    const admin = await newKey("admin");
    const [alex] = await t.db.select().from(users).where(eq(users.username, "alex"));
    await t.db.update(users).set({ isAdmin: false }).where(eq(users.id, alex.id));
    expect(await withKey(admin, "GET", "/api/day/" + DAY)).toEqual({ status: 401, body: { error: BAD_KEY } });
  });

  it("reads another person's day with X-ByteSize-User", async () => {
    const { a } = await twoUsers(t);
    expect((await a.as("POST", "/api/log", { day: DAY, water_ml: 333 })).status).toBe(200);
    const admin = await newKey("admin");
    const day = await withKey(admin, "GET", `/api/day/${DAY}`, undefined, { "x-bytesize-user": String(a.id) });
    expect(day.status).toBe(200);
    expect(JSON.stringify(day.body)).toContain("333");
    expect((await withKey(admin, "GET", `/api/day/${DAY}`)).body.entries ?? []).toHaveLength(0); // without it: alex's own day
    expect((await withKey(admin, "GET", `/api/day/${DAY}`, undefined, { "x-bytesize-user": "99999" })).status).toBe(404);
    await t.api("PATCH", `/api/admin/users/${a.id}`, { disabled: true });
    expect((await withKey(admin, "GET", `/api/day/${DAY}`, undefined, { "x-bytesize-user": String(a.id) })).status).toBe(404);
  });

  it("X-ByteSize-User is refused on other keys, on writes and outside the person's read routes", async () => {
    const { a } = await twoUsers(t);
    const as = { "x-bytesize-user": String(a.id) };
    const log = await newKey("log");
    expect((await withKey(log, "GET", `/api/day/${DAY}`, undefined, as)).status).toBe(403);
    const admin = await newKey("admin");
    expect((await withKey(admin, "POST", "/api/log", { day: DAY, water_ml: 1 }, as)).status).toBe(403);
    expect((await withKey(admin, "GET", "/api/admin/users", undefined, as)).status).toBe(403);
    expect((await withKey(admin, "GET", "/api/logs", undefined, as)).status).toBe(403);
    expect((await asUser(t, a.token)("GET", `/api/day/${DAY}`)).body.entries).toHaveLength(0); // nothing written as anna
  });
});
