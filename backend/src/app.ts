import path from "node:path";
import Fastify, { type FastifyInstance, type FastifyRequest } from "fastify";
import { ZodError } from "zod";
import { and, eq, isNull, lt, or } from "drizzle-orm";
import type { Db } from "./db/index.js";
import { apiKeys, users } from "./db/schema.js";
import { HttpError } from "./lib/errors.js";
import { hashApiKey, verifyToken } from "./lib/auth.js";
import { ACT_AS_HEADER, BAD_KEY, DEFAULT_KEY_RATE_LIMIT, KEYS_CANT, KEY_READ_ROUTES, KEY_SHAPE, KEY_TOO_FAST, NO_SUCH_USER, LAST_USED_EVERY_MS, isKeyLike, keyDenial, keyLimiter, sameHash, wrongKeyLimiter, type KeyRateLimit } from "./lib/apiKeys.js";
import apiKeyRoutes from "./routes/api-keys.js";
import inviteRoutes from "./routes/invites.js";
import { sessionForToken } from "./lib/sessions.js";
import { DEFAULT_RATE_LIMIT, rateLimits, securityHeaders, type RateLimitOptions } from "./lib/security.js";
import healthRoutes from "./routes/health.js";
import authRoutes from "./routes/auth.js";
import adminUserRoutes from "./routes/admin-users.js";
import profileRoutes from "./routes/profile.js";
import passkeyRoutes from "./routes/passkeys.js";
import { AiService, type AiFetch } from "./lib/ai.js";
import { logEvent } from "./lib/appLog.js";
import aiSettingsRoutes from "./routes/settings-ai.js";
import logRoutes from "./routes/logs.js";
import foodSourceRoutes from "./routes/food-sources.js";
import bodyPlanRoutes from "./routes/body-plans.js";
import settingsMeRoutes from "./routes/settings-me.js";
import foodRoutes from "./routes/foods.js";
import myFoodRoutes from "./routes/my-foods.js";
import foodLogRoutes from "./routes/log.js";
import dashboardRoutes from "./routes/dashboard.js";
import photoRoutes from "./routes/photos.js";
import weightRoutes from "./routes/weight.js";
import weightImportRoutes from "./routes/weight-import.js";
import glp1Routes from "./routes/glp1.js";
import activityRoutes from "./routes/activity.js";
import goalRoutes from "./routes/goals.js";
import trendRoutes from "./routes/trends.js";
import caloriesWeekRoutes from "./routes/calories-week.js";
import statsRoutes from "./routes/stats.js";
import culuryRoutes from "./routes/culury.js";
import restaurantRoutes from "./routes/restaurants.js";
import restaurantBrandRoutes from "./routes/restaurant-brands.js";
import { restaurantFlagsHook } from "./lib/restaurantBrands.js";
import backupRoutes from "./routes/backups.js";
import { scheduleBackups } from "./lib/backup.js";
import exportRoutes from "./routes/export.js";
import appInfoRoutes from "./routes/app-info.js";
import insightsRoutes from "./routes/insights.js";
import { scheduleInsights } from "./lib/insightsRun.js";
import { scheduleCountingSince } from "./lib/usage.js";
import { scheduleLookupCleanup } from "./lib/lookups.js";
import { scheduleUploadCleanup, setPhotoSecret } from "./lib/photos.js";
import { MailService, type EmailConfig, type TransportFactory } from "./lib/mail.js";
import emailSettingsRoutes from "./routes/settings-email.js";
import passwordResetRoutes from "./routes/password-reset.js";
import oauthRoutes, { appOriginsFromEnv } from "./routes/oauth.js";

declare module "fastify" {
  interface FastifyInstance {
    db: Db;
    jwtSecret: string;
    now: () => Date; // the clock (tests can set it)
    ai: AiService;
    foodFetch: typeof fetch; // Open Food Facts / USDA (tests swap in a fake food web)
    dataDir: string; // where ByteSize keeps files (uploads/...)
    sleep: (ms: number) => Promise<void>; // waits (the restaurant queue); tests record instead of waiting
    mail: MailService; // Settings › Email: forgot-password codes
    oauthFetch?: typeof fetch; // the OAuth provider (tests swap in a pretend one)
    appOrigins: string[]; // the app's own addresses from .env (APP_URL, PASSKEY_ORIGINS)
    wrongKeys: ReturnType<typeof wrongKeyLimiter> | null; // wrong API keys per address (REST and the MCP port)
  }
  interface FastifyRequest {
    // keyId: the call came with a personal API key (sessionId is then 0, isAdmin only for an Admin key, whose owner is an admin; lib/guards.ts requireAdmin still keeps keys to the admin views)
    auth?: { userId: number; sessionId: number; isAdmin: boolean; keyId?: number };
  }
}

