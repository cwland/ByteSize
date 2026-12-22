// The API's JSON shapes (plan "API contracts"). Everything is metric inside; screens convert at the edge.

export const NUTRIENT_KEYS = [
  "calories",
  "protein_g",
  "fiber_g",
  "carbs_g",
  "fat_g",
  "saturated_fat_g",
  "sugar_g",
  "added_sugar_g",
  "sugar_alcohol_g",
  "sodium_mg",
  "potassium_mg",
  "magnesium_mg",
  "water_ml",
] as const;
export type NutrientKey = (typeof NUTRIENT_KEYS)[number];
// A missing key means unknown, never 0
export type Nutrients = Partial<Record<NutrientKey, number>>;
export type Serving = { label: string; grams?: number; ml?: number; approx?: true; per?: number; derived?: true }; // per: share of servings[0] (a counted unit with no weight); derived: worked out by the server ("1 prune"), never saved // approx: ml estimated from grams (1 g ≈ 1 ml)
// What a food is to its owner. Database (cache) foods read as "custom"; only recipes and quick meals get a tag.
export type FoodKind = "custom" | "override" | "recipe" | "quick_meal";
export type FoodResult = {
  kind: "cache" | "user_food" | "culury"; // culury: a recipe read live from the person's RecipeHub (id = its recipe id)
  id: number;
  name: string;
  brand: string | null;
  icon: string;
  barcode: string | null;
  servings: Serving[];
  nutrients: Nutrients;
  aiFields: string[];
  imageUrl: string | null;
  override: boolean;
  source: "off" | "usda" | "mine" | "ai" | "culury" | RestaurantSource;
  foodKind: FoodKind;
  summary?: boolean; // a FatSecret search summary (calories, fat, carbs, protein): fetched whole when opened
  savedAt?: string | null; // a kept copy of an outside food: when it was fetched ("Saved copy from …"); null: fetched just now
  start?: Start; // where its amount starts: the package serving, written its own way (2 | tbsp, 15 | g, 1 | slice)
  restaurant?: boolean; // its brand is a restaurant (the chain list, the person's own say, or a menu item)
  baseCacheId?: number; // a correction: the database food it corrects
};
export type Start = { servingIndex: number; unit: Unit; quantity: number };
// POST /api/photos/analyze (multipart: images 1–2, mode). A barcode found in the photo is looked up
// like a typed one (food); otherwise a nutrition label is read by the photo AI into a draft (nothing saved).
export type PhotoMode = "auto" | "barcode" | "label";
export type SourceError = { source: string; message: string };
export type PhotoDraft = Omit<FoodResult, "id" | "kind" | "foodKind"> & { category: string; photoId: string }; // as the backend sends it: no foodKind
export type PhotoResult = { photoIds: string[]; barcode?: string; food?: FoodResult; draft?: PhotoDraft; errors: SourceError[]; labelReading: boolean };
export type FoodRef = { kind: "cache" | "user_food"; id: number };
// One ingredient of a recipe or food of a quick meal, as sent to the API
export type Item = { food: FoodRef } & Portion;
// …and as the API returns it: the food now (or its snapshot when archived or gone, available false)
export type ItemView = Item & {
  foodKind: FoodKind;
  name: string;
  brand: string | null;
  icon: string;
  imageUrl: string | null;
  servings: Serving[];
  perServing: Nutrients; // per servings[0]
  nutrients: Nutrients; // this amount, as stored at the last Save or Recalculate
  available: boolean;
};
// GET /api/my-foods/:id; items, recipeServings and servingGrams only for recipes and quick meals
export type MyFood = FoodResult & { notes: string | null; items?: ItemView[]; recipeServings?: number | null; servingGrams?: number | null };
export type Portion = { servingIndex: number; unit: Unit; quantity: number; fraction: number };
export type RecentFood = FoodResult & { last: Portion };
// Food search: groups in order (My foods, RecipeHub, Basic foods, FatSecret, USDA branded, Open Food Facts, Saved
// foods); a close spelling ("Did you mean …?") comes only when little was found
export type SearchGroup = { source: string; label: string; foods: FoodResult[] };
export type SearchResult = { groups: SearchGroup[]; errors: { source: string; message: string }[]; searched: string[]; suggestion?: string };
export type Meal = "breakfast" | "lunch" | "dinner" | "snacks" | "supplements";
export type Unit = "serving" | "g" | "oz" | "ml" | "fl_oz" | "cup" | "tbsp" | "tsp";
export type LogEntry = {
  id: number;
  day: string;
  meal: Meal;
  name: string;
  brand: string | null;
  icon: string;
  imageUrl: string | null;
  servingIndex: number;
  unit: Unit;
  quantity: number;
  fraction: number;
  servings: Serving[];
  nutrients: Nutrients;
  aiEstimated: boolean;
  source: string;
  sourceRef: string | null;
  treat?: boolean; // §40b: paid from the weekly workout-calorie bank on purpose
  restaurant?: boolean; // its brand is a restaurant (the chain list, the person's own say, or a menu item)
};
export type Range = { min: number; max: number };
export type PlanId = "maintenance" | "relaxed" | "steady" | "accelerated" | "vigorous";
/** Limits are ranges from 0. */
export type LimitNutrient = "saturated_fat_g" | "added_sugar_g" | "sodium_mg";
export type ExtraNutrient = "carbs_g" | "fat_g" | LimitNutrient;
/** Null on targets saved before 1.1.0. */
export type ExtraRanges = Partial<Record<ExtraNutrient, Range | null>>;
export type Targets = ExtraRanges & { calories: Range; protein_g: Range; fiber_g: Range; water_ml: Range; plan: PlanId | null; effectiveFrom: string };
export type TargetRanges = Omit<Targets, "plan" | "effectiveFrom">;
export type Plan = {
  id: PlanId;
  name: string;
  lbsPerWeek: number;
  calories: number;
  weeksToGoal: number | null;
  recommended: boolean;
  notRecommended: boolean;
  bestFor: string;
  targets: TargetRanges; // exactly what selecting this plan sets
};
export type PlansResponse = { tdee: number; floor: number; plans: Plan[]; explanation: string; current: PlanId | null };
// How active the day is, not counting workouts (×1.2 / 1.3 / 1.4 / 1.5)
export type Activity = "sitting" | "some" | "most" | "physical";
export type Body = { sex: "male" | "female"; birthDate: string /* YYYY-MM-DD */; heightCm: number; weightKg: number; goalWeightKg: number; activity: Activity; glp1: boolean };
// GET/PUT /api/body: needsReview is set on bodies saved before the questions changed (cleared by PUT)
export type SavedBody = Body & { needsReview: boolean };
export type MealTotals = { calories: number; protein_g: number; carbs_g: number; fat_g: number; fiber_g: number; suggested: number | null };
export type Day = {
  day: string;
  entries: LogEntry[];
  totals: Nutrients & { unknownCount: Record<string, number> };
  meals: Record<Meal, MealTotals>;
  targets: Targets | null;
  exercise: { calories: number }; // workout calories earned that day
  activity?: DayActivity;
  workoutCalories?: DayWorkoutCalories;
  streak: number;
};
// Activity (§40b): GET /api/activity/:day (also in the day as activity). steps: Health's number, else the typed one.
export type WorkoutType = "walk" | "run" | "cycling" | "strength" | "swim" | "hike" | "yoga" | "hiit" | "sport" | "other";
export type Workout = { id: number; day: string; type: WorkoutType; minutes: number; calories: number | null; source: "manual" | "health"; externalId: string | null; note: string | null };
export type DayActivity = { day: string; steps: number | null; stepsSource: "manual" | "health" | null; typedSteps: number | null; stepGoal: number | null; workouts: Workout[]; earned: number; activeMinutes: number };
// Goals › Your plan › Workout calories: GET/PUT /api/workout-calories (a change applies from today on)
export type WorkoutMode = "show" | "add" | "bank";
export type WorkoutCalorieSettings = { mode: WorkoutMode; countPct: 25 | 50 | 75 | 100; weeklyCap: number };
export type WorkoutBank = {
  weekStart: string;
  balance: number;
  deposited: number;
  spent: number;
  weeklyCap: number;
  days: { day: string; deposit: number; spent: number }[]; // the week so far, up to the day
  thisDay: { overBy: number; covered: number; treatSpent: number };
};
export type DayWorkoutCalories = WorkoutCalorieSettings & { earned: number; added: number; planCalories: Range | null; status: "below" | "in" | "above" | null; bank: WorkoutBank | null };
export type MealWindows = { breakfast: string; lunch: string; snacks: string; dinner: string };
export type GoalEstimateBasis = "scale" | "trend";
export const GOAL_ESTIMATE_WEEKS = [6, 12, 26] as const;
export type GoalEstimateWeeks = (typeof GOAL_ESTIMATE_WEEKS)[number];
export type SettingsMe = {
  mealWindows: MealWindows;
  waterButtonsMl: number[];
  weekStart: number /* 0 = Sunday … 6 = Saturday */;
  dateFormat?: string /* a key of dateFormat.ts */;
  /** Goal estimate (Profile): a line through the scale weigh-ins or the trend, over the last 6, 12 or 26 weeks */
  goalEstimateBasis?: GoalEstimateBasis;
  goalEstimateWeeks?: GoalEstimateWeeks;
  /** On: adding the same food to a meal grows the entry there; off: each add is its own line */
  combineSameFood?: boolean;
  glp1On?: boolean /* tracking a GLP-1: set up, or the body profile says so (§46) */;
};
export type Units = "imperial" | "metric";
// GET /api/weight: kg, unrounded. trendKg is the smoothed weight; projection.kgPerWeek > 0 means losing.
export type WeighIn = { day: string; weightKg: number; trendKg: number; note: string | null };
export type WeightProjection = { status: "ok" | "not_enough" | "not_losing" | "reached"; date?: string; kgPerWeek?: number };
// The Goal date widget's numbers (§40a; backend/src/lib/weight.ts goalDateOf): kg, days as YYYY-MM-DD, all after today
export type GoalDate =
  | { status: "no_goal" | "reached" | "not_enough" }
  | { status: "not_heading"; kgPerWeek: number }
  | { status: "ok"; kgPerWeek: number; toGoKg: number; weeks: { min: number; max: number }; date: string; earliest: string; latest: string };
