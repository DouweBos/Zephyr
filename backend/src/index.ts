import type { Env } from "./env";
import { handleRequest } from "./router";

export { RiderLock } from "./riderLock";

export default {
  fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    return handleRequest(request, env, (p) => ctx.waitUntil(p));
  },
} satisfies ExportedHandler<Env>;
