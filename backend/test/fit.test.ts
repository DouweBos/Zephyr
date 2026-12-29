import { describe, expect, it } from "vitest";
import { MAX_FIT_BYTES } from "../src/fit";
import { makeService } from "./helpers";

describe("FIT storage", () => {
  it("puts and gets bytes under the user's key", async () => {
    const svc = makeService();
    const token = svc.token("user_1");
    const bytes = new Uint8Array([14, 16, 1, 2, 3, 4]);
    const put = await svc.call("PUT", "/api/fit/act-1", { token, raw: bytes });
    expect(put.status).toBe(200);
    expect(put.json).toEqual({ key: "users/user_1/fit/act-1.fit", uploads: {} });
    const get = await svc.call("GET", "/api/fit/act-1", { token });
    expect(get.status).toBe(200);
    expect(get.headers.get("content-type")).toBe("application/vnd.ant.fit");
    expect([...get.bytes]).toEqual([...bytes]);
    expect((await svc.call("GET", "/api/fit/act-1", { token: svc.token("someone_else") })).status).toBe(404);
  });

  it("404s a missing file and 413s an oversized one", async () => {
    const svc = makeService();
    const token = svc.token();
    expect((await svc.call("GET", "/api/fit/missing", { token })).json).toEqual({ error: "not_found" });
    const big = new Uint8Array(MAX_FIT_BYTES + 1);
    const res = await svc.call("PUT", "/api/fit/big", { token, raw: big });
    expect(res.status).toBe(413);
    expect(res.json).toEqual({ error: "too_large" });
  });

  it("rejects path-like ids", async () => {
    const svc = makeService();
    expect((await svc.call("PUT", "/api/fit/..%2Fx", { token: svc.token(), raw: new Uint8Array([1]) })).status).toBe(400);
  });
});
