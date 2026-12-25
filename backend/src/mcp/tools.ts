import type { FastifyInstance } from "fastify";
import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { z } from "zod";
import { ACT_AS_HEADER, type KeyAccess } from "../lib/apiKeys.js";
import { LOG_CATEGORIES } from "../lib/appLog.js";
import { MEALS } from "../lib/days.js";
import { NUTRIENT_KEYS } from "../lib/nutrients.js";
import { DOSE_UNITS, SIDE_EFFECTS, SITES } from "../lib/glp1.js";
import { MY_FOOD_KINDS, MY_FOOD_SORTS } from "../lib/foods.js";
import { UNITS } from "../lib/recipes.js";
import { WORKOUT_TYPES } from "../lib/activity.js";
import { countUsage } from "../lib/usage.js";
import { APP_VERSION } from "../lib/version.js";

// The MCP server for one API key. Each tool runs one REST route of the main app with that key, so the route's
// checks, the key's level (lib/apiKeys.ts), error messages and the person's own data work exactly as for the API.
// Tool inputs only describe the route's inputs for the assistant; the route itself does the real checking.

export interface McpKey {
  value: string; // the key itself, passed on to the REST routes
  access: KeyAccess;
  userId: number;
  isAdmin: boolean;
}

type Level = "read" | "log" | "edit" | "admin";
type Method = "GET" | "POST" | "PUT" | "PATCH" | "DELETE";
interface Tool {
  method: Method;
  path: string; // as the route is registered ("/api/day/:date"); :params come from the tool's arguments
  level: Level;
  title: string;
  description: string;
  input: z.ZodRawShape;
}

const LEVELS: Level[] = ["read", "log", "edit", "admin"];

// ---------- inputs, in the words the assistant sees ----------

const day = z.string().regex(/^\d{4}-\d{2}-\d{2}$/).describe("A day, YYYY-MM-DD, in the person's own time zone");
const optDay = day.optional().describe("A day, YYYY-MM-DD (default: today for the person)");
const meal = z.enum(MEALS).describe("breakfast, lunch, dinner, snacks or supplements");
const id = z.number().int().positive();
const foodRef = z.object({ kind: z.enum(["cache", "user_food"]).describe("cache: a food from search or a barcode; user_food: one of My Foods (also recipes and quick meals)"), id }).describe("The food: kind and id, from search_foods, recent_foods or list_my_foods");
// Only the log takes RecipeHub recipes ("culury"): favorites and recipe items are ByteSize's own foods (as in the REST routes)
const loggableRef = z.object({ kind: z.enum(["cache", "user_food", "culury"]).describe("cache: a food from search or a barcode; user_food: one of My Foods (also recipes and quick meals); culury: a RecipeHub recipe"), id }).describe("The food: kind and id, just as search_foods, recent_foods or list_my_foods give them");
const portion = {
  servingIndex: z.number().int().min(0).max(50).optional().describe("Which of the food's servings (0 = the first, the default)"),
  unit: z.enum(UNITS).describe("serving, or a weight/volume unit: g, oz, ml, fl_oz, cup, tbsp, tsp"),
  quantity: z.number().positive().describe("How many of the unit"),
  fraction: z.number().gt(0).max(1).optional().describe("A part of the amount, 0-1 (default 1)"),
};
const serving = z.object({ label: z.string().describe('e.g. "1 bar", "1 cup"'), grams: z.number().positive().optional(), ml: z.number().positive().optional() });
const nutrients = z.partialRecord(z.enum(NUTRIENT_KEYS), z.number().nonnegative()).describe("For the first serving: calories, protein_g, carbs_g, fat_g, fiber_g, sugar_g, sodium_mg … Unknown ones can be left out (they count as 0)");
const foodFields = {
  name: z.string().min(1).max(200),
  brand: z.string().max(200).nullable().optional(),
  barcode: z.string().max(40).nullable().optional(),
  servings: z.array(serving).min(1).max(20).describe("The first serving is the one nutrients are for; the others are other sizes"),
  nutrients,
  category: z.string().max(100).nullable().optional(),
};
const item = z.object({ food: foodRef, ...portion }).describe("One food in a recipe or quick meal, with its amount");
const range = { from: day.describe("First day, YYYY-MM-DD"), to: day.describe("Last day, YYYY-MM-DD") };
const note = z.string().max(500).nullable().optional();

