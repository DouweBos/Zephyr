import type { Env } from "./env";
import { handleRequest } from "./router";
import { isApi, serveSite } from "./site";

export { RiderLock } from "./riderLock";

export default {
  fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    if (!isApi(new URL(request.url).pathname)) return serveSite(request, env);
    return handleRequest(request, env, (p) => ctx.waitUntil(p));
  },
} satisfies ExportedHandler<Env>;
