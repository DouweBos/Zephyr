import { describe, expect, it } from "vitest";
import { makeService } from "./helpers";

const island = (id: string, name: string) => new TextEncoder().encode(JSON.stringify({ id, name, road: { x: [0, 10], y: [0, 0] } }));

describe("imported routes shared between Macs", () => {
  it("keeps an island in the rider's account and lists it to their other Macs", async () => {
    const svc = makeService();
    const token = svc.token();
    const put = await svc.call("PUT", "/api/routes/gpx-abc?updatedAt=1000", { token, raw: island("gpx-abc", "Huy loop") });
    expect(put.json).toEqual({ accepted: true });
    expect(svc.r2.objects.has("users/user_1/routes/gpx-abc.json")).toBe(true);
    const list = await svc.call("GET", "/api/routes", { token: svc.token() });
    expect(list.json.routes).toEqual([{ id: "gpx-abc", name: "Huy loop", updatedAt: 1000, deleted: false }]);
    const got = await svc.call("GET", "/api/routes/gpx-abc", { token: svc.token() });
    expect(got.status).toBe(200);
    expect(JSON.parse(new TextDecoder().decode(got.bytes)).name).toBe("Huy loop");
    // Another rider sees none of it.
    expect((await svc.call("GET", "/api/routes", { token: svc.token("user_2") })).json.routes).toEqual([]);
    expect((await svc.call("GET", "/api/routes/gpx-abc", { token: svc.token("user_2") })).status).toBe(404);
  });

  it("takes the latest write and leaves a tombstone on delete", async () => {
    const svc = makeService();
    await svc.call("PUT", "/api/routes/gpx-abc?updatedAt=2000", { token: svc.token(), raw: island("gpx-abc", "Renamed") });
    const stale = await svc.call("PUT", "/api/routes/gpx-abc?updatedAt=1000", { token: svc.token(), raw: island("gpx-abc", "Old") });
    expect(stale.json).toEqual({ accepted: false });
    expect((await svc.call("DELETE", "/api/routes/gpx-abc?updatedAt=1500", { token: svc.token() })).json).toEqual({ accepted: false });
    expect((await svc.call("DELETE", "/api/routes/gpx-abc?updatedAt=3000", { token: svc.token() })).json).toEqual({ accepted: true });
    expect(svc.r2.objects.size).toBe(0);
    const list = await svc.call("GET", "/api/routes", { token: svc.token() });
    expect(list.json.routes).toEqual([{ id: "gpx-abc", name: "Renamed", updatedAt: 3000, deleted: true }]);
    expect((await svc.call("GET", "/api/routes/gpx-abc", { token: svc.token() })).status).toBe(404);
    // Built again later, it comes back.
    await svc.call("PUT", "/api/routes/gpx-abc?updatedAt=4000", { token: svc.token(), raw: island("gpx-abc", "Back") });
    expect((await svc.call("GET", "/api/routes", { token: svc.token() })).json.routes[0]).toMatchObject({ name: "Back", deleted: false });
  });

  it("refuses files that aren't the route they claim to be, bad ids and missing stamps", async () => {
    const svc = makeService();
    const token = svc.token();
    expect((await svc.call("PUT", "/api/routes/gpx-abc?updatedAt=1", { token, raw: island("gpx-other", "X") })).status).toBe(400);
    expect((await svc.call("PUT", "/api/routes/gpx-abc?updatedAt=1", { token, raw: "not json" })).status).toBe(400);
    expect((await svc.call("PUT", "/api/routes/..%2Fx?updatedAt=1", { token, raw: island("../x", "X") })).status).toBe(400);
    expect((await svc.call("PUT", "/api/routes/gpx-abc", { token, raw: island("gpx-abc", "X") })).status).toBe(400);
    expect((await svc.call("GET", "/api/routes")).status).toBe(401);
  });
});
