import { describe, expect, it } from "vitest";
import { allowedSignedOut, matchRoute, parseRoute } from "../src/app/lib/routes";

describe("routes", () => {
  it("matches app paths to patterns, never keeping an id", () => {
    expect(matchRoute("/app/today")).toBe("/today");
    expect(matchRoute("/app/sessions/abc123")).toBe("/sessions/:id");
    expect(matchRoute("/app/library/new")).toBe("/library/new");
    expect(matchRoute("/app/library/threshold-2x20")).toBe("/library/:workoutId");
    expect(matchRoute("/app/library/strength/str-foundation-a")).toBe("/library/strength/:sessionId");
    expect(matchRoute("/app/library/exercises/squat")).toBe("/library/exercises/:exerciseId");
    expect(matchRoute("/app/nowhere")).toBeNull();
  });

  it("reads params and the query from a deep link, trailing slash or not", () => {
    const r = parseRoute("/app/library/yours/custom-1/", "?from=plan");
    expect(r.pattern).toBe("/library/yours/:id");
    expect(r.params).toEqual({ id: "custom-1" });
    expect(r.query.get("from")).toBe("plan");
    expect(parseRoute("/app").path).toBe("/");
  });

  it("opens only Sample plans, the library and sign-in signed out", () => {
    expect(allowedSignedOut("/sample-plans/:id")).toBe(true);
    expect(allowedSignedOut("/library/:workoutId")).toBe(true);
    expect(allowedSignedOut("/library/strength/:sessionId")).toBe(true);
    expect(allowedSignedOut("/library/exercises/:exerciseId")).toBe(true);
    expect(allowedSignedOut("/library/new")).toBe(false);
    expect(allowedSignedOut("/today")).toBe(false);
    expect(allowedSignedOut(null)).toBe(false);
  });
});