export type Weight = {
  weighIns: WeighIn[];
  start: { day: string; weightKg: number } | null;
  latest: { day: string; weightKg: number } | null;
  trendKg: number | null;
  goalKg: number | null;
  /** lost so far by the scale (first − latest weigh-in) */
  lostKg: number | null;
  /** lost so far by the trend (first weigh-in − latest trend); missing from older servers */
  lostTrendKg?: number | null;
  projection: WeightProjection;
  goalDate: GoalDate;
  replanHint: boolean;
};
// GLP-1 (M3 §13 B): weekly shots, injection sites in rotation order, side-effect levels 1 mild … 3 strong
export const SITES = ["abdomen_left", "abdomen_right", "thigh_left", "thigh_right", "arm_left", "arm_right"] as const;
export type Site = (typeof SITES)[number];
export const SIDE_EFFECTS = ["nausea", "low_appetite", "fatigue", "constipation", "diarrhea", "heartburn", "headache"] as const;
export type SideEffect = (typeof SIDE_EFFECTS)[number];
// W1: a dose's unit (a compounded dose can be in units or ml); the standard medications come from the server
export type DoseUnit = "mg" | "units" | "ml";
export type Medication = { name: string; ingredient: string; doses: number[] };
export type Glp1Settings = { medication: string; doseMg: number; doseUnit?: DoseUnit; injectionWeekday: number /* 0 = Sunday */ };
export type Shot = { day: string; medication: string; doseMg: number; doseUnit?: DoseUnit; site: Site; note: string | null };
export type Glp1View = {
  settings: Glp1Settings | null;
  lastShot: Shot | null;
  nextDue: string | null;
  status: "none" | "upcoming" | "due" | "overdue";
  overdueDays: number;
  suggestedSite: Site;
  shots: Shot[]; // newest first
  doseHistory: { day: string; doseMg: number; medication: string }[]; // oldest first; the first shot and every change
  medications?: Medication[];
};
export type SideEffectDay = { day: string; effects: Partial<Record<SideEffect, 1 | 2 | 3>>; note: string | null };
export type AfterInjection = {
  enough: boolean;
  days: { offset: number; avgCalories: number | null; avgProtein: number | null; daysCounted: number }[];
  sideEffects: Record<string, number>[]; // 7 entries (days since the shot): each side effect's average severity (1-3, to 1 decimal) over the check-ins at that day that include it; absent = not reported
  nextShot: string | null;
};
// M3 weekly trends, badges, vacation mode (GET /api/trends/weekly, /api/badges, /api/vacations)
export type TrendKey = "calories" | "protein_g" | "fiber_g" | "water_ml" | ExtraNutrient;
export type WeekTrend = { start: string; end: string; daysLogged: number; caloriesInRange?: number; avg: Record<TrendKey, number | null>; status: Record<TrendKey, "below" | "in" | "above" | null>; missing?: Record<LimitNutrient, number> /* foods that didn't say */; weightChangeKg: number | null };
// count: Goal met only (§40c) — goals completed; earnedOn is the latest one's day
export type Badge = { id: string; earnedOn: string | null; seen: boolean; count?: number };
export type Vacation = { id: number; from: string; to: string };
// RecipeHub link (§14 A): GET/PUT/DELETE /api/settings/culury (the key never comes back), GET /api/culury/plan
// (selected day first; recipeId null = a note, not loggable), GET /api/culury/recipes/:id
// enabled: the person's own RecipeHub switch (PUT /api/settings/culury/enabled); off = RecipeHub is never asked
export type CuluryLink = { url: string | null; hasKey: boolean; enabled: boolean };
export type CuluryPlan = { linked: boolean; days: { day: string; items: { slot: string; title: string; recipeId: number | null; servings: number | null; note: string | null }[] }[]; errors: SourceError[] };
export type CuluryRecipe = { food: FoodResult; hasNutrition: boolean; outdated: boolean };
// Restaurants (§14 B): lookupsLeft is Spoonacular points left today (null: not set up / not known yet)
export type RestaurantSource = "spoonacular" | "fatsecret";
// turnedOff: keys are saved but the admin switched every source off (Settings › Integrations)
export type RestaurantStatus = { sources: RestaurantSource[]; lookupsLeft: number | null; turnedOff: boolean };
export type MenuHit = { source: RestaurantSource; sourceId: string; chain: string; name: string; calories: number | null; cacheId: number | null; imageUrl: string | null };
export type MenuSearch = { items: MenuHit[]; lookupsLeft: number | null; errors: { source: RestaurantSource; message: string }[] };
export type RestaurantFavourites = { chains: { chain: string; foods: FoodResult[] }[] };

