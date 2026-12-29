import { describe, expect, it } from "vitest";
import { capture, captureScreen, scrub, setTelemetryMode, setTransportForTests, startTelemetry } from "../src/app/lib/telemetry";

describe("telemetry", () => {
  it("sends only the heartbeat under Just count me, then the catalog once sharing, every event tagged zephyr and web", () => {
    const sent: { event: string; properties: Record<string, unknown> }[] = [];
    setTransportForTests((_url, body) => sent.push(JSON.parse(body)));
    startTelemetry();
    capture("action_performed", { action: "ease" });
    captureScreen("/sessions/:id");
    expect(sent.map((e) => e.event)).toEqual(["$pageview"]);
    setTelemetryMode("full");
    captureScreen("/sessions/:id");
    setTelemetryMode("presence");
    capture("action_performed", { action: "ease" });
    expect(sent.map((e) => e.event)).toEqual(["$pageview", "telemetry_enabled", "$screen", "telemetry_disabled"]);
    for (const e of sent) expect(e.properties).toMatchObject({ product: "zephyr", client: "web", $process_person_profile: false });
    expect(sent[2]!.properties.$screen_name).toBe("/sessions/:id");
  });

  it("scrubs emails and paths out of error messages", () => {
    expect(scrub("rider@example.com failed at /Users/x/file.ts and https://zephyr.houwert.dev/api")).toBe("<email> failed at <path> and <path>");
  });
});
