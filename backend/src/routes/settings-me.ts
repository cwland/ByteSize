import type { FastifyInstance } from "fastify";
import { z } from "zod";
import { eq } from "drizzle-orm";
import { glp1Settings, userBody, userSettings, type MealWindows } from "../db/schema.js";
import { requireUser } from "../lib/guards.js";
import { DATE_FORMATS, DEFAULT_DATE_FORMAT } from "../lib/dateFormats.js";
import { DEFAULT_ESTIMATE, DEFAULT_ESTIMATE_WEEKS, ESTIMATE_WEEKS } from "../lib/weight.js";

// Your own logging settings: meal windows (end time of each meal, local "HH:MM") and the water buttons
export const DEFAULT_MEAL_WINDOWS: MealWindows = { breakfast: "10:30", lunch: "14:30", snacks: "17:00", dinner: "21:00" };
export const DEFAULT_WATER_BUTTONS_ML = [237, 473];
export const DEFAULT_WEEK_START = 0; // Sunday

const time = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/, "Use a time like 14:30 (00:00 to 23:59)");

const settingsSchema = z.object({
  mealWindows: z
    .object({ breakfast: time, lunch: time, snacks: time, dinner: time })
    // Zero-padded HH:MM compares correctly as text
    .refine((w) => w.breakfast < w.lunch && w.lunch < w.snacks && w.snacks < w.dinner, "Meal times must go breakfast, lunch, snacks, dinner, each later than the one before"),
  waterButtonsMl: z.array(z.number().positive("Water amounts must be above 0").max(5000, "Water amounts must be 5,000 ml or less")).min(1, "Keep at least one water button").max(4, "Up to 4 water buttons"),
  weekStart: z.number().int("Choose a day of the week").min(0, "Choose a day of the week").max(6, "Choose a day of the week").optional(),
  dateFormat: z.enum(DATE_FORMATS, { error: "Choose one of the date formats" }).optional(),
  goalEstimateBasis: z.enum(["scale", "trend"], { error: "Choose scale weigh-ins or trend" }).optional(),
  goalEstimateWeeks: z
    .number({ error: "Choose 6, 12 or 26 weeks" })
    .refine((n) => (ESTIMATE_WEEKS as readonly number[]).includes(n), "Choose 6, 12 or 26 weeks")
    .optional(),
  combineSameFood: z.boolean({ error: "Choose on or off" }).optional(),
});

export default async function settingsMeRoutes(app: FastifyInstance) {
  const { db } = app;

  app.get("/api/settings/me", async (req) => {
    const userId = requireUser(req);
    const [[row], [glp1], [body]] = await Promise.all([
      db.select().from(userSettings).where(eq(userSettings.userId, userId)),
      db.select({ userId: glp1Settings.userId }).from(glp1Settings).where(eq(glp1Settings.userId, userId)),
      db.select({ glp1: userBody.glp1 }).from(userBody).where(eq(userBody.userId, userId)),
    ]);
    return {
      mealWindows: row?.mealWindows ?? DEFAULT_MEAL_WINDOWS,
      waterButtonsMl: row?.waterButtonsMl ?? DEFAULT_WATER_BUTTONS_ML,
      weekStart: row?.weekStart ?? DEFAULT_WEEK_START,
      dateFormat: row?.dateFormat ?? DEFAULT_DATE_FORMAT,
      goalEstimateBasis: row?.goalEstimateBasis ?? DEFAULT_ESTIMATE.basis,
      goalEstimateWeeks: row?.goalEstimateWeeks ?? DEFAULT_ESTIMATE_WEEKS,
      combineSameFood: row?.combineSameFood ?? true,
      // Tracking a GLP-1: set up, or the body profile says so (the Next shot widget's rule). The side rail's GLP-1
      // item reads it here with the rest, instead of asking for GLP-1 and the body on every mount (§46)
      glp1On: !!glp1 || !!body?.glp1,
    };
  });

  app.put("/api/settings/me", async (req) => {
    const userId = requireUser(req);
    const s = settingsSchema.parse(req.body ?? {});
    // weekStart, dateFormat, the goal estimate and combineSameFood left out keep the saved ones (or the defaults for a first save)
    const optional = {
      ...(s.weekStart === undefined ? {} : { weekStart: s.weekStart }),
      ...(s.dateFormat === undefined ? {} : { dateFormat: s.dateFormat }),
      ...(s.goalEstimateBasis === undefined ? {} : { goalEstimateBasis: s.goalEstimateBasis }),
      ...(s.goalEstimateWeeks === undefined ? {} : { goalEstimateWeeks: s.goalEstimateWeeks }),
      ...(s.combineSameFood === undefined ? {} : { combineSameFood: s.combineSameFood }),
    };
    const [saved] = await db
      .insert(userSettings)
      .values({ userId, mealWindows: s.mealWindows, waterButtonsMl: s.waterButtonsMl, weekStart: DEFAULT_WEEK_START, dateFormat: DEFAULT_DATE_FORMAT, ...optional })
      .onConflictDoUpdate({ target: userSettings.userId, set: { mealWindows: s.mealWindows, waterButtonsMl: s.waterButtonsMl, ...optional } })
      .returning({ weekStart: userSettings.weekStart, dateFormat: userSettings.dateFormat, goalEstimateBasis: userSettings.goalEstimateBasis, goalEstimateWeeks: userSettings.goalEstimateWeeks, combineSameFood: userSettings.combineSameFood });
    return { mealWindows: s.mealWindows, waterButtonsMl: s.waterButtonsMl, ...saved };
  });
}