// Backups (Settings › Data), as GET /api/admin/backups sends them
export type Backup = { name: string; size: number; createdAt: string };
// problem: why the nightly backup needs looking at (the last one failed, or none for over 36 hours); null when fine
export type BackupList = { backups: Backup[]; keep: number; unreadableKeys: string[]; problem: string | null };
export type RestoreResult = { restored: { schema: number; users: number; photos: number }; unreadableKeys: string[] };

// Import weight history (Settings › Data, §19): POST /api/weight/import/preview and /api/weight/import (multipart).
// units: the file's; dateFormat: how 03/04/2025 is read (mdy = Month/Day/Year); dateFormatMatters: the file has such dates
export type WeightImportOptions = { dateColumn: number; weightColumn: number; units: "lb" | "kg"; dateFormat: "mdy" | "dmy" };
export type WeightImportPreview = WeightImportOptions & {
  columns: string[];
  dateFormatMatters: boolean;
  count: number;
  from: string | null;
  to: string | null;
  existingDays: number;
  unreadable: number;
  problems: { line: number; reason: string }[];
  // existing: the day already has a weigh-in in ByteSize
  rows: { day: string; weightKg: number; existing: boolean }[];
};
export type WeightImportResult = { imported: number; kept: number; replaced: number; from: string; to: string };

