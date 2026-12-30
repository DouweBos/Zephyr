// Import rides on the web (.fit, .gpx, .tcx), the training area by place name, and an activity's zones.
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { putTokens } from "../src/providers/tokens";
import { readRideFile } from "../src/rideFiles";
import { jsonReply, mockFetch } from "./fetch";
import { makeService, type Service } from "./helpers";

const NOW = new Date("2027-01-08T07:30:00Z");
const golden = JSON.parse(readFileSync(resolve(import.meta.dirname, "../../engine/test/golden/fit/activities.json"), "utf8"));
const recordedCase = golden.cases.find((c: { name: string }) => c.name === "full ride with laps");
const fitBytes = new Uint8Array(Buffer.from(recordedCase.input.base64, "base64"));

async function onboarded(svc: Service) {
  const token = svc.token();
  const body = { profile: { name: "Sam", focus: "allRound", weeklyHours: 8, ftpOverride: 250, maxHeartRate: 190 }, timeZone: "Europe/Amsterdam" };
  await svc.call("POST", "/api/onboarding", { token, body });
  return token;
}

/** Twenty minutes yesterday, a point every 2 s with heart rate, cadence and power in Garmin's extensions. */
function gpx(): string {
  const points = Array.from({ length: 600 }, (_, i) => {
    const t = new Date(Date.parse("2027-01-07T16:00:00Z") + i * 2000).toISOString();
    return `<trkpt lat="${(52 + i * 1e-4).toFixed(5)}" lon="5.10000"><ele>${(i / 10).toFixed(1)}</ele><time>${t}</time>` +
      `<extensions><power>200</power><gpxtpx:TrackPointExtension><gpxtpx:hr>140</gpxtpx:hr><gpxtpx:cad>88</gpxtpx:cad></gpxtpx:TrackPointExtension></extensions></trkpt>`;
  }).join("");
  return `<?xml version="1.0"?><gpx version="1.1" creator="Garmin"><trk><name>Dyke loop &amp; back</name><type>cycling</type><trkseg>${points}</trkseg></trk></gpx>`;
}

/** Two ten-minute laps with heart rate and watts, as Garmin Connect exports them. */
function tcx(): string {
  const lap = (start: number) => {
    const points = Array.from({ length: 600 }, (_, i) => {
      const t = new Date(Date.parse("2027-01-06T17:00:00Z") + (start + i) * 1000).toISOString();
      return `<Trackpoint><Time>${t}</Time><DistanceMeters>${(start + i) * 8}</DistanceMeters><HeartRateBpm><Value>150</Value></HeartRateBpm>` +
        `<Cadence>90</Cadence><Extensions><ns3:TPX><ns3:Watts>${start === 0 ? 180 : 260}</ns3:Watts></ns3:TPX></Extensions></Trackpoint>`;
    }).join("");
    const stamp = new Date(Date.parse("2027-01-06T17:00:00Z") + start * 1000).toISOString();
    return `<Lap StartTime="${stamp}"><TotalTimeSeconds>600</TotalTimeSeconds><Track>${points}</Track></Lap>`;
  };
  return `<?xml version="1.0"?><TrainingCenterDatabase xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2"><Activities><Activity Sport="Biking"><Id>2027-01-06T17:00:00Z</Id>${lap(0)}${lap(600)}</Activity></Activities></TrainingCenterDatabase>`;
}

const bytes = (text: string) => new TextEncoder().encode(text);

