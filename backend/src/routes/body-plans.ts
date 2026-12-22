import type { FastifyInstance } from "fastify";
import { z } from "zod";
import { and, desc, eq, lte } from "drizzle-orm";
import type { Db } from "../db/index.js";
import { targets, userBody } from "../db/schema.js";
import { HttpError } from "../lib/errors.js";
import { requireUser } from "../lib/guards.js";
import { todayFor } from "../lib/days.js";
import { KG_PER_LB } from "../lib/weight.js";
import { logEvent } from "../lib/appLog.js";
import { saveWeighIn } from "../lib/weighIns.js";
import { ACTIVITIES, age, buildPlans, nutrientTargets, planExplanation, type Body, type NutrientTargets, type PlanId, type PlanResult, type PlanTargets, type Range } from "../lib/plans.js";

/** Carbs, fat and the limits are null on targets saved before 1.1.0. */
export type Targets = Omit<PlanTargets, keyof NutrientTargets> & { [K in keyof NutrientTargets]: Range | null } & { plan: PlanId | null; effectiveFrom: string };

const PLAN_IDS = ["maintenance", "relaxed", "steady", "accelerated", "vigorous"] as const;
const AI_EXPLAIN_MS = 8000;
const NO_BODY = "Tell ByteSize about yourself first";
const REVIEW = "Check your details first";
/** Body weights this close (kg) are the same weight: a units round trip, not a weigh-in */
const SAME_WEIGHT_KG = 0.05;

const DAY = z.string().regex(/^\d{4}-\d{2}-\d{2}$/, "Use a date like 2026-11-17").refine((d) => !Number.isNaN(Date.parse(`${d}T00:00:00Z`)), "That isn't a real date");

const range = (max: number, int = false) => {
  const n = int ? z.number().int().min(0).max(max) : z.number().min(0).max(max);
  return z
    .object({ min: n, max: n })
    .refine((r) => r.min <= r.max, "The low end must not be above the high end");
};

/** A limit is a range from 0: anything up to it is fine. */
const limit = (max: number) => z.object({ min: z.literal(0, { error: "A limit starts at 0" }), max: z.number().min(0).max(max) });

const isRealDate = (d: string) => {
  const [y, m, day] = d.split("-").map(Number);
  const dt = new Date(Date.UTC(y, m - 1, day));
  return dt.getUTCFullYear() === y && dt.getUTCMonth() === m - 1 && dt.getUTCDate() === day;
};

// today: the person's own local day (YYYY-MM-DD), so a birthday counts from their midnight
const bodySchema = (today: string) =>
  z
    .object({
      sex: z.enum(["male", "female"], { error: "Choose male or female" }),
      birthDate: z
        .string({ error: "Enter your birthdate" })
        .regex(/^\d{4}-\d{2}-\d{2}$/, "Enter a birthdate like 1974-06-01")
        .refine(isRealDate, "That isn't a real date")
        .refine((d) => !isRealDate(d) || age(d, today) >= 13, "ByteSize is for people 13 and older")
        .refine((d) => !isRealDate(d) || age(d, today) <= 110, "Enter a birthdate within the last 110 years"),
      heightCm: z.number().min(100, "Enter a height between 100 and 250 cm").max(250, "Enter a height between 100 and 250 cm"),
      weightKg: z.number().min(30, "Enter a weight between 30 and 350 kg").max(350, "Enter a weight between 30 and 350 kg"),
      goalWeightKg: z.number().min(30, "Enter a goal weight between 30 and 350 kg").max(350, "Enter a goal weight between 30 and 350 kg"),
      activity: z.enum(ACTIVITIES, { error: "Choose how active your day is" }),
      glp1: z.boolean(),
    });

const targetsSchema = z.object({
  calories: range(10000, true), protein_g: range(1000), fiber_g: range(500), water_ml: range(20000),
  // Left out (an app from before 1.1.0): worked out from the calories and protein
  carbs_g: range(2000).optional(), fat_g: range(1000).optional(), saturated_fat_g: limit(1000).optional(), added_sugar_g: limit(1000).optional(), sodium_mg: limit(50000).optional() });

/** What was sent, without the keys left undefined (they would hide the worked-out ones). */
const given = <T extends object>(t: T) => Object.fromEntries(Object.entries(t).filter(([, v]) => v !== undefined)) as T & Record<keyof NutrientTargets, Range>;
const nullable = (min: number | null, max: number | null): Range | null => (min === null || max === null ? null : { min, max });

