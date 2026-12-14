import Fastify, { type FastifyInstance, type FastifyReply, type FastifyRequest } from "fastify";
import { eq } from "drizzle-orm";
import { StreamableHTTPServerTransport } from "@modelcontextprotocol/sdk/server/streamableHttp.js";
import type { Db } from "../db/index.js";
import { apiKeys, users } from "../db/schema.js";
import { hashApiKey } from "../lib/auth.js";
import { KEY_SHAPE, PREFIX_LENGTH, sameHash } from "../lib/apiKeys.js";
import { logEvent } from "../lib/appLog.js";
import { redactUrl } from "../lib/redact.js";
import { APP_VERSION } from "../lib/version.js";
import { buildMcpServer, type McpKey } from "./tools.js";

// The MCP port (README: MCP server for AI assistants): only POST /mcp and GET /health. Nothing else is served
// here, so this one port can be published to the internet without the web app or the rest of the API.
// Each tool runs a REST route of the main app with the caller's key, so the key's level decides everything.

interface Options {
  app: FastifyInstance; // the main app: tools call its routes, and its wrong-key limiter is shared
  db: Db;
  logger?: boolean | Record<string, unknown>;
}

const NEEDS_KEY = "An API key is needed: Authorization: Bearer bs_…, X-API-Key: bs_…, or ?key=bs_… in the address";

/** The key as sent: X-API-Key, else Authorization: Bearer, else ?key= (for clients that only take an address). */
function keyFrom(req: FastifyRequest): string | null {
  const x = req.headers["x-api-key"];
  if (typeof x === "string" && x.trim()) return x.trim();
  const auth = req.headers.authorization;
  if (auth?.startsWith("Bearer ")) return auth.slice(7).trim() || null;
  const q = (req.query as Record<string, unknown>).key;
  return typeof q === "string" && q.trim() ? q.trim() : null;
}

const rpcError = (reply: FastifyReply, status: number, message: string) => reply.status(status).send({ jsonrpc: "2.0", error: { code: -32001, message }, id: null });

export async function buildMcpApp({ app, db, logger = false }: Options): Promise<FastifyInstance> {
  const log = logger
    ? { ...(typeof logger === "object" ? logger : {}), serializers: { req: (req: { method: string; url: string; ip?: string }) => ({ method: req.method, url: redactUrl(req.url), remoteAddress: req.ip }) } }
    : false;
  const mcp = Fastify({ logger: log, trustProxy: process.env.TRUST_PROXY || "loopback" });

  mcp.get("/health", async () => ({ ok: true, version: APP_VERSION }));

  // The caller's key, or why not. Refusals count as wrong keys (shared with the REST API) and go in the app log
  // with only the key's first characters (the same ones Settings › API keys shows).
  async function checkKey(req: FastifyRequest): Promise<McpKey | { status: 401 | 429; message: string }> {
    const value = keyFrom(req);
    if (!value) return { status: 401, message: NEEDS_KEY };
    let found: { userId: number; name: string; access: McpKey["access"]; isAdmin: boolean } | null = null;
    let why = "unknown API key";
    if (KEY_SHAPE.test(value)) {
      const hash = hashApiKey(value);
      const [row] = await db
        .select({ keyHash: apiKeys.keyHash, userId: apiKeys.userId, name: apiKeys.name, access: apiKeys.access, disabled: users.disabled, isAdmin: users.isAdmin })
        .from(apiKeys)
        .innerJoin(users, eq(users.id, apiKeys.userId))
        .where(eq(apiKeys.keyHash, hash));
      if (row && sameHash(row.keyHash, hash)) {
        if (row.disabled) why = `API key "${row.name}" (its owner is turned off)`;
        else if (row.access === "admin" && !row.isAdmin) why = `admin API key "${row.name}" (its owner is no longer an admin)`;
        else return { value, access: row.access, userId: row.userId, isAdmin: row.access === "admin" };
        found = { userId: row.userId, name: row.name, access: row.access, isAdmin: row.isAdmin };
      }
    }
    // The limit first: once an address is over it, one warning (as for the API) and no line per try, so a flood
    // from the internet can't fill the app log
    const r = app.wrongKeys?.failed(req.ip, app.now().getTime());
    if (r?.over) {
      if (r.justOver) await logEvent(db, { category: "auth", level: "warning", source: "MCP server", event: "Too many wrong API keys from one address", detail: `${req.ip}: wrong keys answered 429 for a while (valid keys still work)` });
      return { status: 429, message: `Too many tries. Wait ${Math.ceil(r.waitMs / 1000)} seconds and try again.` };
    }
    await logEvent(db, { category: "api", level: "warning", source: req.ip, event: `Refused MCP request: ${why}`, detail: `The key started with ${value.slice(0, PREFIX_LENGTH)}…`, userId: found?.userId ?? null });
    return { status: 401, message: NEEDS_KEY };
  }

  mcp.post("/mcp", async (req, reply) => {
    const key = await checkKey(req);
    if ("status" in key) {
      if (key.status === 401) reply.header("www-authenticate", 'Bearer realm="ByteSize"');
      return rpcError(reply, key.status, key.message);
    }
    // Stateless: a fresh server and transport for each request
    const server = buildMcpServer(app, key);
    const transport = new StreamableHTTPServerTransport({ sessionIdGenerator: undefined, enableJsonResponse: true });
    reply.raw.on("close", () => {
      void transport.close();
      void server.close();
    });
    await server.connect(transport);
    reply.hijack();
    await transport.handleRequest(req.raw, reply.raw, req.body);
  });

  const notUsed = async (_req: FastifyRequest, reply: FastifyReply) => reply.status(405).header("allow", "POST").send({ jsonrpc: "2.0", error: { code: -32000, message: "Method not allowed: this server is stateless, use POST" }, id: null });
  mcp.get("/mcp", notUsed);
  mcp.delete("/mcp", notUsed);

  mcp.setNotFoundHandler((_req, reply) => reply.status(404).send({ error: "Not found" }));
  await mcp.ready();
  return mcp;
}
