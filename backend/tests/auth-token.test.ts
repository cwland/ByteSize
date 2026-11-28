import jwt from "jsonwebtoken";
import { describe, expect, it } from "vitest";
import { signToken, verifyToken } from "../src/lib/auth.js";

const SECRET = "a-test-secret-that-is-at-least-32-characters";

// Login tokens are only ever signed with HS256: a token signed any other way is refused,
// even with the right secret (the server names the one method it accepts).
describe("login token signing method", () => {
  it("accepts the server's own HS256 tokens", () => {
    expect(verifyToken(signToken(7, 2, SECRET, "sid-1"), SECRET)).toMatchObject({ userId: 7, tokenVersion: 2, sid: "sid-1" });
  });

  it.each(["HS384", "HS512"] as const)("refuses a token signed with %s, even with the right secret", (algorithm) => {
    const token = jwt.sign({ sub: "7", tv: 2, sid: "sid-1" }, SECRET, { algorithm, expiresIn: "30d" });
    expect(verifyToken(token, SECRET)).toBeNull();
  });

  it("refuses an unsigned token", () => {
    const token = jwt.sign({ sub: "7", tv: 2 }, "", { algorithm: "none" } as jwt.SignOptions);
    expect(verifyToken(token, SECRET)).toBeNull();
  });
});
