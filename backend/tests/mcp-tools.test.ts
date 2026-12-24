import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { and, eq } from "drizzle-orm";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { InMemoryTransport } from "@modelcontextprotocol/sdk/inMemory.js";
import { setupTestApp, type TestApp } from "./helpers.js";
import { CULURY, CULURY_KEY, culuryKnows, culuryRecipe, fullNutrition } from "./culuryFakes.js";
import { asUser, twoUsers } from "./isolation.js";
import { usageCounts, userFoods } from "../src/db/schema.js";
import { logEvent, logsSettled } from "../src/lib/appLog.js";
import { usageSettled } from "../src/lib/usage.js";
import { KEY_ADMIN_ROUTES, KEY_EDIT_ROUTES, KEY_LOG_ROUTES, KEY_READ_ROUTES, type KeyAccess } from "../src/lib/apiKeys.js";
import { buildMcpServer, TOOL_ROUTES, toolsFor } from "../src/mcp/tools.js";

// The MCP tools: each runs one REST route with the caller's key, and a key sees only its level's tools
let t: TestApp;
beforeAll(async () => (t = await setupTestApp()));
afterAll(async () => t.close());
beforeEach(async () => {
  await t.reset();
  await t.login(); // admin "alex"
});

const DAY = "2026-11-10";
type As = (m: string, url: string, body?: unknown) => Promise<{ status: number; body: any }>;

// An MCP client talking to a server built for a new key of this level (made by `as`, the admin by default)
async function connect(access: KeyAccess, as: As = t.api) {
  const made = (await as("POST", "/api/keys", { name: `${access} key`, access })).body;
  const me = (await as("GET", "/api/auth/me")).body.user;
  const server = buildMcpServer(t.app, { value: made.key, access, userId: me.id, isAdmin: access === "admin" });
  const [a, b] = InMemoryTransport.createLinkedPair();
  const client = new Client({ name: "test", version: "1" });
  await Promise.all([server.connect(a), client.connect(b)]);
  const call = async (name: string, args: Record<string, unknown> = {}) => {
    const res = (await client.callTool({ name, arguments: args })) as { isError?: boolean; content: { type: string; text: string }[] };
    const text = res.content.map((c) => c.text).join("");
    let json: any;
    try {
      json = JSON.parse(text);
    } catch {
      json = undefined;
    }
    return { isError: !!res.isError, text, json };
  };
  const names = async () => (await client.listTools()).tools.map((x) => x.name).sort();
  return { client, call, names, userId: me.id as number };
}

const READ_TOOLS = [
  "get_day", "list_logged_days", "search_foods", "lookup_barcode", "get_cached_food", "recent_foods", "frequent_foods",
  "list_my_foods", "get_my_food", "get_weight", "get_glp1", "get_after_injection", "get_side_effects", "get_body", "get_plans",
  "get_targets", "get_weekly_trends", "get_badges", "get_vacations", "get_activity", "list_activity", "get_workout_calories",
  "estimate_workout", "list_goals", "get_goal", "get_insights", "get_latest_recap", "get_app_info",
];
const LOG_TOOLS = ["log_food", "log_quick_meal", "log_water", "update_log_entry", "move_log_entries", "delete_log_entry", "set_weigh_in", "set_glp1_shot", "set_side_effects", "set_steps", "add_workout", "update_workout"];
const EDIT_TOOLS = ["create_my_food", "update_my_food", "correct_food", "recalculate_my_food", "create_recipe", "update_recipe", "create_quick_meal", "quick_meal_from_entries", "update_quick_meal", "list_favorites", "add_favorite", "read_app_log"];
const ADMIN_TOOLS = ["list_users", "list_backups", "get_food_sources", "list_saved_barcodes"];

