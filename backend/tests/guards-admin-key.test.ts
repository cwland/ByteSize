import { describe, expect, it } from "vitest";
import type { FastifyRequest } from "fastify";
import { requireAdmin } from "../src/lib/guards.js";
import { KEYS_CANT } from "../src/lib/apiKeys.js";

// The second lock: requireAdmin lets an admin *key* through only on the read-only admin views (KEY_ADMIN_ROUTES),
// so a slip in the key lists can never open a secret, backup or user-change route to a key.
const req = (url: string, method = "GET", keyId?: number) => ({ method, routeOptions: { url }, auth: { userId: 1, sessionId: keyId ? 0 : 9, isAdmin: true, keyId } }) as unknown as FastifyRequest;

describe("requireAdmin and admin keys", () => {
  it("an admin key passes on the admin views", () => {
    expect(requireAdmin(req("/api/admin/users", "GET", 5))).toBe(1);
    expect(requireAdmin(req("/api/admin/backups", "GET", 5))).toBe(1);
  });
  it.each([
    ["GET", "/api/settings/ai/:id/key"],
    ["GET", "/api/settings/email/password"],
    ["GET", "/api/admin/food-sources/:source/key"],
    ["GET", "/api/admin/backups/:name"],
    ["POST", "/api/admin/backups/restore"],
    ["PATCH", "/api/admin/users/:id"],
  ])("an admin key is refused on %s %s whatever the key lists say", (method, url) => {
    expect(() => requireAdmin(req(url, method, 5))).toThrow(KEYS_CANT);
  });
  it("a signed-in admin is not affected", () => {
    expect(requireAdmin(req("/api/settings/ai/:id/key"))).toBe(1);
  });
});
