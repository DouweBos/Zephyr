import { describe, expect, it } from "vitest";
import { rawDb } from "./d1";
import { makeService } from "./helpers";

describe("planning api", () => {
  it("needs a signed-in rider", async () => {
    const svc = makeService();
    expect((await svc.call("GET", "/api/plan")).status).toBe(401);
  });

  it("answers an empty plan at revision 0 for a new rider, with an etag", async () => {
    const svc = makeService();
    const token = svc.token();
    const res = await svc.call("GET", "/api/plan?from=2026-12-28&to=2027-01-24", { token });
    expect(res.status).toBe(200);
    expect(res.json).toEqual({ revision: 0, engineVersion: null, plan: null, weeks: [], sessions: [], actions: {} });
    const again = await svc.call("GET", "/api/plan?from=2026-12-28&to=2027-01-24", {
      token,
      headers: { "if-none-match": res.headers.get("etag")! },
    });
    expect(again.status).toBe(304);
  });

  it("serves the latest revision's sessions in the range asked", async () => {
    const svc = makeService();
    const token = svc.token("rider");
    await svc.call("GET", "/api/me", { token });
    const db = rawDb(svc.env.DB);
    db.prepare("INSERT INTO plan_revisions VALUES ('rider', 1, '0.0.0', 'onboarding', 1, NULL)").run();
    db.prepare("INSERT INTO plan_sessions VALUES ('rider', 's1', '2026-12-30', 1, '{\"kind\":\"ride\"}')").run();
    db.prepare("INSERT INTO plan_sessions VALUES ('rider', 's2', '2027-02-01', 1, '{\"kind\":\"rest\"}')").run();
    const res = await svc.call("GET", "/api/plan?from=2026-12-28&to=2027-01-24", { token });
    expect(res.json.revision).toBe(1);
    expect(res.json.engineVersion).toBe("0.0.0");
    expect(res.json.sessions).toEqual([{ id: "s1", date: "2026-12-30", session: { kind: "ride" } }]);
  });

  it("keeps the newer write of each profile field", async () => {
    const svc = makeService();
    const token = svc.token();
    await svc.call("PATCH", "/api/profile", { token, body: { fields: { ftp: { value: 250, updatedAt: 20 }, focus: { value: "climbing", updatedAt: 20 } } } });
    const res = await svc.call("PATCH", "/api/profile", { token, body: { fields: { ftp: { value: 240, updatedAt: 10 }, focus: { value: "sprint", updatedAt: 30 } } } });
    expect(res.json.fields).toEqual({ ftp: { value: 250, updatedAt: 20 }, focus: { value: "sprint", updatedAt: 30 } });
  });

  it("takes only daily Health summaries, never raw samples", async () => {
    const svc = makeService();
    const token = svc.token();
    const day = { date: "2026-12-29", hrvMs: 61, restingHr: 48, sleepS: 27000 };
    expect((await svc.call("PUT", "/api/health/days", { token, body: { days: [day] } })).json).toEqual({ accepted: 1 });
    const raw = await svc.call("PUT", "/api/health/days", { token, body: { days: [{ ...day, samples: [{ t: 1, hrv: 60 }] }] } });
    expect(raw.status).toBe(400);
  });

  it("forgets every Health summary when the rider turns Health off", async () => {
    const svc = makeService();
    const token = svc.token();
    const day = { date: "2026-12-29", hrvMs: 61, restingHr: 48, sleepS: 27000 };
    await svc.call("PUT", "/api/health/days", { token, body: { days: [day] } });
    expect((await svc.call("DELETE", "/api/health/days", { token })).json).toEqual({ ok: true });
    const { results } = await svc.env.DB.prepare("SELECT day FROM health_days").all();
    expect(results).toEqual([]);
  });

  it("lists what changed after a cursor, per rider", async () => {
    const svc = makeService();
    const a = svc.token("a");
    await svc.call("POST", "/api/checkins", { token: a, body: { date: "2026-12-29", answers: { feeling: 3 } } });
    await svc.call("PATCH", "/api/profile", { token: a, body: { fields: { ftp: { value: 250, updatedAt: 1 } } } });
    await svc.call("POST", "/api/checkins", { token: svc.token("b"), body: { date: "2026-12-29", answers: {} } });
    const all = await svc.call("GET", "/api/changes?since=0", { token: a });
    expect(all.json.changes.map((c: { kind: string }) => c.kind)).toEqual(["checkin", "profile"]);
    const later = await svc.call("GET", `/api/changes?since=${all.json.changes[0].seq}`, { token: a });
    expect(later.json.changes.map((c: { kind: string }) => c.kind)).toEqual(["profile"]);
    expect(later.json.cursor).toBe(all.json.cursor);
    expect((await svc.call("GET", "/api/changes", { token: a })).json).toEqual({ changes: [], cursor: all.json.cursor });
    expect((await svc.call("GET", "/api/changes", { token: svc.token("c") })).json).toEqual({ changes: [], cursor: 0 });
  });
});
