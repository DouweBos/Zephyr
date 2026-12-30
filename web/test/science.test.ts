import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
// @ts-expect-error: a plain .mjs build script with no types
import { OUTPUT, parseSource, render } from "../scripts/evidence.mjs";
import {
  shortAuthors,
  zephyrScience,
  zephyrScienceTopics,
} from "../src/landing/evidence";

describe("zephyr science", () => {
  it("references the engine specs' Evidence as they stand", () => {
    expect(readFileSync(OUTPUT, "utf8")).toBe(render());
  });

  it("parses an Evidence line into its parts", () => {
    expect(
      parseSource(
        "- [E1] Seiler S, Jøranson K, Olesen BV (2013). Adaptations to aerobic interval training. Scand J Med Sci Sports. doi:10.1111/j.1600-0838.2011.01351.x. Supports: 4x8 beats 4x4. Grade: moderate",
      ),
    ).toEqual({
      id: "E1",
      authors: "Seiler S, Jøranson K, Olesen BV",
      year: 2013,
      title: "Adaptations to aerobic interval training",
      venue: "Scand J Med Sci Sports",
      doi: "10.1111/j.1600-0838.2011.01351.x",
      url: "https://doi.org/10.1111/j.1600-0838.2011.01351.x",
      supports: "4x8 beats 4x4.",
      grade: "moderate",
    });
  });

  it("cites only sources Zephyr's engine specs list", () => {
    expect(zephyrScience.missing).toEqual([]);
  });

  it("highlights cite only works the topics cite", () => {
    expect(zephyrScience.uncitedInTopics).toEqual([]);
  });

  it("shortens author lists", () => {
    expect(shortAuthors("Seiler S, Jøranson K, Olesen BV")).toBe(
      "Seiler et al.",
    );
    expect(shortAuthors("Jones AM, Vanhatalo A")).toBe("Jones and Vanhatalo");
    expect(shortAuthors("Sunde A et al.")).toBe("Sunde et al.");
    expect(shortAuthors("American College of Sports Medicine")).toBe(
      "American College of Sports Medicine",
    );
  });

  it("numbers each work once, in order of first citation", () => {
    const numbers = zephyrScience.references.map((r) => r.number);
    expect(numbers).toEqual(numbers.map((_, i) => i + 1));
    const dois = zephyrScience.references
      .map((r) => r.doi?.toLowerCase())
      .filter(Boolean);
    expect(new Set(dois).size).toBe(dois.length);
  });

  it("leaves no citation token unresolved in the text", () => {
    for (const topic of zephyrScience.topics) {
      for (const p of topic.paragraphs) {
        for (const s of p) {
          if ("text" in s) expect(s.text).not.toMatch(/\{[a-z-]+:E\d/);
        }
      }
    }
    expect(zephyrScience.topics).toHaveLength(zephyrScienceTopics.length);
  });
});