// Open to anyone: everything else under /api needs a signed-in user
const PUBLIC_ROUTES = new Set([
  "GET /api/health",
  "GET /api/auth/status",
  "POST /api/auth/setup",
  "POST /api/auth/login",
  "POST /api/auth/logout",
  "POST /api/passkeys/login/options",
  "POST /api/passkeys/login/verify",
  "POST /api/auth/forgot",
  "POST /api/auth/reset",
  "POST /api/auth/oauth/start",
  "GET /api/auth/oauth/callback",
  "POST /api/auth/oauth/finish",
  "POST /api/invites/check", // the invite page: the token in the body is the permission
  "POST /api/invites/accept",
  "GET /api/photos/:id", // the owner's login or the URL's signature (an <img> can't send the token)
]);

export interface AppOptions {
  db: Db;
  jwtSecret: string;
  logger?: boolean | { level?: string; stream?: NodeJS.WritableStream }; // tests: a stream to read the server log
  now?: () => Date;
  rateLimit?: RateLimitOptions | false; // tests turn it off
  aiFetch?: AiFetch; // tests swap in a fake AI
  aiTimeScale?: number; // tests shrink AI waits
  foodFetch?: typeof fetch; // tests swap in a fake food web
  dataDir?: string; // default: DATA_DIR, else ./data/app (tests use a temp folder)
  sleep?: (ms: number) => Promise<void>;
  backupSchedule?: boolean; // the daily backup (default on; tests turn it off)
  insightsSchedule?: boolean; // the weekly insights run (default on; tests turn it off and call it themselves)
  emailEnv?: EmailConfig | null; // email settings from .env (used when none are saved in the app)
  mailTransport?: TransportFactory; // tests swap in a fake: no email is ever sent
  oauthFetch?: typeof fetch; // tests: a pretend OAuth provider
  appOrigins?: string[]; // default: APP_URL and PASSKEY_ORIGINS from .env
  keyRateLimit?: KeyRateLimit | false; // requests per personal API key (default 120 a minute)
}

