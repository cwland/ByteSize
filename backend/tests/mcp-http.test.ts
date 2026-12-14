import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import { Writable } from "node:stream";
import type { FastifyInstance } from "fastify";
import { setupTestApp, type TestApp } from "./helpers.js";
import { appLog } from "../src/db/schema.js";
import { logsSettled } from "../src/lib/appLog.js";
import { buildMcpApp } from "../src/mcp/http.js";
import { redactUrl } from "../src/lib/redact.js";

// The MCP port: only POST /mcp and GET /health, a key on every call, nothing else served
let t: TestApp;
let mcp: FastifyInstance;
let logs: string[] = [];
let key = "";
beforeAll(async () => {
  t = await setupTestApp();
  const stream = new Writable({ write: (chunk, _e, done) => (logs.push(chunk.toString()), done()) });
  mcp = await buildMcpApp({ app: t.app, db: t.db, logger: { level: "info", stream } });
});
afterAll(async () => (await mcp.close(), await t.close()));
beforeEach(async () => {
  await t.reset();
  await t.login();
  key = (await t.api("POST", "/api/keys", { name: "Claude", access: "edit" })).body.key;
  logs = [];
});

const HEADERS = { "content-type": "application/json", accept: "application/json, text/event-stream" };
const INIT = { jsonrpc: "2.0", id: 1, method: "initialize", params: { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "test", version: "1" } } };
const rpc = (method: string, params: object = {}) => ({ jsonrpc: "2.0", id: 2, method, params });
const post = (m: FastifyInstance, url: string, payload: object, headers: Record<string, string> = {}) => m.inject({ method: "POST", url, payload, headers: { ...HEADERS, ...headers } });
const missingKey = "bs_" + "Q".repeat(43);

describe("the MCP port", () => {
  it("GET /health answers with the version", async () => {
    const res = await mcp.inject({ method: "GET", url: "/health" });
    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({ ok: true, version: expect.any(String) });
  });

  it("serves nothing else: the web app and the API are not here", async () => {
    for (const url of ["/", "/index.html", "/api/day/2026-12-01", "/api/health", "/api/keys"]) {
      expect((await mcp.inject({ method: "GET", url, headers: { authorization: `Bearer ${key}` } })).statusCode, url).toBe(404);
    }
    expect((await post(mcp, "/api/log", { day: "2026-12-01", water_ml: 1 }, { authorization: `Bearer ${key}` })).statusCode).toBe(404);
  });

  it("GET and DELETE /mcp are not used (stateless): 405, Allow: POST", async () => {
    for (const method of ["GET", "DELETE"] as const) {
      const res = await mcp.inject({ method, url: "/mcp", headers: { authorization: `Bearer ${key}` } });
      expect(res.statusCode).toBe(405);
      expect(res.headers.allow).toBe("POST");
    }
  });

  it("no key, a malformed key, an unknown key: 401 with WWW-Authenticate", async () => {
    for (const headers of [{}, { "x-api-key": "nope" }, { "x-api-key": missingKey }] as Record<string, string>[]) {
      const res = await post(mcp, "/mcp", INIT, headers);
      expect(res.statusCode).toBe(401);
      expect(res.headers["www-authenticate"]).toMatch(/Bearer realm="ByteSize"/);
    }
  });

  it("a refusal goes in the app log with only the key's first 11 characters", async () => {
    await post(mcp, "/mcp", INIT, { "x-api-key": missingKey });
    await logsSettled();
    const lines = JSON.stringify(await t.db.select().from(appLog));
    expect(lines).toMatch(/Refused MCP request/);
    expect(lines).toContain(missingKey.slice(0, 11));
    expect(lines).not.toContain(missingKey);
  });

  it("an admin key whose owner is no longer an admin is refused", async () => {
    const admin = (await t.api("POST", "/api/keys", { name: "Admin", access: "admin" })).body.key;
    const { users } = await import("../src/db/schema.js");
    await t.db.update(users).set({ isAdmin: false });
    expect((await post(mcp, "/mcp", INIT, { "x-api-key": admin })).statusCode).toBe(401);
  });

  it("the key works as Bearer, X-API-Key and ?key=, for initialize, tools/list and tools/call", async () => {
    for (const [url, headers] of [
      ["/mcp", { authorization: `Bearer ${key}` }],
      ["/mcp", { "x-api-key": key }],
      [`/mcp?key=${key}`, {}],
    ] as const) {
      const init = await post(mcp, url, INIT, headers);
      expect(init.statusCode, url).toBe(200);
      expect(init.json().result.serverInfo.name).toBe("bytesize");
      const list = await post(mcp, url, rpc("tools/list"), headers);
      expect(list.statusCode).toBe(200);
      expect(Array.isArray(list.json().result.tools)).toBe(true);
      const call = await post(mcp, url, rpc("tools/call", { name: "get_app_info", arguments: {} }), headers);
      expect(call.statusCode).toBe(200);
      expect(call.json().result.isError ?? false).toBe(false);
    }
  });

  it("a notification (no id) is accepted with 202", async () => {
    const res = await post(mcp, "/mcp", { jsonrpc: "2.0", method: "notifications/initialized" }, { "x-api-key": key });
    expect(res.statusCode).toBe(202);
  });

  it("?key= never shows up in the request log", async () => {
    await post(mcp, `/mcp?key=${key}`, INIT);
    await post(mcp, `/mcp?key=${missingKey}`, INIT);
    const all = logs.join("\n");
    expect(all).toContain("/mcp?key=");
    expect(all).not.toContain(key);
    expect(all).not.toContain(missingKey);
  });
});