// Settings › App info (§29): GET /api/app-info. everyone: the admin's totals only; shots null: GLP-1 is off;
// weightLost null: no loss to show (in the person's units); countingSince: the day the counted numbers began
export type OutsideLookups = { total: number; off: number; usda: number; fatsecret: number; spoonacular: number; culury: number };
export type AppInfo = {
  you: {
    daysLogged: number; foodsLogged: number; differentFoods: number; myFoods: number; weighIns: number;
    weightLost: { amount: number; unit: "lb" | "kg" } | null;
    /** the same by the trend; missing from older servers */
    weightLostTrend?: { amount: number; unit: "lb" | "kg" } | null;
    shots: number | null; longestStreak: number; memberSince: string;
    barcodesScanned: number; photosRead: number; aiEstimates: number; aiInsights?: number; mcpCalls?: number; lookupsSaved: number; outsideLookups: OutsideLookups;
  };
  everyone?: { people: number; daysLogged: number; foodsLogged: number; barcodesScanned: number; outsideLookups: number; lookupsSaved: number };
  countingSince: string;
  version: string;
};

// ---- Insights (§43): GET /api/insights ----
export type WeekNumbers = {
  from: string;
  to: string;
  daysLogged: number;
  daysInRange: number;
  avgCalories: number | null;
  avgProtein: number | null;
  plan: { calories: { min: number; max: number }; proteinMin: number } | null;
  waterDays: number;
  steps: { days: number; average: number | null };
  workouts: { count: number; minutes: number };
  trendChange: number | null; // in weightUnit; negative: down
  weightUnit: "lb" | "kg";
};
export type RecapContent = { summary: string; wentWell: string[]; slipped: string[]; tryNext: string; numbers: WeekNumbers };
export type ProteinContent = {
  intro: string | null;
  additions: { suggestion: string; why: string }[];
  swaps: { food: string; swap: string; saving: string }[];
  facts: { from: string; to: string; daysLogged: number; topSources: { food: string; protein_g: number; times: number }[]; shortDays: { date: string; protein_g: number; min: number; shortBy: number }[] };
};
export type AnswerContent = { answer: string; offTopic: boolean };
type InsightBase = { id: number; source: "weekly" | "refresh" | "ask" | "demo"; soFar: boolean; periodStart: string; periodEnd: string; question: string | null; createdAt: string };
export type RecapInsight = InsightBase & { kind: "recap"; content: RecapContent };
export type ProteinInsight = InsightBase & { kind: "protein"; content: ProteinContent };
export type AnswerInsight = InsightBase & { kind: "answer"; content: AnswerContent };
export type Insight = RecapInsight | ProteinInsight | AnswerInsight;
export type InsightsView = {
  aiReady: boolean;
  weeklyOn: boolean;
  email: { on: boolean; available: boolean; hasAddress: boolean }; // §45: emailing the weekly recap
  week: { from: string; to: string; numbers: WeekNumbers };
  recaps: RecapInsight[];
  protein: ProteinInsight | null;
  answers: AnswerInsight[];
  limits: { questionsLeft: number; questionsPerDay: number; recapRefreshIn: number; proteinRefreshIn: number };
};
export type LatestInsight = { aiReady: boolean; recap: { periodStart: string; periodEnd: string; soFar: boolean; summary: string; createdAt: string } | null };