const TOOLS: Record<string, Tool> = {
  // ---- read ----
  get_day: { method: "GET", path: "/api/day/:date", level: "read", title: "Read a day", description: "The person's food log for one day, by meal, with totals, targets, water and workouts.", input: { date: day } },
  list_logged_days: { method: "GET", path: "/api/days/logged", level: "read", title: "Days with food logged", description: "Which days in a range have any food logged.", input: range },
  search_foods: { method: "GET", path: "/api/foods/search", level: "read", title: "Search foods", description: "Search My Foods, saved foods and the food sources (Open Food Facts, USDA, FatSecret), and RecipeHub recipes when the person linked it (kind culury).", input: { q: z.string().min(1).describe("What to search for") } },
  lookup_barcode: { method: "GET", path: "/api/foods/barcode/:code", level: "read", title: "Look up a barcode", description: "A barcode (UPC/EAN): the food, and choices when sources disagree.", input: { code: z.string().min(6).max(20) } },
  get_cached_food: { method: "GET", path: "/api/foods/cache/:id", level: "read", title: "Read a saved food", description: "A food from search or a barcode (kind cache), with its servings and nutrients.", input: { id } },
  recent_foods: { method: "GET", path: "/api/foods/recent", level: "read", title: "Recent foods", description: "Foods the person logged lately, newest first (optionally for one meal).", input: { meal: meal.optional() } },
  frequent_foods: { method: "GET", path: "/api/foods/frequent", level: "read", title: "Frequent foods", description: "Foods the person logs most (last 60 days), optionally for one meal.", input: { meal: meal.optional() } },
  list_my_foods: { method: "GET", path: "/api/my-foods", level: "read", title: "List My Foods", description: "The person's own foods, recipes and quick meals.", input: { q: z.string().optional(), kind: z.enum(MY_FOOD_KINDS).optional(), sort: z.enum(MY_FOOD_SORTS).optional() } },
  get_my_food: { method: "GET", path: "/api/my-foods/:id", level: "read", title: "Read one of My Foods", description: "A food, recipe or quick meal from My Foods, with its servings, nutrients and items.", input: { id } },
  get_weight: { method: "GET", path: "/api/weight", level: "read", title: "Weight", description: "Weigh-ins (kg), trend, start/goal and weight lost; optionally for a range.", input: { from: day.optional(), to: day.optional() } },
  get_glp1: { method: "GET", path: "/api/glp1", level: "read", title: "GLP-1 shots", description: "GLP-1 medication settings, shots and the next shot day.", input: {} },
  get_after_injection: { method: "GET", path: "/api/glp1/after-injection", level: "read", title: "Eating after shots", description: "How eating changes on the days after a shot.", input: {} },
  get_side_effects: { method: "GET", path: "/api/side-effects", level: "read", title: "Side effects", description: "Side effects logged per day in a range (1 mild, 2 medium, 3 strong).", input: range },
  get_body: { method: "GET", path: "/api/body", level: "read", title: "Body details", description: "Height, sex, birth year and activity level used for the targets.", input: {} },
  get_plans: { method: "GET", path: "/api/plans", level: "read", title: "Plans", description: "The person's plans over time (each applies from its start day until changed).", input: {} },
  get_targets: { method: "GET", path: "/api/targets", level: "read", title: "Targets", description: "Today's calorie and nutrient targets (ranges, set in the app). Saturated fat, added sugar and sodium are limits: ranges that start at 0. Null: no target for that nutrient.", input: {} },
  get_weekly_trends: { method: "GET", path: "/api/trends/weekly", level: "read", title: "Weekly trends", description: "Week-by-week averages against the targets (calories, protein, fiber, water, carbs, fat, saturated fat, added sugar, sodium), weight change and days logged. missing: how many foods had no data for a limit.", input: { weeks: z.number().int().min(1).max(104).optional().describe("How many weeks back (default 12)") } },
  get_badges: { method: "GET", path: "/api/badges", level: "read", title: "Badges", description: "Badges earned and streaks.", input: {} },
  get_vacations: { method: "GET", path: "/api/vacations", level: "read", title: "Vacations", description: "Vacation-mode ranges (streaks are kept over them).", input: {} },
  get_activity: { method: "GET", path: "/api/activity/:day", level: "read", title: "Activity for a day", description: "Steps and workouts on one day, with workout calories.", input: { day } },
  list_activity: { method: "GET", path: "/api/activity", level: "read", title: "Activity in a range", description: "Steps and workouts per day in a range.", input: range },
  get_workout_calories: { method: "GET", path: "/api/workout-calories", level: "read", title: "Workout calories setting", description: "How workout calories count: shown only, added back, or a weekly bank.", input: {} },
  estimate_workout: { method: "GET", path: "/api/workouts/estimate", level: "read", title: "Estimate a workout", description: "Estimated calories for a workout type and length.", input: { type: z.enum(WORKOUT_TYPES), minutes: z.number().int().min(1).max(1440) } },
  list_goals: { method: "GET", path: "/api/goals", level: "read", title: "Goals", description: "The person's goals with their progress (made and changed in the app).", input: {} },
  get_goal: { method: "GET", path: "/api/goals/:id", level: "read", title: "Read a goal", description: "One goal with its progress.", input: { id } },
  get_insights: { method: "GET", path: "/api/insights", level: "read", title: "Insights", description: "The AI insights: weekly recaps, protein help and earlier answers.", input: {} },
  get_latest_recap: { method: "GET", path: "/api/insights/latest", level: "read", title: "Latest recap", description: "The newest weekly recap.", input: {} },
  get_app_info: { method: "GET", path: "/api/app-info", level: "read", title: "App info", description: "ByteSize's version and the person's all-time numbers (foods logged, streaks, lookups).", input: {} },

  // ---- log ----
  log_food: { method: "POST", path: "/api/log", level: "log", title: "Log a food", description: "Log a food to a day and meal. Read the food first (servings) to pick servingIndex/unit. A RecipeHub recipe (kind culury) is logged by the serving, or by weight when its serving has grams; a note in the answer says when it has no calories.", input: { day: optDay, meal: meal.optional(), food: loggableRef, ...portion, treat: z.boolean().optional().describe("Pay for it from the weekly workout-calorie bank") } },
  log_quick_meal: { method: "POST", path: "/api/log/meal", level: "log", title: "Log a quick meal", description: "Log a quick meal (from list_my_foods, kind meals) as its items.", input: { day: optDay, meal: meal.optional(), foodId: id.describe("The quick meal's id") } },
  log_water: { method: "POST", path: "/api/log", level: "log", title: "Log water", description: "Log water in millilitres.", input: { day: optDay, ml: z.number().positive().max(10000) } },
  update_log_entry: { method: "PATCH", path: "/api/log/:id", level: "log", title: "Change a log entry", description: "Change an entry's amount (from get_day). Only the fields given change.", input: { id, servingIndex: portion.servingIndex, unit: portion.unit.optional(), quantity: portion.quantity.optional(), fraction: portion.fraction, treat: z.boolean().optional() } },
  move_log_entries: { method: "POST", path: "/api/log/move", level: "log", title: "Move or copy entries", description: "Move (or copy) log entries to another day and meal.", input: { ids: z.array(id).min(1).max(500), day, meal, copy: z.boolean().optional() } },
  delete_log_entry: { method: "DELETE", path: "/api/log/:id", level: "log", title: "Delete a log entry", description: "Remove one food or water entry (id from get_day). It can be put back in the app's Undo only right after.", input: { id } },
  set_weigh_in: { method: "PUT", path: "/api/weigh-ins/:day", level: "log", title: "Log a weigh-in", description: "The weight for a day, in kg (replaces that day's weigh-in). Not in the future.", input: { day, weightKg: z.number().describe("Kilograms (1 lb = 0.4536 kg)"), note } },
  set_glp1_shot: { method: "PUT", path: "/api/glp1/shots/:day", level: "log", title: "Log a GLP-1 shot", description: "A shot on a day: site, and dose/medication when they differ from the settings.", input: { day, site: z.enum(SITES), doseMg: z.number().positive().optional(), doseUnit: z.enum(DOSE_UNITS).optional(), medication: z.string().max(60).optional(), note } },
  set_side_effects: { method: "PUT", path: "/api/side-effects/:day", level: "log", title: "Log side effects", description: "Side effects on a day, each 1 (mild), 2 (medium) or 3 (strong); replaces that day's.", input: { day, effects: z.partialRecord(z.enum(SIDE_EFFECTS), z.number().int().min(1).max(3)), note } },
  set_steps: { method: "PUT", path: "/api/steps/:day", level: "log", title: "Log steps", description: "The step count for a day (replaces the typed count).", input: { day, steps: z.number().int().min(0).max(500000) } },
  add_workout: { method: "POST", path: "/api/workouts", level: "log", title: "Log a workout", description: "A workout: type and minutes; calories are estimated when left out.", input: { day: optDay, type: z.enum(WORKOUT_TYPES), minutes: z.number().int().min(1).max(1440), calories: z.number().int().min(0).max(10000).nullable().optional(), note } },
  update_workout: { method: "PATCH", path: "/api/workouts/:id", level: "log", title: "Change a workout", description: "Change a workout (from get_activity). Only the fields given change.", input: { id, day: day.optional(), type: z.enum(WORKOUT_TYPES).optional(), minutes: z.number().int().min(1).max(1440).optional(), calories: z.number().int().min(0).max(10000).nullable().optional(), note } },

  // ---- edit foods ----
  create_my_food: { method: "POST", path: "/api/my-foods", level: "edit", title: "Make a food", description: "Add a custom food to My Foods.", input: foodFields },
  update_my_food: { method: "PATCH", path: "/api/my-foods/:id", level: "edit", title: "Change a food", description: "Change one of My Foods. Only the fields given change (servings and nutrients are replaced whole).", input: { id, ...Object.fromEntries(Object.entries(foodFields).map(([k, v]) => [k, (v as z.ZodTypeAny).optional()])) } },
  correct_food: { method: "POST", path: "/api/my-foods/override", level: "edit", title: "Correct a saved food", description: "Save the person's own correction of a food from search or a barcode (kind cache).", input: { cacheId: id, name: foodFields.name.optional(), brand: foodFields.brand, servings: foodFields.servings.optional(), nutrients: nutrients.optional() } },
  recalculate_my_food: { method: "POST", path: "/api/my-foods/:id/recalculate", level: "edit", title: "Recalculate a recipe", description: "Work a recipe's nutrition out again from its ingredients.", input: { id } },
  create_recipe: { method: "POST", path: "/api/my-foods/recipes", level: "edit", title: "Make a recipe", description: "A recipe from ingredients; its nutrition per serving is worked out.", input: { name: z.string().min(1).max(200), items: z.array(item).min(1).max(100), servings: z.number().positive().describe("How many servings it makes"), servingGrams: z.number().positive().nullable().optional(), notes: z.string().max(5000).nullable().optional() } },
  update_recipe: { method: "PUT", path: "/api/my-foods/recipes/:id", level: "edit", title: "Change a recipe", description: "Replace a recipe's name, ingredients and servings (send all of them).", input: { id, name: z.string().min(1).max(200), items: z.array(item).min(1).max(100), servings: z.number().positive(), servingGrams: z.number().positive().nullable().optional(), notes: z.string().max(5000).nullable().optional() } },
  create_quick_meal: { method: "POST", path: "/api/my-foods/meals", level: "edit", title: "Make a quick meal", description: "A quick meal: foods logged together in one go.", input: { name: z.string().min(1).max(200), items: z.array(item).min(1).max(100) } },
  quick_meal_from_entries: { method: "POST", path: "/api/my-foods/meals/from-entries", level: "edit", title: "Quick meal from entries", description: "Make a quick meal from log entries (ids from get_day).", input: { name: z.string().min(1).max(200), ids: z.array(id).min(1).max(100) } },
  update_quick_meal: { method: "PUT", path: "/api/my-foods/meals/:id", level: "edit", title: "Change a quick meal", description: "Replace a quick meal's name and items (send all of them).", input: { id, name: z.string().min(1).max(200), items: z.array(item).min(1).max(100) } },
  list_favorites: { method: "GET", path: "/api/foods/favorites", level: "edit", title: "Favorites", description: "The person's favorite foods.", input: {} },
  add_favorite: { method: "PUT", path: "/api/foods/favorites", level: "edit", title: "Add a favorite", description: "Mark a food as a favorite.", input: { food: foodRef } },
  read_app_log: { method: "GET", path: "/api/logs", level: "edit", title: "Read the app log", description: "The app log (last 30 days): food lookups, AI answers, sign-ins and errors. Shows where a number came from. An admin key sees everyone's lines.", input: { category: z.enum(LOG_CATEGORIES).optional(), problems: z.boolean().optional().describe("Warnings and errors only") } },

  // ---- admin (read only) ----
  list_users: { method: "GET", path: "/api/admin/users", level: "admin", title: "People", description: "Everyone with an account: id, username, admin, turned off, last sign-in. Use an id as userId on the read tools.", input: {} },
  list_backups: { method: "GET", path: "/api/admin/backups", level: "admin", title: "Backups", description: "The server's backups (list only) and the backup schedule.", input: {} },
  get_food_sources: { method: "GET", path: "/api/admin/food-sources", level: "admin", title: "Food sources", description: "Which food sources are on, their order and cache times (never their keys).", input: {} },
  list_saved_barcodes: { method: "GET", path: "/api/admin/saved-barcodes", level: "admin", title: "Saved barcodes", description: "Barcodes the server has saved answers for.", input: {} },
};

