import { describe, expect, it } from "vitest";
import { catalog, ENGINE_VERSION } from "../src/index";

describe("engine", () => {
  it("ships the catalog the apps and backend read", () => {
    expect(catalog.workouts.length).toBeGreaterThan(0);
    expect(catalog.strengthSessions.length).toBeGreaterThan(0);
    expect(ENGINE_VERSION).toMatch(/^\d+\.\d+\.\d+$/);
  });
});
