import { generateKeyPairSync, verify } from "node:crypto";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { resetProviderTokenForTests } from "../src/push";
import { jsonReply, mockFetch } from "./fetch";
import { makeService } from "./helpers";

const { privateKey, publicKey } = generateKeyPairSync("ec", { namedCurve: "P-256" });
const P8 = privateKey.export({ format: "pem", type: "pkcs8" }).toString();
const SECRETS = { APNS_AUTH_KEY: P8, APNS_KEY_ID: "KEY123", APNS_TEAM_ID: "TEAM456" };
const TOKEN = "a1".repeat(32);
const PROD = "https://api.push.apple.com/3/device/";
const SANDBOX = "https://api.sandbox.push.apple.com/3/device/";
const state = { title: "Over-unders", phase: "riding", distanceM: 9400, elapsedSec: 600 };

beforeEach(() => resetProviderTokenForTests());
afterEach(() => vi.unstubAllGlobals());

describe("Live Activity push", () => {
  it("pushes the companion's state to a token the same rider registered, signed with the APNs key", async () => {
    const svc = makeService(SECRETS);
    const reg = await svc.call("POST", "/api/push/tokens", { token: svc.token(), body: { token: TOKEN, kind: "activity", environment: "production" } });
    expect(reg.status).toBe(200);
    const { seen } = mockFetch({ [`POST ${PROD}`]: () => new Response(null, { status: 200 }) });
    const res = await svc.call("POST", "/api/push/activity", {
      token: svc.token(),
      body: { token: TOKEN, event: "update", contentState: state, staleDate: 1_800_000_020, urgent: true },
    });
    expect(res.status).toBe(200);
    expect(res.json).toEqual({ delivered: true });
    const sent = seen[0];
    expect(sent.url).toBe(`${PROD}${TOKEN}`);
    expect(sent.headers.get("apns-push-type")).toBe("liveactivity");
    expect(sent.headers.get("apns-topic")).toBe("dev.houwert.zephyr.push-type.liveactivity");
    expect(sent.headers.get("apns-priority")).toBe("10");
    const aps = JSON.parse(sent.body).aps;
    expect(aps.event).toBe("update");
    expect(aps["content-state"]).toEqual(state);
    expect(aps["stale-date"]).toBe(1_800_000_020);
    // The provider token is an ES256 JWT from the team and key id, verifiable with the key's public half.
    const jwt = (sent.headers.get("authorization") ?? "").replace(/^bearer /, "");
    const [header, claims, signature] = jwt.split(".");
    expect(JSON.parse(Buffer.from(header, "base64url").toString())).toEqual({ alg: "ES256", kid: "KEY123" });
    expect(JSON.parse(Buffer.from(claims, "base64url").toString()).iss).toBe("TEAM456");
    const ok = verify("sha256", Buffer.from(`${header}.${claims}`), { key: publicKey, dsaEncoding: "ieee-p1363" }, Buffer.from(signature, "base64url"));
    expect(ok).toBe(true);
  });

  it("never pushes to another rider's token, and is off without the APNs secrets", async () => {
    const svc = makeService(SECRETS);
    await svc.call("POST", "/api/push/tokens", { token: svc.token("user_1"), body: { token: TOKEN, kind: "activity" } });
    const { seen } = mockFetch({});
    const res = await svc.call("POST", "/api/push/activity", {
      token: svc.token("user_2"),
      body: { token: TOKEN, event: "update", contentState: state },
    });
    expect(res.status).toBe(404);
    expect(seen).toHaveLength(0);
    const off = makeService();
    const unconfigured = await off.call("POST", "/api/push/activity", { token: off.token(), body: { token: TOKEN, event: "end", contentState: state } });
    expect(unconfigured.status).toBe(503);
  });

  it("falls back to the sandbox for a Debug build's token and forgets an ended activity's", async () => {
    const svc = makeService(SECRETS);
    await svc.call("POST", "/api/push/tokens", { token: svc.token(), body: { token: TOKEN, kind: "activity", environment: "production" } });
    mockFetch({
      [`POST ${PROD}`]: jsonReply({ reason: "BadDeviceToken" }, 400),
      [`POST ${SANDBOX}`]: () => new Response(null, { status: 200 }),
    });
    const body = { token: TOKEN, event: "end", contentState: state, dismissalDate: 1_800_000_600 };
    expect((await svc.call("POST", "/api/push/activity", { token: svc.token(), body })).status).toBe(200);
    const { seen } = mockFetch({ [`POST ${SANDBOX}`]: jsonReply({ reason: "Unregistered" }, 410) });
    const gone = await svc.call("POST", "/api/push/activity", { token: svc.token(), body });
    expect(gone.status).toBe(410);
    expect(JSON.parse(seen[0].body).aps["dismissal-date"]).toBe(1_800_000_600);
    expect((await svc.call("POST", "/api/push/activity", { token: svc.token(), body })).status).toBe(404);
  });
});

describe("alerts to the rider's phones", () => {
  it("sends a level or badge to each registered phone and drops one APNs says is gone", async () => {
    const svc = makeService(SECRETS);
    const other = "b2".repeat(32);
    await svc.call("POST", "/api/push/tokens", { token: svc.token(), body: { token: TOKEN, kind: "device" } });
    await svc.call("POST", "/api/push/tokens", { token: svc.token(), body: { token: other, kind: "device" } });
    const { seen } = mockFetch({
      [`POST ${PROD}${TOKEN}`]: () => new Response(null, { status: 200 }),
      [`POST ${PROD}${other}`]: jsonReply({ reason: "Unregistered" }, 410),
    });
    const res = await svc.call("POST", "/api/push/notify", { token: svc.token(), body: { title: "Level 7", body: "You reached level 7 on Harbour Loop." } });
    expect(res.json).toEqual({ delivered: 1, devices: 2 });
    expect(seen.map((s) => s.headers.get("apns-push-type"))).toEqual(["alert", "alert"]);
    expect(JSON.parse(seen[0].body).aps.alert).toEqual({ title: "Level 7", body: "You reached level 7 on Harbour Loop." });
    const again = await svc.call("POST", "/api/push/notify", { token: svc.token(), body: { title: "t", body: "b" } });
    expect(again.json.devices).toBe(1);
    // Another rider has no phones here.
    expect((await svc.call("POST", "/api/push/notify", { token: svc.token("user_2"), body: { title: "t", body: "b" } })).json.devices).toBe(0);
  });
});
