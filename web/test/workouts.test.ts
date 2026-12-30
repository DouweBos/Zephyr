import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

const SRC = join(__dirname, "../src");

function sources(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    return statSync(path).isDirectory() ? sources(path) : /\.tsx?$/.test(name) ? [path] : [];
  });
}

describe("workouts in the browser", () => {
  it("come expanded from the backend: nothing imports the engine's library or delivery code", () => {
    for (const file of sources(SRC)) {
      const text = readFileSync(file, "utf8");
      expect(text, file).not.toMatch(/@zephyr\/engine\/src\/(library|delivery)\//);
      expect(text, file).not.toMatch(/from "@zephyr\/engine"/);
    }
  });
});