function rowToTargets(r: typeof targets.$inferSelect): Targets {
  return {
    calories: { min: r.caloriesMin, max: r.caloriesMax },
    protein_g: { min: r.proteinMin, max: r.proteinMax },
    fiber_g: { min: r.fiberMin, max: r.fiberMax },
    water_ml: { min: r.waterMin, max: r.waterMax },
    carbs_g: nullable(r.carbsMin, r.carbsMax),
    fat_g: nullable(r.fatMin, r.fatMax),
    saturated_fat_g: nullable(r.saturatedFatMin, r.saturatedFatMax),
    added_sugar_g: nullable(r.addedSugarMin, r.addedSugarMax),
    sodium_mg: nullable(r.sodiumMin, r.sodiumMax),
    plan: (r.plan as PlanId | null) ?? null,
    effectiveFrom: r.effectiveFrom,
  };
}

/** The targets in force on `day` (YYYY-MM-DD): the latest effective_from on or before it (ties: newest row). */
export async function targetsOn(db: Db, userId: number, day: string): Promise<Targets | null> {
  const [row] = await db
    .select()
    .from(targets)
    .where(and(eq(targets.userId, userId), lte(targets.effectiveFrom, day)))
    .orderBy(desc(targets.effectiveFrom), desc(targets.id))
    .limit(1);
  return row ? rowToTargets(row) : null;
}

async function saveTargets(db: Db, userId: number, day: string, t: PlanTargets, plan: PlanId | null): Promise<Targets> {
  const [row] = await db
    .insert(targets)
    .values({
      userId,
      effectiveFrom: day,
      plan,
      caloriesMin: Math.round(t.calories.min),
      caloriesMax: Math.round(t.calories.max),
      proteinMin: t.protein_g.min,
      proteinMax: t.protein_g.max,
      fiberMin: t.fiber_g.min,
      fiberMax: t.fiber_g.max,
      waterMin: t.water_ml.min,
      waterMax: t.water_ml.max,
      carbsMin: t.carbs_g.min,
      carbsMax: t.carbs_g.max,
      fatMin: t.fat_g.min,
      fatMax: t.fat_g.max,
      saturatedFatMin: t.saturated_fat_g.min,
      saturatedFatMax: t.saturated_fat_g.max,
      addedSugarMin: t.added_sugar_g.min,
      addedSugarMax: t.added_sugar_g.max,
      sodiumMin: t.sodium_mg.min,
      sodiumMax: t.sodium_mg.max,
    })
    .returning();
  return rowToTargets(row);
}

type SavedBody = Body & { needsReview: boolean };

async function loadBody(db: Db, userId: number): Promise<SavedBody | null> {
  const [r] = await db.select().from(userBody).where(eq(userBody.userId, userId));
  return r
    ? { sex: r.sex, birthDate: r.birthDate, heightCm: r.heightCm, weightKg: r.weightKg, goalWeightKg: r.goalWeightKg, activity: r.activity, glp1: r.glp1, needsReview: r.needsReview }
    : null;
}

// The body plans are built from: 409 with no body yet, or one saved before birthdates that hasn't been checked
async function bodyForPlans(db: Db, userId: number): Promise<Body> {
  const saved = await loadBody(db, userId);
  if (!saved) throw new HttpError(409, NO_BODY);
  if (saved.needsReview) throw new HttpError(409, REVIEW);
  const { needsReview: _, ...body } = saved;
  return body;
}

