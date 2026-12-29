import { describe, expect, it } from "vitest";
import { isApi, serveSite } from "../src/site";
import { makeService } from "./helpers";

function assets(pages: Record<string, string>) {
  const seen: string[] = [];
  const fetcher = {
    seen,
    async fetch(input: Request | string) {
      const path = new URL(typeof input === "string" ? input : input.url).pathname;
      seen.push(path);
      const body = pages[path];
      return body === undefined ? new Response("missing", { status: 404 }) : new Response(body, { headers: { "content-type": "text/html" } });
    },
  };
  return fetcher;
}

describe("site", () => {
  it("leaves /api to the API and everything else to the site", () => {
    expect(isApi("/api/plan")).toBe(true);
    expect(isApi("/api")).toBe(true);
    expect(isApi("/app/plan")).toBe(false);
    expect(isApi("/apis")).toBe(false);
    expect(isApi("/")).toBe(false);
  });

  it("serves the landing page at / with the security headers, indexable", async () => {
    const env = { ...makeService().env, ASSETS: assets({ "/": "landing" }) as unknown as Fetcher };
    const res = await serveSite(new Request("https://zephyr.houwert.dev/"), env);
    expect(await res.text()).toBe("landing");
    expect(res.headers.get("x-frame-options")).toBe("DENY");
    expect(res.headers.get("content-security-policy")).toContain("script-src 'self' https://clerk.test.local");
    expect(res.headers.get("x-robots-tag")).toBeNull();
  });

  it("falls back to the app's page for a deep link under /app, kept out of search", async () => {
    const fetcher = assets({ "/app/": "app" });
    const env = { ...makeService().env, ASSETS: fetcher as unknown as Fetcher };
    const res = await serveSite(new Request("https://zephyr.houwert.dev/app/sessions/s1"), env);
    expect(await res.text()).toBe("app");
    expect(fetcher.seen).toEqual(["/app/sessions/s1", "/app/"]);
    expect(res.headers.get("x-robots-tag")).toBe("noindex");
  });

  it("caches hashed assets for good and pages never", async () => {
    const env = { ...makeService().env, ASSETS: assets({ "/assets/app-1.js": "js", "/": "landing" }) as unknown as Fetcher };
    expect((await serveSite(new Request("https://zephyr.houwert.dev/assets/app-1.js"), env)).headers.get("cache-control")).toContain("immutable");
    expect((await serveSite(new Request("https://zephyr.houwert.dev/"), env)).headers.get("cache-control")).toBe("no-cache");
  });

  it("doesn't fall back outside /app", async () => {
    const env = { ...makeService().env, ASSETS: assets({ "/app/": "app" }) as unknown as Fetcher };
    expect((await serveSite(new Request("https://zephyr.houwert.dev/nowhere"), env)).status).toBe(404);
  });
});