describe("ride files", () => {
  it("reads a GPX track into one second per sample with its name, distance and sensors", () => {
    const { ride, name } = readRideFile(bytes(gpx()), "gpx");
    expect(name).toBe("Dyke loop & back");
    expect(ride.startDate).toBe("2027-01-07T16:00:00Z");
    expect(ride.durationSec).toBe(1199);
    expect(ride.streams.time).toHaveLength(1199);
    expect(ride.streams.power!.every((w) => w === 200)).toBe(true);
    expect(ride.avgHeartRate).toBe(140);
    expect(ride.avgCadence).toBe(88);
    expect(ride.distanceM).toBeGreaterThan(6600);
    expect(ride.distanceM).toBeLessThan(6700);
    // Climbs count in whole metres past the FIT reader's 1 m hysteresis.
    expect(ride.elevationM).toBe(59);
  });

  it("reads a TCX file's laps, watts and heart rate", () => {
    const { ride } = readRideFile(bytes(tcx()), "tcx");
    expect(ride.sport).toBe("ride");
    expect(ride.durationSec).toBe(1200);
    expect(ride.distanceM).toBe(1199 * 8);
    expect(ride.laps).toEqual([
      { startSec: 0, durationSec: 600, avgPower: 180, avgHeartRate: 150 },
      { startSec: 600, durationSec: 600, avgPower: 260, avgHeartRate: 150 },
    ]);
  });

  it("refuses a route without times and a file that isn't what it says", () => {
    expect(() => readRideFile(bytes('<gpx><trk><trkseg><trkpt lat="1" lon="2"/></trkseg></trk></gpx>'), "gpx")).toThrow(/route, not a ride/);
    expect(() => readRideFile(bytes("hello"), "tcx")).toThrow(/isn't a TCX/);
    expect(() => readRideFile(new Uint8Array([1, 2, 3]), "fit")).toThrow(/FIT file Zephyr can read/);
  });
});

describe("importing rides on the web", () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(NOW);
  });
  afterEach(() => {
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  it("imports a FIT, a GPX and a TCX into the history, scored and replanned, and the same file twice only once", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    const fit = await svc.call("POST", "/api/activities/import?fileName=ride.fit", { token, raw: fitBytes });
    expect(fit.status).toBe(200);
    expect(fit.json).toMatchObject({ format: "fit", added: 1 });
    expect(fit.json.activity.source).toBe("manual");
    expect(fit.json.activity.tss).toBeGreaterThan(0);
    expect(Array.isArray(fit.json.messages)).toBe(true);
    expect(fit.json.plan.revision).toBeGreaterThanOrEqual(1);
    const gpxRes = await svc.call("POST", "/api/activities/import?fileName=Dyke.gpx", { token, raw: bytes(gpx()) });
    expect(gpxRes.json).toMatchObject({ format: "gpx", added: 1, activity: { name: "Dyke loop & back", normalizedPower: 200 } });
    expect(gpxRes.json.activity.track.length).toBeGreaterThan(1);
    const tcxRes = await svc.call("POST", "/api/activities/import?fileName=Evening%20ride.tcx", { token, raw: bytes(tcx()) });
    expect(tcxRes.json).toMatchObject({ format: "tcx", added: 1, activity: { name: "Evening ride" } });
    expect(tcxRes.json.activity.laps).toHaveLength(2);
    const again = await svc.call("POST", "/api/activities/import?fileName=Dyke.gpx", { token, raw: bytes(gpx()) });
    expect(again.json.added).toBe(0);
    expect((await svc.call("GET", "/api/activities", { token })).json.activities).toHaveLength(3);
  });

  it("forwards an imported ride to each connected provider that takes rides, and keeps a FIT for later backfills", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    for (const provider of ["strava", "intervals"]) {
      await putTokens(svc.env, provider, "user_1", {
        accessToken: `${provider}-at`, refreshToken: null, expiresAt: Date.UTC(9999, 0, 1), athleteId: `${provider}-1`, athleteName: "Sam",
      });
    }
    const { seen } = mockFetch({
      "POST https://www.strava.com/api/v3/uploads": jsonReply({ id_str: "s1" }),
      "POST https://intervals.icu/api/v1/athlete/0/activities": jsonReply({ id: "i1" }),
    });
    const fit = await svc.call("POST", "/api/activities/import?fileName=ride.fit", { token, raw: fitBytes });
    expect(fit.json.uploads).toEqual({ strava: "sent", intervals: "sent" });
    const id = fit.json.activity.id;
    expect(svc.r2.objects.has(`users/user_1/fit/${id}.fit`)).toBe(true);
    const strava = seen.find((s) => s.url.startsWith("https://www.strava.com"))!;
    expect(strava.body).toContain('name="data_type"\r\n\r\nfit');
    seen.length = 0;
    const gpxRes = await svc.call("POST", "/api/activities/import?fileName=Dyke.gpx", { token, raw: bytes(gpx()) });
    expect(gpxRes.json.uploads).toEqual({ strava: "sent", intervals: "sent" });
    expect(seen.find((s) => s.url.startsWith("https://www.strava.com"))!.body).toContain('name="data_type"\r\n\r\ngpx');
  });

  it("keeps onboarding's training area only to about 11 km", async () => {
    const svc = makeService();
    const token = svc.token();
    const body = { profile: { name: "Sam", focus: "allRound", weeklyHours: 8 }, timeZone: "Europe/Amsterdam", trainingArea: { latitude: 52.09083, longitude: 5.12222, name: "Utrecht" } };
    await svc.call("POST", "/api/onboarding", { token, body });
    const profile = (await svc.call("GET", "/api/profile", { token })).json;
    expect(profile.fields.trainingArea.value).toEqual({ latitude: 52.1, longitude: 5.1, name: "Utrecht" });
  });

  it("says why a file can't be imported", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    const wrong = await svc.call("POST", "/api/activities/import?fileName=notes.txt", { token, raw: bytes("x") });
    expect(wrong.json).toEqual({ error: "bad_request", reason: "Zephyr imports rides from .fit, .gpx and .tcx files." });
    const route = await svc.call("POST", "/api/activities/import?fileName=route.gpx", { token, raw: bytes('<gpx><trk><trkpt lat="1" lon="2"/></trk></gpx>') });
    expect(route.json.reason).toMatch(/route, not a ride/);
    expect((await svc.call("POST", "/api/activities/import", { token, raw: bytes(gpx()) })).status).toBe(400);
  });

  it("gives an activity's seconds per power and heart-rate zone", async () => {
    const svc = makeService();
    const token = await onboarded(svc);
    await svc.call("POST", "/api/activities/import?fileName=Dyke.gpx", { token, raw: bytes(gpx()) });
    const detail = (await svc.call("GET", "/api/activities/manual-1799337600", { token })).json;
    // 200 W at 250 W FTP is 80%: tempo, zone 3, every second of the ride.
    expect(detail.zones.power).toEqual({ 3: 1199 });
    expect(Object.values(detail.zones.heartRate as Record<string, number>).reduce((a, b) => a + b, 0)).toBe(1199);
  });
});

