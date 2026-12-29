import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
// @ts-expect-error: a plain .mjs build script with no types
import { OUTPUT, render, TOKENS } from "../scripts/theme.mjs";

describe("theme", () => {
  it("matches the apps' asset catalog in light and dark", () => {
    expect(readFileSync(OUTPUT, "utf8")).toBe(render());
  });

  it("defines every Theme token the web may use", () => {
    const css = render() as string;
    // Light, dark by preference, and dark chosen in Settings.
    expect(css.match(/^\s+--[a-z0-9-]+: rgb\(/gm)?.length).toBe((TOKENS as string[]).length * 3);
    expect(css).toContain("--zone-7:");
    expect(css).toContain("--accent-fill:");
  });
});
