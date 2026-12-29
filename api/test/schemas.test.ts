import { describe, expect, it } from "vitest";
import { HealthDay, PlanOpRequest, ProfileField } from "../src/index";

describe("api schemas", () => {
  it("accepts a well-formed op and rejects an unknown kind", () => {
    const ok = PlanOpRequest.safeParse({ opId: "a", baseRevision: 3, op: { kind: "move", sessionId: "s1", to: "2026-12-30" } });
    expect(ok.success).toBe(true);
    const bad = PlanOpRequest.safeParse({ opId: "a", baseRevision: 3, op: { kind: "teleport" } });
    expect(bad.success).toBe(false);
  });

  it("holds Health to daily summaries", () => {
    expect(HealthDay.safeParse({ date: "2026-12-29", hrvMs: 61, restingHr: 48, sleepS: 27000 }).success).toBe(true);
    expect(HealthDay.safeParse({ date: "29/12/2026", hrvMs: 61, restingHr: 48, sleepS: 27000 }).success).toBe(false);
  });

  it("stamps every profile field", () => {
    expect(ProfileField.safeParse({ value: 250 }).success).toBe(false);
  });
});