export function buildApp(opts: AppOptions): FastifyInstance {
  // X-Forwarded-For is only believed from TRUST_PROXY (your reverse proxy's address). By default only this machine
  // is trusted: trusting every private address let any device on the network fake a new address on each try.
  const app = Fastify({ logger: opts.logger ?? false, trustProxy: process.env.TRUST_PROXY || "loopback" });
  app.decorate("db", opts.db);
  app.decorate("jwtSecret", opts.jwtSecret);
  app.decorate("now", opts.now ?? (() => new Date()));
  app.decorate("ai", new AiService(opts.db, opts.jwtSecret, opts.aiFetch, opts.aiTimeScale ?? 1));
  app.decorate("foodFetch", opts.foodFetch ?? ((input: Parameters<typeof fetch>[0], init?: RequestInit) => fetch(input, init)));
  app.decorate("sleep", opts.sleep ?? ((ms: number) => new Promise<void>((res) => setTimeout(res, ms))));
  app.decorate("mail", new MailService(opts.db, opts.jwtSecret, opts.emailEnv ?? null, opts.mailTransport, app.now));
  app.decorate("oauthFetch", opts.oauthFetch);
  app.decorate("appOrigins", opts.appOrigins ?? appOriginsFromEnv(process.env));
  app.addHook("onClose", async () => app.mail.idle()); // emails still on their way go out first
  setPhotoSecret(opts.jwtSecret);
  app.decorate("dataDir", path.resolve(opts.dataDir ?? process.env.DATA_DIR ?? "data/app"));

  app.setErrorHandler((err, req, reply) => {
    if (err instanceof ZodError) {
      return reply.status(400).send({ error: "Invalid request", details: err.issues.map((i) => ({ path: i.path.join("."), message: i.message })) });
    }
    if (err instanceof HttpError) return reply.status(err.statusCode).send({ ...err.extra, error: err.message });
    const status = (err as { statusCode?: number }).statusCode;
    if (status && status < 500) return reply.status(status).send({ error: (err as Error).message });
    req.log.error(err);
    void logEvent(opts.db, { category: "api", level: "error", source: `${req.method} ${req.routeOptions.url ?? req.url.split("?")[0]}`, event: "Server error", detail: (err as Error).message, userId: req.auth?.userId ?? null });
    return reply.status(500).send({ error: "Something went wrong" });
  });
  app.setNotFoundHandler((req, reply) => reply.status(404).send({ error: `Not found: ${req.method} ${req.url.split("?")[0]}` }));

  securityHeaders(app);
  rateLimits(app, opts.rateLimit ?? DEFAULT_RATE_LIMIT);

  // A personal API key (Settings › API keys): its owner, on the routes lib/apiKeys.ts opens to keys, and
  // nowhere else. Wrong, deleted, malformed or the owner turned off: 401, all with the same message. The key
  // is never logged: only its first characters.
  const keyOverLimit = opts.keyRateLimit === false ? null : keyLimiter(opts.keyRateLimit ?? DEFAULT_KEY_RATE_LIMIT);
  const wrongKeys = opts.rateLimit === false ? null : wrongKeyLimiter(opts.rateLimit ?? DEFAULT_RATE_LIMIT);
  app.decorate("wrongKeys", wrongKeys); // shared with the MCP port, so wrong keys there and here add up
  async function keyCaller(req: FastifyRequest, key: string) {
    // A wrong key: 401, or 429 once this address has sent too many (a valid key is looked up first and never blocked)
    const wrong = async () => {
      const r = wrongKeys?.failed(req.ip, app.now().getTime());
      if (!r?.over) return new HttpError(401, BAD_KEY);
      if (r.justOver) {
        await logEvent(opts.db, { category: "auth", level: "warning", source: "API keys", event: "Too many wrong API keys from one address", detail: `${req.ip}: wrong keys answered 429 for a while (valid keys still work)` });
      }
      return new HttpError(429, `Too many tries. Wait ${Math.ceil(r.waitMs / 1000)} seconds and try again.`);
    };
    if (!KEY_SHAPE.test(key)) throw await wrong();
    const hash = hashApiKey(key);
    const [row] = await opts.db
      .select({ id: apiKeys.id, userId: apiKeys.userId, keyHash: apiKeys.keyHash, access: apiKeys.access, prefix: apiKeys.prefix, lastUsedAt: apiKeys.lastUsedAt, disabled: users.disabled, ownerIsAdmin: users.isAdmin })
      .from(apiKeys)
      .innerJoin(users, eq(users.id, apiKeys.userId))
      .where(eq(apiKeys.keyHash, hash));
    // An admin key whose owner is no longer an admin is as good as no key
    if (!row || !sameHash(row.keyHash, hash) || row.disabled || (row.access === "admin" && !row.ownerIsAdmin)) throw await wrong();
    // No such route (or only the web app's catch-all): the 404 handler answers, as nobody
    if (!req.routeOptions.url || req.routeOptions.url === "/*") return;
    const denial = keyDenial(row.access, req.method, req.routeOptions.url);
    if (denial) throw new HttpError(403, denial);
    const now = app.now();
    if (keyOverLimit?.(row.keyHash, now.getTime())) throw new HttpError(429, KEY_TOO_FAST);
    // An admin key reading someone else's data (read routes only): the person it names, if they exist and aren't turned off
    let userId = row.userId;
    const actAs = req.headers[ACT_AS_HEADER];
    if (actAs !== undefined) {
      const m = req.method === "HEAD" ? "GET" : req.method;
      if (row.access !== "admin" || m !== "GET" || !KEY_READ_ROUTES.has(`GET ${req.routeOptions.url}`)) throw new HttpError(403, KEYS_CANT);
      const id = Number(actAs);
      const [person] = Number.isInteger(id) && id > 0 && id <= 2147483647 ? await opts.db.select({ id: users.id, disabled: users.disabled }).from(users).where(eq(users.id, id)) : [];
      if (!person || person.disabled) throw new HttpError(404, NO_SUCH_USER);
      userId = person.id;
    }
    req.auth = { userId, sessionId: 0, isAdmin: row.access === "admin", keyId: row.id };
    req.log.debug({ apiKey: row.prefix, keyId: row.id, userId: row.userId }, "API key used");
    // Last used: at most once a minute, and no write at all within the minute
    if (row.lastUsedAt && now.getTime() - row.lastUsedAt.getTime() < LAST_USED_EVERY_MS) return;
    await opts.db
      .update(apiKeys)
      .set({ lastUsedAt: now })
      .where(and(eq(apiKeys.id, row.id), or(isNull(apiKeys.lastUsedAt), lt(apiKeys.lastUsedAt, new Date(now.getTime() - LAST_USED_EVERY_MS)))));
  }

  // Who is calling: a personal API key, or a login token whose user is still allowed in and whose device is still signed in
  app.addHook("onRequest", async (req) => {
    const route = `${req.method} ${req.routeOptions.url ?? req.url}`;
    const header = req.headers.authorization;
    if (header?.startsWith("Bearer ") && isKeyLike(header.slice(7))) {
      if (req.url.startsWith("/api/")) await keyCaller(req, header.slice(7)); // (the web app's pages don't take keys)
      if (req.auth) return;
      // otherwise on as nobody: public routes, the 404 handler, or 401 below
    } else if (header?.startsWith("Bearer ")) {
      const claims = verifyToken(header.slice(7), opts.jwtSecret);
      if (claims) {
        const [user] = await opts.db.select({ tv: users.tokenVersion, isAdmin: users.isAdmin, disabled: users.disabled }).from(users).where(eq(users.id, claims.userId));
        // A turned-off account, or a token from before "sign out everywhere" / a password change, stops at once
        const session = user && !user.disabled && user.tv === claims.tokenVersion ? await sessionForToken(opts.db, req, header.slice(7), claims, app.now()) : null;
        if (session) {
          req.auth = { userId: claims.userId, sessionId: session.id, isAdmin: user.isAdmin };
          return;
        }
      }
    }
    if (!req.url.startsWith("/api/") || PUBLIC_ROUTES.has(route)) return;
    // No such route (or only the web app's catch-all, which hands /api back to it): the 404 handler answers
    if (!req.routeOptions.url || req.routeOptions.url === "/*") return;
    throw new HttpError(401, "Not logged in");
  });

  restaurantFlagsHook(app); // every answer with foods or log entries says which are restaurants (on the root: all routes)
  app.register(healthRoutes);
  app.register(authRoutes);
  app.register(passwordResetRoutes); // forgot password: an emailed 6-digit code
  app.register(oauthRoutes); // sign in with OAuth / OpenID Connect, Link my account
  app.register(emailSettingsRoutes); // Settings › Email (admin)
  app.register(adminUserRoutes);
  app.register(inviteRoutes); // Settings › Users › Invite by email, and the invite page
  app.register(profileRoutes);
  app.register(passkeyRoutes);
  app.register(aiSettingsRoutes);
  app.register(logRoutes);
  app.register(foodSourceRoutes);
  app.register(bodyPlanRoutes);
  app.register(settingsMeRoutes);
  app.register(foodRoutes);
  app.register(myFoodRoutes);
  app.register(foodLogRoutes);
  app.register(dashboardRoutes); // the person's widget layouts (Dashboard, Goals)
  app.register(photoRoutes); // registers multipart uploads for its own routes only
  app.register(weightRoutes);
  app.register(weightImportRoutes); // Settings › Data: weight history from a CSV (multipart for its own routes only)
  app.register(glp1Routes);
  app.register(activityRoutes); // steps, workouts, workout calories in the plan (§40b)
  app.register(goalRoutes); // goals with a start and end (§40c)
  app.register(trendRoutes); // weekly trends, badges, vacations
  app.register(caloriesWeekRoutes); // the weekly calorie widgets
  app.register(statsRoutes); // the chart widgets and the Home Screen "today" call
  app.register(culuryRoutes); // the person's RecipeHub link: meal plan and recipes
  app.register(restaurantRoutes); // restaurant menus (Spoonacular, FatSecret)
  app.register(restaurantBrandRoutes); // "Treat <brand> as a restaurant" / "Not a restaurant"
  app.register(backupRoutes); // admin: whole-server backups and restore
  app.register(exportRoutes); // Download my data
  app.register(appInfoRoutes); // Settings › App info: fun usage numbers
  app.register(apiKeyRoutes); // Settings › API keys: a person's own keys for their tools
  app.register(insightsRoutes); // Insights (§43): weekly recap, protein help and food swaps, ask a question
  scheduleUploadCleanup(app);
  scheduleCountingSince(app); // the day usage counting began
  scheduleLookupCleanup(app); // kept foods and searches past their source's hours (foods in use stay)
  if (opts.backupSchedule ?? true) scheduleBackups(app); // daily backup after BACKUP_HOUR
  if (opts.insightsSchedule ?? true) scheduleInsights(app); // each person's weekly recap, about 6 am after their week ends
  return app;
}