describe("the training area", () => {
  afterEach(() => vi.unstubAllGlobals());

  it("finds places by name through Open-Meteo, rounded to about 10 km, and caches the answer", async () => {
    const svc = makeService();
    const { seen } = mockFetch({
      "GET https://geocoding-api.open-meteo.com/v1/search": jsonReply({
        results: [
          { name: "Utrecht", latitude: 52.09083, longitude: 5.12222, admin1: "Utrecht", country: "Netherlands" },
          { name: "Utrecht", latitude: -27.66, longitude: 30.32, country: "South Africa" },
          { name: "broken" },
        ],
      }),
    });
    const res = await svc.call("GET", "/api/places?q=Utrecht", { token: svc.token() });
    expect(res.json).toEqual({
      places: [
        { name: "Utrecht", region: "Utrecht", country: "Netherlands", latitude: 52.1, longitude: 5.1 },
        { name: "Utrecht", region: null, country: "South Africa", latitude: -27.7, longitude: 30.3 },
      ],
    });
    expect(new URL(seen[0].url).searchParams.get("name")).toBe("Utrecht");
    await svc.call("GET", "/api/places?q=utrecht", { token: svc.token() });
    expect(seen).toHaveLength(1);
    expect((await svc.call("GET", "/api/places?q=U", { token: svc.token() })).status).toBe(400);
  });

  it("answers unavailable when Open-Meteo is down", async () => {
    const svc = makeService();
    mockFetch({ "GET https://geocoding-api.open-meteo.com/v1/search": jsonReply({}, 503) });
    expect((await svc.call("GET", "/api/places?q=Huy", { token: svc.token() })).status).toBe(503);
  });

  it("keeps the training area only to about 11 km, whatever a client sends", async () => {
    const svc = makeService();
    const token = svc.token();
    const area = { latitude: 52.09083, longitude: 5.12222, name: "Utrecht" };
    const res = await svc.call("PATCH", "/api/profile", { token, body: { fields: { trainingArea: { value: area, updatedAt: 1 } } } });
    expect(res.json.fields.trainingArea.value).toEqual({ latitude: 52.1, longitude: 5.1, name: "Utrecht" });
    const bad = await svc.call("PATCH", "/api/profile", { token, body: { fields: { trainingArea: { value: { latitude: 99 }, updatedAt: 2 } } } });
    expect(bad.status).toBe(400);
  });
});
