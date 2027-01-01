import { CalendarEvent, EventDayAnswer, EventSignupAnswer, KudosAnswer, Lobby, WorldClimbs, WorldEvents, WorldRoutes } from "@zephyr/api";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeService } from "./helpers";

// A Friday morning in Amsterdam, 08:30 local.
const NOW = new Date("2027-01-08T07:30:00Z");
const ONBOARDING = { profile: { name: "Sam", focus: "allRound", weeklyHours: 8 }, timeZone: "Europe/Amsterdam", trainingArea: { latitude: 52.37, longitude: 4.9 } };

describe("zephyr ride's world", () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(NOW);
  });
  afterEach(() => vi.useRealTimers());

  it("serves the level's routes to anyone, cached by content", async () => {
    const svc = makeService();
    const res = await svc.call("GET", "/api/world/routes");
    expect(res.status).toBe(200);
    const { routes } = WorldRoutes.parse(res.json);
    expect(routes.length).toBeGreaterThan(30);
    const alpe = routes.find((r) => r.id === "alpe-dhuez")!;
    expect(alpe).toMatchObject({ style: "classic", isClassicClimb: true });
    expect(alpe.summitM).toBeGreaterThan(10_000);
    const tag = res.headers.get("etag")!;
    expect((await svc.call("GET", "/api/world/routes", { headers: { "if-none-match": tag } })).status).toBe(304);
  });

  it("lists Summit Isle's climbs to anyone in the gates' order, each with its classic route", async () => {
    const svc = makeService();
    const res = await svc.call("GET", "/api/world/climbs");
    expect(res.status).toBe(200);
    const { climbs } = WorldClimbs.parse(res.json);
    expect(climbs.map((c) => c.segmentID)).toEqual(["ventoux-bedoin", "alpe-dhuez", "stelvio-prato", "koppenberg"]);
    const routes = WorldRoutes.parse((await svc.call("GET", "/api/world/routes")).json).routes;
    expect(climbs.every((c) => routes.some((r) => r.id === c.routeID && r.isClassicClimb))).toBe(true);
    expect(climbs[1]).toMatchObject({ name: "Alpe d'Huez", country: "France" });
    const tag = res.headers.get("etag")!;
    expect((await svc.call("GET", "/api/world/climbs", { headers: { "if-none-match": tag } })).status).toBe(304);
  });

  it("lays out the day's events for anyone, the same in every call", async () => {
    const svc = makeService();
    const res = await svc.call("GET", "/api/world/events?day=2027-01-08&tz=Europe/Amsterdam");
    expect(res.status).toBe(200);
    const answer = WorldEvents.parse(res.json);
    expect(answer.day).toBe("2027-01-08");
    expect(answer.events).toHaveLength(36);
    expect(answer.events[0]).toMatchObject({ id: "2027-01-08-0600", start: "2027-01-08T05:00:00Z", penOpens: "2027-01-08T04:50:00Z" });
    const race = answer.events.find((e) => e.kind === "race")!;
    expect(race.closes).toBe(race.start);
    expect((await svc.call("GET", "/api/world/events?day=2027-01-08&tz=Europe/Amsterdam")).json).toEqual(res.json);
    // Each event's field is people from the lobby's roster, as many as are signed up.
    expect(answer.events.every((e) => e.field.length === e.fieldSize && new Set(e.field.map((r) => r.id)).size === e.fieldSize)).toBe(true);
    expect((await svc.call("GET", "/api/world/events?day=tomorrow")).status).toBe(400);
  });

  it("fits the day to the rider's plan, signs them up and says so", async () => {
    const svc = makeService();
    const token = svc.token("rider");
    expect((await svc.call("POST", "/api/onboarding", { token, body: ONBOARDING })).status).toBe(200);
    expect((await svc.call("GET", "/api/events")).status).toBe(401);
    const day = EventDayAnswer.parse((await svc.call("GET", "/api/events", { token })).json);
    expect(day.day).toBe("2027-01-08");
    expect(day.fits.map((f) => f.eventID)).toEqual(day.events.map((e) => e.id));
    expect(day.category).toBeDefined();
    expect(day.signedUp).toEqual([]);

    const open = day.events.find((e) => Date.parse(e.penOpens) > NOW.getTime())!;
    const signup = await svc.call("POST", `/api/events/${open.id}/signup`, { token });
    expect(signup.status).toBe(200);
    const answer = EventSignupAnswer.parse(signup.json);
    expect(CalendarEvent.parse(answer.event).id).toBe(open.id);
    expect(answer.fieldSeed).toBe(Math.floor((Date.parse(open.start) - Date.UTC(2001, 0, 1)) / 86_400_000));
    expect(EventDayAnswer.parse((await svc.call("GET", "/api/events", { token })).json).signedUp).toEqual([open.id]);

    const closed = day.events.find((e) => Date.parse(e.closes) <= NOW.getTime())!;
    expect((await svc.call("POST", `/api/events/${closed.id}/signup`, { token })).status).toBe(409);
    expect((await svc.call("POST", "/api/events/nope/signup", { token })).status).toBe(404);
  });
});

describe("Aeolia's lobby", () => {
  it("is public, the same for everyone at the same moment, and briefly cached", async () => {
    const svc = makeService();
    const a = await svc.call("GET", "/api/world/lobby");
    expect(a.status).toBe(200);
    expect(a.headers.get("cache-control")).toBe("public, max-age=30");
    const lobby = Lobby.parse(a.json);
    expect(lobby.pacers.map((p) => p.wattsPerKg)).toEqual([1.5, 2.2, 2.8, 3.3, 3.8, 4.3]);
    expect(lobby.riding).toBe(6 + lobby.riders.length);
    const b = Lobby.parse((await svc.call("GET", "/api/world/lobby")).json);
    if (b.at === lobby.at) expect(b).toEqual(lobby);
  });

  it("takes a thumbs-up from a signed-in rider and now and then gives one back", async () => {
    const svc = makeService();
    const lobby = Lobby.parse((await svc.call("GET", "/api/world/lobby")).json);
    expect((await svc.call("POST", "/api/world/kudos", { body: { to: lobby.riders[0]!.id } })).status).toBe(401);
    const answers = [];
    for (const r of lobby.riders.slice(0, 30)) {
      const res = await svc.call("POST", "/api/world/kudos", { token: svc.token(), body: { to: r.id } });
      expect(res.status).toBe(200);
      answers.push(KudosAnswer.parse(res.json));
    }
    const back = answers.filter((a) => a.back !== null);
    expect(back.length).toBeGreaterThan(0);
    expect(back.length).toBeLessThan(answers.length);
    expect(back.every((a) => a.back!.inSeconds >= 4 && a.back!.inSeconds <= 40)).toBe(true);
    const nobody = await svc.call("POST", "/api/world/kudos", { token: svc.token(), body: { to: 1 } });
    expect(KudosAnswer.parse(nobody.json).back).toBeNull();
    expect((await svc.call("POST", "/api/world/kudos", { token: svc.token(), body: { to: "x" } })).status).toBe(400);
  });
});
