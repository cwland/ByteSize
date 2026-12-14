import { describe, expect, it } from "vitest";
import { mcpListen } from "../src/lib/mcpConfig.js";

// Whether the MCP port listens, and where: MCP_ENABLED turns it off, MCP_PORT picks the port (Docker keeps 4101)
describe("mcpListen", () => {
  it("is on, on 4101, by default", () => {
    expect(mcpListen({})).toEqual({ enabled: true, port: 4101 });
  });
  it.each(["false", "no", "0", "off", " FALSE "])("MCP_ENABLED=%s turns it off", (v) => {
    expect(mcpListen({ MCP_ENABLED: v }).enabled).toBe(false);
  });
  it("MCP_PORT picks the port", () => {
    expect(mcpListen({ MCP_PORT: "4200" })).toEqual({ enabled: true, port: 4200 });
  });
  it.each(["abc", "70000", "0", "41.5"])("MCP_PORT=%s stops start-up with a plain message", (v) => {
    expect(() => mcpListen({ MCP_PORT: v })).toThrow(/MCP_PORT/);
  });
});