// Goals with a start and end (§40c): GET /api/goals. Progress is worked out by the server (live, or kept once the end
// has passed: frozen). Weight targets and values are kg.
export type GoalType = "logging_days" | "protein_days" | "calorie_days" | "water_days" | "weigh_ins" | "fiber_days" | "streak" | "steps" | "workouts" | "active_minutes" | "weight_by_date";
export type GoalPeriod = "week" | "month" | "stretch";
// unjudged: shown, never hit or missed (a partial week under 4 days, a month under 15, a stretch ended early)
export type GoalPeriodProgress = { start: string; end: string; value: number | null; target: number; status: "hit" | "missed" | "open" | "unjudged" };
export type GoalProgress = {
  // ended: ended early with nothing to judge (neither completed nor missed)
  state: "upcoming" | "active" | "completed" | "missed" | "ended";
  periods: GoalPeriodProgress[];
  current: GoalPeriodProgress | null;
  hit: number;
  done: number;
  of: number | null;
  // judged periods to hit to complete it (80% rounded up for each week / each month); null: ongoing
  needed: number | null;
  startKg: number | null;
  asOf: string;
};
export type Goal = {
  id: number;
  type: GoalType;
  name: string;
  target: number;
  period: GoalPeriod;
  measure: "total" | "average" | null;
  start: string;
  end: string | null;
  createdAt: string;
  endedEarly: boolean;
  frozen: boolean;
  progress: GoalProgress;
};
export type GoalsList = { active: Goal[]; past: Goal[] };