describe("which tools a key sees", () => {
  it("each level has exactly its tools, and each level has everything the one before it has", () => {
    expect(toolsFor("read").sort()).toEqual([...READ_TOOLS].sort());
    expect(toolsFor("log").sort()).toEqual([...READ_TOOLS, ...LOG_TOOLS].sort());
    expect(toolsFor("edit").sort()).toEqual([...READ_TOOLS, ...LOG_TOOLS, ...EDIT_TOOLS].sort());
    expect(toolsFor("admin").sort()).toEqual([...READ_TOOLS, ...LOG_TOOLS, ...EDIT_TOOLS, ...ADMIN_TOOLS].sort());
  });

  it("each tool's route is on the key list for its level (the tools can't drift from what a key may do)", () => {
    const lists: Record<string, ReadonlySet<string>> = { read: KEY_READ_ROUTES, log: KEY_LOG_ROUTES, edit: KEY_EDIT_ROUTES, admin: KEY_ADMIN_ROUTES };
    for (const [name, r] of Object.entries(TOOL_ROUTES)) expect(lists[r.level].has(`${r.method} ${r.path}`), `${name}: ${r.method} ${r.path}`).toBe(true);
  });

  it("the only tool that deletes is delete_log_entry", () => {
    expect(Object.entries(TOOL_ROUTES).filter(([, r]) => r.method === "DELETE").map(([n]) => n)).toEqual(["delete_log_entry"]);
  });

  it("delete_log_entry is marked destructive and takes no userId; the instructions say only log entries can be deleted", async () => {
    const admin = await connect("admin");
    const tool = (await admin.client.listTools()).tools.find((x) => x.name === "delete_log_entry")!;
    expect(tool.annotations?.destructiveHint).toBe(true);
    expect(tool.annotations?.readOnlyHint).toBe(false);
    expect(Object.keys((tool.inputSchema as { properties?: object }).properties ?? {})).toEqual(["id"]);
    const text = admin.client.getInstructions() ?? "";
    expect(text).toContain("Only log entries can be deleted (delete_log_entry); nothing else can.");
    expect(text).not.toContain("Nothing can be deleted");
  });

  it("tools/list for a log key has no edit or admin tools", async () => {
    const { names } = await connect("log");
    expect(await names()).toEqual([...READ_TOOLS, ...LOG_TOOLS].sort());
  });
});

