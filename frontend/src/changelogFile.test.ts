import { describe, expect, it } from "vitest";
import { CHANGELOG } from "./changelog";
import { changelogFile } from "./changelogFile";

describe("changelog.json", () => {
  it("is built next to the web app with every version, for the iPhone's Recent changes", () => {
    const files: Record<string, string> = {};
    const emit = changelogFile().generateBundle as unknown as (this: { emitFile: (f: { fileName: string; source: string }) => void }) => void;
    emit.call({ emitFile: (f) => (files[f.fileName] = f.source) });
    expect(JSON.parse(files["changelog.json"])).toEqual({ releases: CHANGELOG });
  });
});
