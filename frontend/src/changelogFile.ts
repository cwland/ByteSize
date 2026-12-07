import type { Plugin } from "vite";
import { CHANGELOG } from "./changelog";

// The build also writes the change list as /changelog.json: the iPhone app's Profile › Recent changes reads it
export const changelogFile = (): Plugin => ({
  name: "changelog-file",
  generateBundle() {
    this.emitFile({ type: "asset", fileName: "changelog.json", source: JSON.stringify({ releases: CHANGELOG }) });
  },
});