describe("calling tools", () => {
  it("a log key calling an edit tool by name is refused and nothing is written", async () => {
    const { call, userId } = await connect("log");
    const r = await call("create_my_food", { name: "Sneaky", servings: [{ label: "1", grams: 10 }], nutrients: { calories: 1 } });
    expect(r.isError).toBe(true);
    expect(await t.db.select().from(userFoods).where(eq(userFoods.userId, userId))).toHaveLength(0);
  });

  it("log_water and get_day work for the key's owner", async () => {
    const { call } = await connect("log");
    expect((await call("log_water", { day: DAY, ml: 300 })).isError).toBe(false);
    const day = await call("get_day", { date: DAY });
    expect(day.isError).toBe(false);
    expect(JSON.stringify(day.json)).toContain("300");
  });

  it("delete_log_entry removes the key owner's entry, and it can be restored in the app", async () => {
    const { call } = await connect("log");
    await call("log_water", { day: DAY, ml: 300 });
    const entryId = (await t.api("GET", `/api/day/${DAY}`)).body.entries[0].id;
    const r = await call("delete_log_entry", { id: entryId });
    expect(r.isError, r.text).toBe(false);
    expect((await t.api("GET", `/api/day/${DAY}`)).body.entries ?? []).toHaveLength(0);
    expect((await t.api("POST", `/api/log/${entryId}/restore`)).status).toBeLessThan(300);
    expect((await t.api("GET", `/api/day/${DAY}`)).body.entries).toHaveLength(1);
  });

  it("delete_log_entry on another person's entry id is Not found and deletes nothing; a read key doesn't have it", async () => {
    const blair = await t.createUser("blair");
    const theirs = asUser(t, blair.token);
    await theirs("POST", "/api/log", { day: DAY, water_ml: 200 });
    const theirId = (await theirs("GET", `/api/day/${DAY}`)).body.entries[0].id;
    const { call } = await connect("log");
    const r = await call("delete_log_entry", { id: theirId });
    expect(r.isError).toBe(true);
    expect(r.text).toMatch(/not found/i);
    expect((await theirs("GET", `/api/day/${DAY}`)).body.entries).toHaveLength(1);
    const read = await connect("read");
    expect((await read.call("delete_log_entry", { id: theirId })).isError).toBe(true);
    expect((await theirs("GET", `/api/day/${DAY}`)).body.entries).toHaveLength(1);
  });

  it("an admin key's delete_log_entry refuses userId and deletes nothing", async () => {
    const blair = await t.createUser("blair");
    const theirs = asUser(t, blair.token);
    await theirs("POST", "/api/log", { day: DAY, water_ml: 200 });
    const theirId = (await theirs("GET", `/api/day/${DAY}`)).body.entries[0].id;
    const admin = await connect("admin");
    const r = await admin.call("delete_log_entry", { id: theirId, userId: blair.id });
    expect(r.isError).toBe(true);
    expect((await theirs("GET", `/api/day/${DAY}`)).body.entries).toHaveLength(1);
  });

  it("an edit key makes a food and logs it", async () => {
    const { call } = await connect("edit");
    const made = await call("create_my_food", { name: "Protein bar", servings: [{ label: "1 bar", grams: 40 }], nutrients: { calories: 190, protein_g: 20 } });
    expect(made.isError, made.text).toBe(false);
    const logged = await call("log_food", { day: DAY, meal: "snacks", food: { kind: "user_food", id: made.json.food.id }, unit: "serving", quantity: 1 });
    expect(logged.isError, logged.text).toBe(false);
    expect(JSON.stringify((await call("get_day", { date: DAY })).json)).toContain("Protein bar");
  });

  it("a log key logs a RecipeHub recipe just as search_foods and recent_foods give it", async () => {
    culuryKnows(t, { recipes: [culuryRecipe(7, "Turkey chili")] });
    await t.api("PUT", "/api/settings/culury", { url: CULURY, apiKey: CULURY_KEY });
    const { call } = await connect("log");
    const search = (await call("search_foods", { q: "turkey chili" })).json;
    const found = JSON.stringify(search).includes('"kind":"culury"');
    expect(found).toBe(true);

    const logged = await call("log_food", { day: DAY, meal: "dinner", food: { kind: "culury", id: 7 }, unit: "serving", quantity: 1.5 });
    expect(logged.isError, logged.text).toBe(false);
    const dinner = (await t.api("GET", `/api/day/${DAY}`)).body;
    expect(JSON.stringify(dinner)).toContain("Turkey chili");
    expect(dinner.totals.calories).toBe(780);

    const recent = (await call("recent_foods")).json.foods.find((f: any) => f.kind === "culury");
    expect(recent).toMatchObject({ id: 7, name: "Turkey chili" });
    expect((await call("log_food", { day: DAY, meal: "snacks", food: { kind: recent.kind, id: recent.id }, unit: "serving", quantity: 1 })).isError).toBe(false);
  });

  it("log_food says when a RecipeHub recipe has no calories (it counts as 0), and says nothing when it has them", async () => {
    culuryKnows(t, { recipes: [culuryRecipe(7, "Turkey chili"), culuryRecipe(8, "Grandma's stew", null), culuryRecipe(9, "Half known", fullNutrition({ calories: null }))] });
    await t.api("PUT", "/api/settings/culury", { url: CULURY, apiKey: CULURY_KEY });
    const { call } = await connect("log");
    const log = async (id: number) => (await call("log_food", { day: DAY, meal: "dinner", food: { kind: "culury", id }, unit: "serving", quantity: 1 })).json;

    for (const id of [8, 9]) {
      const none = await log(id);
      expect(none.entry.sourceRef).toBe(`culury:${id}`);
      expect(none.note).toMatch(/no calories.*counts as 0/i);
    }
    const known = await log(7);
    expect(known.entry.nutrients.calories).toBe(520);
    expect(known).not.toHaveProperty("note");
  });

  it("RecipeHub recipes can be logged, but not made a favorite or put in a recipe (the app doesn't allow it either)", async () => {
    const { client } = await connect("edit");
    const tools = Object.fromEntries((await client.listTools()).tools.map((x) => [x.name, JSON.stringify(x.inputSchema)]));
    expect(tools.log_food).toContain('"culury"');
    for (const name of ["add_favorite", "create_recipe", "create_quick_meal"]) expect(tools[name], name).not.toContain('"culury"');
  });

  it("a route's 400 comes back as a tool error naming the field", async () => {
    const { call } = await connect("log");
    const r = await call("set_weigh_in", { day: DAY, weightKg: 5 });
    expect(r.isError).toBe(true);
    expect(r.text).toMatch(/weightKg/);
  });

  it("read_app_log: an edit key sees its owner's lines only; an admin key sees everyone's", async () => {
    const { a, b } = await twoUsers(t);
    await logEvent(t.db, { category: "food", level: "info", event: "anna looked up a bar", userId: a.id });
    await logEvent(t.db, { category: "food", level: "info", event: "ben looked up a bar", userId: b.id });
    await logsSettled();
    const anna = await connect("edit", a.as);
    const mine = (await anna.call("read_app_log")).text;
    expect(mine).toContain("anna looked up a bar");
    expect(mine).not.toContain("ben looked up a bar");
    const admin = await connect("admin");
    const all = (await admin.call("read_app_log")).text;
    expect(all).toContain("anna looked up a bar");
    expect(all).toContain("ben looked up a bar");
  });

  it("an admin key reads another person's day with userId; other keys can't pass userId", async () => {
    const { a } = await twoUsers(t);
    expect((await a.as("POST", "/api/log", { day: DAY, water_ml: 444 })).status).toBe(200);
    const admin = await connect("admin");
    const users = await admin.call("list_users");
    expect(JSON.stringify(users.json)).toContain("anna");
    const theirs = await admin.call("get_day", { date: DAY, userId: a.id });
    expect(theirs.isError).toBe(false);
    expect(JSON.stringify(theirs.json)).toContain("444");
    expect(JSON.stringify((await admin.call("get_day", { date: DAY })).json)).not.toContain("444");
    const log = await connect("log");
    const refused = await log.call("get_day", { date: DAY, userId: a.id });
    expect(refused.isError).toBe(true);
  });

  it("a write tool given userId refuses instead of writing to the key owner's day", async () => {
    const { a } = await twoUsers(t);
    const admin = await connect("admin");
    const r = await admin.call("log_water", { day: DAY, ml: 250, userId: a.id });
    expect(r.isError).toBe(true);
    expect((await t.api("GET", `/api/day/${DAY}`)).body.entries ?? []).toHaveLength(0);
  });

  it("a write tool never takes userId (writes are always as the key's owner)", async () => {
    const admin = await connect("admin");
    const tools = (await admin.client.listTools()).tools;
    const logWater = tools.find((x) => x.name === "log_water")!;
    expect(Object.keys((logWater.inputSchema as { properties?: object }).properties ?? {})).not.toContain("userId");
    expect(Object.keys((tools.find((x) => x.name === "get_day")!.inputSchema as { properties?: object }).properties ?? {})).toContain("userId");
  });

  it("each successful tool call counts once in App info (AI assistant tool calls)", async () => {
    const { call, userId } = await connect("read");
    await call("get_app_info");
    await call("get_targets");
    await usageSettled();
    const [row] = await t.db.select().from(usageCounts).where(and(eq(usageCounts.userId, userId), eq(usageCounts.key, "mcp_calls")));
    expect(row?.count).toBe(2);
  });

  it("the server tells the assistant how ByteSize works", async () => {
    const { client } = await connect("read");
    const instructions = client.getInstructions() ?? "";
    expect(instructions).toMatch(/YYYY-MM-DD/);
    expect(instructions).toMatch(/only log entries can be deleted/i);
  });
});
