/// <reference types="node" /> // Node-only: reads/writes files (the app itself stays browser-only)
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { THEMES, darkColors } from "./themes";
import { renderSwiftTokens } from "../../scripts/gen-ios-theme";

// The iPhone app's colors are generated from themes.ts. If this fails, run:
//   cd frontend && npx tsx ../scripts/gen-ios-theme.ts
const swiftFile = resolve(process.cwd(), "../ios/ByteSizeKit/Sources/ByteSizeKit/Theme/ThemeTokens.swift") // tests run from frontend/;

describe("iOS theme tokens", () => {
  it("ThemeTokens.swift matches the web themes", () => {
    expect(readFileSync(swiftFile, "utf8")).toBe(renderSwiftTokens());
  });

  it("every theme has info (blue) and side-effect (purple) in light and dark", () => {
    for (const t of THEMES) for (const c of [t.colors, darkColors(t)]) for (const k of ["info", "side-effect"]) expect(c[k], `${t.id} ${k}`).toMatch(/^#[0-9a-f]{6}$/);
  });
});
