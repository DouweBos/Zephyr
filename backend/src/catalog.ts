import { bundledLibrary, servedCatalog } from "@zephyr/engine";
import type { Ctx } from "./context";

/** The workout catalog with every workout expanded: public, so signed-out riders can browse it, and cached by its content hash. */
let served: Promise<{ body: string; etag: string }> | undefined;

function catalogBody(): Promise<{ body: string; etag: string }> {
  served ??= (async () => {
    const body = JSON.stringify(servedCatalog(bundledLibrary()));
    const hash = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(body));
    const hex = Array.from(new Uint8Array(hash).slice(0, 12), (b) => b.toString(16).padStart(2, "0")).join("");
    return { body, etag: `"${hex}"` };
  })();
  return served;
}

export async function getCatalog(ctx: Ctx): Promise<Response> {
  const { body, etag } = await catalogBody();
  const headers = { etag, "cache-control": "public, max-age=300" };
  if (ctx.request.headers.get("if-none-match") === etag) return new Response(null, { status: 304, headers });
  return new Response(body, { headers: { ...headers, "content-type": "application/json" } });
}
