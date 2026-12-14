import type { FastifyInstance } from "fastify";
import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import type { KeyAccess } from "../lib/apiKeys.js";
import { APP_VERSION } from "../lib/version.js";

// The MCP server for one API key (filled in by the tools step)
export interface McpKey {
  value: string; // the key itself, passed on to the REST routes
  access: KeyAccess;
  userId: number;
  isAdmin: boolean;
}

export function buildMcpServer(app: FastifyInstance, key: McpKey): McpServer {
  const server = new McpServer({ name: "bytesize", version: APP_VERSION });
  server.registerTool("get_app_info", { description: "App info" }, async () => {
    const res = await app.inject({ method: "GET", url: "/api/app-info", headers: { authorization: `Bearer ${key.value}` } });
    return { content: [{ type: "text" as const, text: res.body }], isError: res.statusCode >= 400 };
  });
  return server;
}