describe("wrong keys are limited per address, together with the REST API", () => {
  let t2: TestApp;
  let mcp2: FastifyInstance;
  beforeAll(async () => {
    t2 = await setupTestApp({ rateLimit: { max: 10, windowMs: 60_000 } });
    mcp2 = await buildMcpApp({ app: t2.app, db: t2.db });
  });
  afterAll(async () => (await mcp2.close(), await t2.close()));

  it("after 10 wrong keys (6 on the API, 4 here) the 11th gets 429", async () => {
    await t2.reset();
    for (let i = 0; i < 6; i++) {
      const r = await t2.app.inject({ method: "GET", url: "/api/day/2026-12-01", headers: { authorization: `Bearer ${missingKey}` } });
      expect(r.statusCode).toBe(401);
    }
    for (let i = 0; i < 4; i++) expect((await post(mcp2, "/mcp", INIT, { "x-api-key": missingKey })).statusCode).toBe(401);
    expect((await post(mcp2, "/mcp", INIT, { "x-api-key": missingKey })).statusCode).toBe(429);
  });

  it("a flood of wrong keys doesn't flood the app log: lines stop once the address is over the limit", async () => {
    await t2.reset();
    // its own address (the limiter remembers the test before)
    for (let i = 0; i < 40; i++) await mcp2.inject({ method: "POST", url: "/mcp", payload: INIT, remoteAddress: "10.9.9.9", headers: { ...HEADERS, "x-api-key": missingKey } });
    await logsSettled();
    const refused = (await t2.db.select().from(appLog)).filter((l) => /Refused MCP request/.test(l.event));
    expect(refused.length).toBeLessThanOrEqual(10);
    expect((await t2.db.select().from(appLog)).some((l) => /Too many wrong API keys/.test(l.event))).toBe(true);
  });
});

describe("redactUrl", () => {
  it("hides key= values and keeps the rest", () => {
    expect(redactUrl(`/mcp?key=${missingKey}&x=1`)).toBe("/mcp?key=[hidden]&x=1");
    expect(redactUrl("/mcp?a=1&KEY=abc")).toBe("/mcp?a=1&KEY=[hidden]");
    expect(redactUrl("/mcp")).toBe("/mcp");
  });
});
