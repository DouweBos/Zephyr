import { describe, expect, it } from "vitest";
import { matchRoute } from "../src/app/routes";

describe("routes", () => {
  it("matches app paths to patterns, never keeping an id", () => {
    expect(matchRoute("/app/today")).toBe("/today");
    expect(matchRoute("/app/sessions/abc123")).toBe("/sessions/:id");
    expect(matchRoute("/app/library/new")).toBe("/library/new");
    expect(matchRoute("/app/library/threshold-2x20")).toBe("/library/:workoutId");
    expect(matchRoute("/app/nowhere")).toBeNull();
  });
});