/** Each tool's route and level (tests check every one is on its level's key list). */
export const TOOL_ROUTES: Record<string, { method: Method; path: string; level: Level }> = Object.fromEntries(
  Object.entries(TOOLS).map(([name, t]) => [name, { method: t.method, path: t.path, level: t.level }])
);

/** The tools a key of this level sees: its own level's and every level below it. */
export function toolsFor(access: KeyAccess): string[] {
  const upTo = LEVELS.slice(0, LEVELS.indexOf(access) + 1);
  return Object.entries(TOOLS)
    .filter(([, t]) => upTo.includes(t.level))
    .map(([name]) => name);
}

const INSTRUCTIONS = `ByteSize: a person's nutrition tracker. The food log is by day and meal (breakfast, lunch, dinner, snacks, supplements); water is logged in ml with supplements.
Days are YYYY-MM-DD in the person's own time zone; leaving the day out means today for them. Weights are in kilograms.
Read before you change: get_day for entries and their ids, search_foods / recent_foods / list_my_foods for foods, get_my_food or get_cached_food for a food's servings before logging an amount. RecipeHub recipes (kind culury) can be logged with log_food, but not made a favorite or put in a recipe or quick meal.
Unknown nutrients count as 0. Targets and goals are ranges set in the app: read them here, they can't be changed here.
Only log entries can be deleted (delete_log_entry); nothing else can.
read_app_log (when this key has it) shows the food-lookup, AI and error lines that explain where a number came from.
An admin key can read another person's data: pass userId (from list_users) to a read tool. Anything that writes is always for the key's owner.`;