// Two sentences from AI when it's ready; the fixed text when it's off, slow or fails.
async function explain(app: FastifyInstance, userId: number, result: PlanResult, body: Body): Promise<string> {
  const fallback = planExplanation(result, body);
  if (!(await app.ai.active("quick").catch(() => null))) return fallback;
  const n = (x: number) => x.toLocaleString("en-US");
  const facts = [
    `Maintenance (TDEE): ${n(result.tdee)} calories a day. Safe floor: ${n(result.floor)} calories.`,
    ...result.plans.map((p) => `${p.name}: ${n(p.calories)} calories, ${p.lbsPerWeek} lb a week, ${p.weeksToGoal ?? "no"} weeks to goal${p.recommended ? " (recommended)" : ""}${p.notRecommended ? " (below the floor, not recommended)" : ""}.`),
    `Recommended: ${result.recommended ?? "none — every plan is below the safe floor; they should set targets with their care team"}.`,
    `On a GLP-1 medication: ${body.glp1 ? "yes" : "no"}. Goal: lose ${n(Math.round((body.weightKg - body.goalWeightKg) / KG_PER_LB))} lb.`,
  ].join("\n");
  const controller = new AbortController();
  let timer: NodeJS.Timeout | undefined;
  try {
    const timeout = new Promise<never>((_, reject) => {
      timer = setTimeout(() => {
        controller.abort();
        reject(new Error(`No answer within ${AI_EXPLAIN_MS / 1000} s`));
      }, AI_EXPLAIN_MS);
    });
    const ask = app.ai.ask(
      "quick",
      'You explain weight-loss plans in a nutrition app. Using only the numbers given, write exactly 2 short, plain sentences: which plan suits this person and why, and one tip. Never suggest eating below the safe floor. Reply as JSON: {"explanation": "..."}',
      facts,
      { userId, maxTokens: 1000, reasoning: "low", signal: controller.signal } // room for models that think first
    );
    ask.catch(() => {}); // a late failure after the timeout is not an unhandled rejection
    const { json } = await Promise.race([ask, timeout]);
    const text = typeof json.explanation === "string" ? json.explanation.trim() : "";
    if (!text) throw new Error("The answer had no explanation");
    return text;
  } catch (err) {
    void logEvent(app.db, { category: "ai", level: "warning", source: "plans", event: "Plan explanation fell back to the fixed text", detail: (err as Error).message, userId });
    return fallback;
  } finally {
    clearTimeout(timer);
  }
}

export default async function bodyPlanRoutes(app: FastifyInstance) {
  const { db } = app;

  app.get("/api/body", async (req) => {
    const userId = requireUser(req);
    return { body: await loadBody(db, userId) };
  });

  app.put("/api/body", async (req) => {
    const userId = requireUser(req);
    const day = await todayFor(app, userId);
    const body = bodySchema(day).parse(req.body ?? {});
    // Saving the details is the review: clears needsReview
    const row = { ...body, needsReview: false, updatedAt: app.now() };
    await db.transaction(async (tx) => {
      const [before] = await tx.select({ weightKg: userBody.weightKg }).from(userBody).where(eq(userBody.userId, userId));
      await tx
        .insert(userBody)
        .values({ userId, ...row })
        .onConflictDoUpdate({ target: userBody.userId, set: row });
      // A new (or first) weight is also today's weigh-in, so weight has one history. Within 0.05 kg of the stored
      // weight is the same weight (e.g. saved in lb, read back and saved again): no weigh-in
      if (!before || Math.abs(before.weightKg - body.weightKg) >= SAME_WEIGHT_KG - 1e-9) await saveWeighIn(tx, userId, day, body.weightKg, undefined, app.now(), "manual");
    });
    // As stored (height and weights are float4 columns), so PUT and GET agree
    return { body: await loadBody(db, userId) };
  });

  app.get("/api/plans", async (req) => {
    const userId = requireUser(req);
    const body = await bodyForPlans(db, userId);
    const day = await todayFor(app, userId);
    const result = buildPlans(body, day);
    const current = (await targetsOn(db, userId, day))?.plan ?? null;
    return { tdee: result.tdee, floor: result.floor, plans: result.plans, explanation: await explain(app, userId, result, body), current };
  });

  app.post("/api/plans/select", async (req) => {
    const userId = requireUser(req);
    const { plan } = z.object({ plan: z.enum(PLAN_IDS, { error: "Choose one of the plans" }) }).parse(req.body ?? {});
    const body = await bodyForPlans(db, userId);
    const day = await todayFor(app, userId);
    // Exactly the targets on the plan's card
    const chosen = buildPlans(body, day).plans.find((p) => p.id === plan)!;
    const saved = await saveTargets(db, userId, day, chosen.targets, plan);
    // The weight these targets were set with: a later weigh-in 10 lb away suggests a re-plan
    await db.update(userBody).set({ targetsWeightKg: body.weightKg }).where(eq(userBody.userId, userId));
    return { targets: saved };
  });

  app.get("/api/targets", async (req) => {
    const userId = requireUser(req);
    const { day } = z.object({ day: DAY.optional() }).parse(req.query ?? {});
    return { targets: await targetsOn(db, userId, day ?? (await todayFor(app, userId))) };
  });

  // Set by hand: replaces plan targets from today on (older days keep theirs)
  app.put("/api/targets", async (req) => {
    const userId = requireUser(req);
    const t = targetsSchema.parse(req.body ?? {});
    const all: PlanTargets = { ...nutrientTargets(t.calories, t.protein_g), ...given(t) };
    return { targets: await saveTargets(db, userId, await todayFor(app, userId), all, null) };
  });
}
