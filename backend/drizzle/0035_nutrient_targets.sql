ALTER TABLE "targets" ADD COLUMN "carbs_min" double precision;--> statement-breakpoint
ALTER TABLE "targets" ADD COLUMN "carbs_max" double precision;--> statement-breakpoint
ALTER TABLE "targets" ADD COLUMN "fat_min" double precision;--> statement-breakpoint
ALTER TABLE "targets" ADD COLUMN "fat_max" double precision;--> statement-breakpoint
ALTER TABLE "targets" ADD COLUMN "saturated_fat_min" double precision;--> statement-breakpoint
ALTER TABLE "targets" ADD COLUMN "saturated_fat_max" double precision;--> statement-breakpoint
ALTER TABLE "targets" ADD COLUMN "added_sugar_min" double precision;--> statement-breakpoint
ALTER TABLE "targets" ADD COLUMN "added_sugar_max" double precision;--> statement-breakpoint
ALTER TABLE "targets" ADD COLUMN "sodium_min" double precision;--> statement-breakpoint
ALTER TABLE "targets" ADD COLUMN "sodium_max" double precision;--> statement-breakpoint
-- Everyone with a plan gets the new targets from their own today on, as a new row; older rows keep none.
-- The sums are nutrientTargets() in src/lib/plans.ts. A time zone PostgreSQL doesn't know counts as UTC.
WITH "today" AS (
  SELECT "u"."id" AS "user_id", (now() AT TIME ZONE coalesce((SELECT "z"."name" FROM "pg_timezone_names" "z" WHERE lower("z"."name") = lower("u"."timezone") LIMIT 1), 'UTC'))::date AS "day"
  FROM "users" "u"
), "now_on" AS (
  SELECT DISTINCT ON ("t"."user_id") "t".*, "today"."day"
  FROM "targets" "t" JOIN "today" ON "today"."user_id" = "t"."user_id"
  WHERE "t"."effective_from" <= "today"."day"
  ORDER BY "t"."user_id", "t"."effective_from" DESC, "t"."id" DESC
), "fat" AS (
  SELECT *, round("calories_min" * 25 / 900.0) AS "f_min", round("calories_max" * 35 / 900.0) AS "f_max" FROM "now_on"
), "carbs" AS (
  SELECT *,
    greatest(0, round(("calories_min" - 4 * "protein_max"::numeric - 9 * "f_max") / 4)) AS "c_min",
    round(("calories_max" - 4 * "protein_min"::numeric - 9 * "f_min") / 4) AS "c_max"
  FROM "fat"
)
INSERT INTO "targets" ("user_id", "effective_from", "plan", "calories_min", "calories_max", "protein_min", "protein_max", "fiber_min", "fiber_max", "water_min", "water_max",
  "carbs_min", "carbs_max", "fat_min", "fat_max", "saturated_fat_min", "saturated_fat_max", "added_sugar_min", "added_sugar_max", "sodium_min", "sodium_max")
SELECT "user_id", "day", "plan", "calories_min", "calories_max", "protein_min", "protein_max", "fiber_min", "fiber_max", "water_min", "water_max",
  "c_min", greatest("c_min", "c_max"), "f_min", "f_max", 0, round("calories_max" / 90.0), 0, round("calories_max" / 40.0), 0, 2300
FROM "carbs";