const NO_CALORIES = "RecipeHub has no calories for this recipe, so this entry counts as 0 calories. Tell the person. To count it: add nutrition to the recipe in RecipeHub, delete this entry and log it again.";

/** log_food's answer, with a note when a RecipeHub recipe came without calories (nothing else in it would say so). */
function withCaloriesNote(text: string): string {
  const body = JSON.parse(text) as { entry?: { source: string; perServing: { calories?: number | null } } };
  if (body.entry?.source !== "culury" || body.entry.perServing.calories != null) return text;
  return JSON.stringify({ ...body, note: NO_CALORIES });
}

export function buildMcpServer(app: FastifyInstance, key: McpKey): McpServer {
  const server = new McpServer({ name: "bytesize", version: APP_VERSION }, { instructions: INSTRUCTIONS });

  // One REST call with this key; the answer goes back as JSON text, an error status as a tool error with the API's message
  async function call(method: Method, url: string, payload: Record<string, unknown> | undefined, actAs: number | undefined) {
    const headers: Record<string, string> = { authorization: `Bearer ${key.value}` };
    if (actAs !== undefined) headers[ACT_AS_HEADER] = String(actAs);
    const res = await app.inject({ method, url, payload, headers });
    const text = res.body || "{}";
    if (res.statusCode < 400) {
      countUsage(app, key.userId, "mcp_calls");
      return { content: [{ type: "text" as const, text }] };
    }
    let message = `HTTP ${res.statusCode}`;
    try {
      const body = JSON.parse(text);
      if (body.error) message = body.error;
      if (Array.isArray(body.details) && body.details.length) message += ": " + body.details.map((d: { path: string; message: string }) => (d.path ? `${d.path}: ${d.message}` : d.message)).join("; ");
    } catch {
      /* not JSON */
    }
    return { isError: true, content: [{ type: "text" as const, text: message }] };
  }

  const userId = z.number().int().positive().optional().describe("Admin keys only: read this person's data instead (an id from list_users)");
  for (const name of toolsFor(key.access)) {
    const tool = TOOLS[name];
    const reads = tool.level === "read";
    // Every read tool takes userId; the REST API refuses it for anything but an admin key (one place decides)
    // Write tools are strict: an unexpected argument (a userId above all) is an error, never silently dropped
    const input = reads ? { ...tool.input, userId } : z.strictObject(tool.input);
    server.registerTool(name, { title: tool.title, description: tool.description, inputSchema: input, annotations: { readOnlyHint: tool.method === "GET", destructiveHint: tool.method === "DELETE" } }, async (args: Record<string, unknown>) => {
      const rest: Record<string, unknown> = { ...args };
      const actAs = reads ? (rest.userId as number | undefined) : undefined;
      delete rest.userId;
      // :params from the arguments, then the rest as the query (GET) or the body
      const path = tool.path.replace(/:(\w+)/g, (_m, p: string) => {
        const v = rest[p];
        delete rest[p];
        return encodeURIComponent(String(v));
      });
      if (name === "log_water") {
        rest.water_ml = rest.ml;
        delete rest.ml;
      }
      if (tool.method === "GET") {
        const q = new URLSearchParams();
        for (const [k, v] of Object.entries(rest)) if (v !== undefined && v !== null && v !== "") q.set(k, String(v));
        const qs = q.toString();
        return call("GET", qs ? `${path}?${qs}` : path, undefined, actAs);
      }
      const res = await call(tool.method, path, rest, undefined);
      if (name === "log_food" && !("isError" in res)) res.content[0].text = withCaloriesNote(res.content[0].text);
      return res;
    });
  }
  return server;
}
