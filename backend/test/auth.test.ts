import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { resetJwksCache, verifyClerkJwt } from "../src/auth";
import { HttpError } from "../src/http";
import { ISSUER, makeIssuer, makeService } from "./helpers";

const rejects = async (p: Promise<unknown>) => {
  const err = await p.then(() => null, (e) => e);
  expect(err).toBeInstanceOf(HttpError);
  expect((err as HttpError).code).toBe("unauthorized");
};

describe("Clerk JWT verification", () => {
  const issuer = makeIssuer("k1");
  const inline = JSON.stringify(issuer.jwks);
  const verify = (token: string, now?: number) => verifyClerkJwt(token, { issuer: ISSUER, inlineJwks: inline, now });

  it("accepts a valid token", async () => {
    await expect(verify(issuer.mint({ sub: "user_1" }))).resolves.toEqual({ sub: "user_1" });
  });

  it("rejects an expired token", async () => {
    const past = Math.floor(Date.now() / 1000) - 3600;
    await rejects(verify(issuer.mint({ sub: "a", iat: past, nbf: past, exp: past + 60 })));
  });

  it("rejects a wrong issuer", async () => {
    await rejects(verify(issuer.mint({ sub: "a", iss: "https://evil.example" })));
  });

  it("rejects a bad signature and an unknown key", async () => {
    const other = makeIssuer("k1");
    await rejects(verify(other.mint({ sub: "a" })));
    const token = issuer.mint({ sub: "a" });
    await rejects(verify(`${token.slice(0, -4)}AAAA`));
    await rejects(verify(issuer.mint({ sub: "a" }, "nope")));
  });

  it("rejects a missing sub and garbage", async () => {
    await rejects(verify(issuer.mint({ sub: "" })));
    await rejects(verify("not.a.jwt"));
  });
});

describe("JWKS fetch from the Clerk frontend API", () => {
  const issuer = makeIssuer("k1");
  beforeEach(() => resetJwksCache());
  afterEach(() => vi.unstubAllGlobals());

  it("fetches and caches `${issuer}/.well-known/jwks.json`", async () => {
    const fetchMock = vi.fn(async () => new Response(JSON.stringify(issuer.jwks)));
    vi.stubGlobal("fetch", fetchMock);
    await verifyClerkJwt(issuer.mint({ sub: "a" }), { issuer: ISSUER });
    await verifyClerkJwt(issuer.mint({ sub: "b" }), { issuer: ISSUER });
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(fetchMock.mock.calls[0]).toContain(`${ISSUER}/.well-known/jwks.json`);
  });
});

describe("authenticated routes", () => {
  it("401 without a token, upserts the user on first call", async () => {
    const svc = makeService();
    expect((await svc.call("GET", "/api/me")).status).toBe(401);
    expect((await svc.call("GET", "/api/me")).json).toEqual({ error: "unauthorized" });
    const me = await svc.call("GET", "/api/me", { token: svc.token("user_9") });
    expect(me.status).toBe(200);
    expect(me.json.userId).toBe("user_9");
    expect(typeof me.json.createdAt).toBe("number");
    const again = await svc.call("GET", "/api/me", { token: svc.token("user_9") });
    expect(again.json.createdAt).toBe(me.json.createdAt);
  });

  it("ignores the dev issuer when not on localhost", async () => {
    const svc = makeService();
    const { handleRequest } = await import("../src/router");
    vi.stubGlobal("fetch", vi.fn(async () => new Response("{}", { status: 500 })));
    const res = await handleRequest(
      new Request("https://zephyr.houwert.dev/api/me", { headers: { authorization: `Bearer ${svc.token()}` } }),
      svc.env,
      () => {},
    );
    vi.unstubAllGlobals();
    expect(res.status).toBe(401);
  });

  it("serves public config", async () => {
    const svc = makeService({ CLERK_PUBLISHABLE_KEY: "pk_test_abc" });
    const res = await svc.call("GET", "/api/config");
    expect(res.json.clerkPublishableKey).toBe("pk_test_abc");
    expect(res.json.providers.map((p: { id: string }) => p.id)).toEqual(["strava", "garmin", "zwift", "intervals"]);
    expect(res.json.providers[0]).toEqual({ id: "strava", name: "Strava", capabilities: ["activities", "webhooks", "uploads"], configured: true });
    const bare = await makeService({ STRAVA_CLIENT_ID: "" }).call("GET", "/api/config");
    expect(bare.json.providers[0].configured).toBe(false);
  });

  it("404s unknown routes", async () => {
    const svc = makeService();
    const res = await svc.call("GET", "/nope");
    expect(res.status).toBe(404);
    expect(res.json).toEqual({ error: "not_found" });
  });
});