// GET /api/stats/calories-week: the weekly calorie widgets (2026-12-04). The server works out every figure.
export type WeekMeal = "breakfast" | "lunch" | "dinner" | "snacks";
export type DayStatus = "below" | "in" | "above" | null;
export interface CaloriesWeekDay {
  day: string;
  logged: boolean;
  total: number;
  status: DayStatus;
  byMeal: Record<WeekMeal, number>;
  rangeMin: number | null;
  rangeMax: number | null;
}
export interface CaloriesWeek {
  weekStart: string;
  weekEnd: string;
  today: string;
  compareThrough: string;
  range: { min: number; max: number } | null;
  thisWeek: CaloriesWeekDay[];
  lastWeek: { day: string; logged: boolean; total: number }[];
  summary: {
    total: number;
    avgPerLoggedDay: number | null;
    loggedDays: number;
    thisWeekToDate: number;
    lastWeekToDate: number;
    diff: number | null;
    daysUnder: number;
    daysInRange: number;
    daysOver: number;
    lastWeekAvg: number | null;
    meals: { meal: WeekMeal; total: number; avgPerLoggedDay: number | null; share: number | null }[];
  };
}

// Chart widgets (0.28.0): GET /api/stats/*. The server works out every figure; the widgets only draw them.
export type StatNutrient = "calories" | "protein_g" | "fiber_g" | ExtraNutrient;
export interface NutrientWeekDay {
  day: string;
  logged: boolean;
  total: number;
  rangeMin: number | null;
  rangeMax: number | null;
  status: DayStatus;
  isToday: boolean;
  missing?: number; // limits only: foods that didn't say (counted as 0)
}
export interface NutrientWeek {
  weekStart: string;
  weekEnd: string;
  today: string;
  nutrient: StatNutrient;
  moreIsFine: boolean;
  range: { min: number; max: number } | null;
  days: NutrientWeekDay[];
  summary: { avgPerLoggedDay: number | null; loggedDays: number; daysBelow: number; daysIn: number; daysAbove: number };
  available: { nutrient: StatNutrient; avgPerLoggedDay: number | null; status: DayStatus; missing?: number }[];
}
export interface CaloriesMonthDay {
  day: string;
  logged: boolean;
  total: number;
  status: DayStatus;
  future: boolean;
}
export interface CaloriesMonth {
  month: string; // YYYY-MM
  today: string;
  days: CaloriesMonthDay[];
  summary: { inRange: number; under: number; over: number; notLogged: number; daysSoFar: number };
}
export interface MacroSplit {
  calories: number;
  protein_g: number;
  carbs_g: number;
  fat_g: number;
  shares: { protein: number; carbs: number; fat: number } | null; // whole percents adding to 100
  loggedDays: number;
}
export interface MacrosStats {
  day: MacroSplit;
  thisWeek: MacroSplit;
  lastWeek: MacroSplit;
}
export interface StepsWeekDay {
  day: string;
  steps: number | null;
  hit?: boolean; // against the exact goal per day (goalPerDay is rounded); absent from a 0.28.0-before-fix server
  workoutCalories: number;
  workouts: number;
  isToday: boolean;
}
export interface StepsWeek {
  weekStart: string;
  weekEnd: string;
  today: string;
  goalPerDay: number | null;
  days: StepsWeekDay[];
  summary: { avgSteps: number | null; daysHit: number; fullDays: number; workouts: number; workoutCalories: number };
}
export interface StatsGauge {
  value: number;
  min: number | null;
  max: number | null;
}
// GET /api/stats/today: the figures the Home Screen widgets show. nextShot.inDays is negative when the shot is overdue.
export interface TodayStats {
  day: string;
  asOf: string;
  units: "imperial" | "metric";
  calories: { eaten: number; min: number | null; max: number | null; status: DayStatus; toGo: number; over: number };
  protein_g: StatsGauge;
  fiber_g: StatsGauge;
  water_ml: StatsGauge;
  nextShot: { day: string; inDays: number } | null;
}
