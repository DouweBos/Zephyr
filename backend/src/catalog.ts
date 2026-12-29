import catalog from "../../engine/catalog/catalog.json";
import type { Ctx } from "./context";

/** The workout catalog: public, so signed-out riders can browse it, and cached by its content hash. */
const body = JSON.stringify(catalog);
let etag: Promise<string> | undefined;

function contentTag(): Promise<string> {
  etag ??= crypto.subtle.digest("SHA-256", new TextEncoder().encode(body)).then((hash) => {
    const hex = Array.from(new Uint8Array(hash).slice(0, 12), (b) => b.toString(16).padStart(2, "0")).join("");
    return `"${hex}"`;
  });
  return etag;
}

export async function getCatalog(ctx: Ctx): Promise<Response> {
  const tag = await contentTag();
  const headers = { etag: tag, "cache-control": "public, max-age=300" };
  if (ctx.request.headers.get("if-none-match") === tag) return new Response(null, { status: 304, headers });
  return new Response(body, { headers: { ...headers, "content-type": "application/json" } });
}
