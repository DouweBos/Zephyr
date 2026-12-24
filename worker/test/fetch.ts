import { vi } from "vitest";

export interface Seen {
  method: string;
  url: string;
  headers: Headers;
  body: string;
}

type Reply = (req: Seen) => Response | Promise<Response>;

/** Routes outgoing fetches by `METHOD url-prefix`; anything unmatched fails the test loudly. */
export function mockFetch(routes: Record<string, Reply>) {
  const seen: Seen[] = [];
  const fn = vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
    const req = new Request(input as string, init);
    const s: Seen = { method: req.method, url: req.url, headers: req.headers, body: await req.text() };
    seen.push(s);
    const key = Object.keys(routes)
      .filter((k) => {
        const [m, prefix] = k.split(" ");
        return m === s.method && s.url.startsWith(prefix);
      })
      .sort((a, b) => b.length - a.length)[0];
    if (!key) throw new Error(`unmocked fetch ${s.method} ${s.url}`);
    return routes[key](s);
  });
  vi.stubGlobal("fetch", fn);
  return { seen, fn };
}

export const jsonReply = (body: unknown, status = 200) => () =>
  new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });
