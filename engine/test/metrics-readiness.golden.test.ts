// Parity with ZephyrKit's readiness, Health baselines and the profile's check-ins (Golden/ReadinessGoldenTests.swift).
import { describe, it } from "vitest";
import {
  assessHealth,
  assessReadiness,
  type AthleteProfile,
  checkIn,
  feelingOn,
  type HealthMarker,
  HEALTH_MARKER_KINDS,
  healthMarkers,
  healthMarkersOn,
  hrvSources,
  isStrain,
  markerDetail,
  markerStatusText,
  preferredHRVSource,
  READINESS_ADVICE,
  READINESS_HEADLINES,
  readinessHealthFactors,
  readinessSource,
  recordHealth,
  recordSoreness,
  sorenessOn,
  syncedHealth,
  syncedHealthIsCurrent,
  syncedWeekLatest,
  syncedWeekStrainDays,
  syncedWeekSyncedDays,
} from "../src/index";
import { expectParity, goldenContext, loadGolden } from "./support/golden";
import { fixture } from "./support/metrics";
import { profile as baseProfile } from "./support/rules";

const orNone = <T>(v: T | null | undefined): T | undefined => (v === null ? undefined : v);
const facts = (m: HealthMarker) => ({ isStrain: isStrain(m), detail: markerDetail(m), statusText: markerStatusText(m) });

describe("metrics readiness parity", () => {
  it("assesses Health against its baseline", () => {
    const file = loadGolden("metrics/health");
    const ctx = goldenContext(file);
    for (const c of file.cases) {
      const i = c.input;
      const readings = i.readings ?? fixture(i.fixture);
      const excluding = new Set<string>(i.excluding);
      const source = orNone<string>(i.hrvSource);
      const assessed = assessHealth(ctx, readings, i.date, excluding, source);
      const markers = healthMarkers(ctx, readings, i.date, excluding, source);
      expectParity(
        {
          assess: Object.fromEntries(HEALTH_MARKER_KINDS.map((k) => [k, assessed[k]])),
          markers,
          facts: markers.map(facts),
          sources: hrvSources(readings),
          preferred: preferredHRVSource(readings, source),
        },
        c,
      );
    }
  });

  it("scores readiness", () => {
    const file = loadGolden("metrics/readiness");
    for (const c of file.cases) {
      const i = c.input;
      const feeling = orNone<any>(i.feeling);
      const soreness = orNone<any>(i.soreness);
      const r = assessReadiness(i.points, feeling, soreness, i.health);
      expectParity(
        {
          readiness: r && { ...r, source: readinessSource(r), headline: READINESS_HEADLINES[r.level], advice: READINESS_ADVICE[r.level] },
          healthFactors: readinessHealthFactors(i.health, feeling, soreness),
          facts: i.health.map(facts),
        },
        c,
      );
    }
  });

  it("keeps check-ins, soreness and Health summaries in the profile", () => {
    const file = loadGolden("metrics/profile-days");
    const ctx = goldenContext(file);
    for (const c of file.cases) {
      let p: AthleteProfile = baseProfile();
      const after: unknown[] = [];
      for (const s of c.input.steps) {
        if (s.op === "checkIn") {
          p = checkIn(ctx, p, s.value, s.date);
          after.push({ checkIns: p.checkIns });
        } else if (s.op === "soreness") {
          p = recordSoreness(ctx, p, s.value, s.date);
          after.push({ soreness: p.soreness });
        } else {
          const r = recordHealth(ctx, p, s.markers, s.date);
          p = r.profile;
          after.push({ health: p.health, changed: r.changed });
        }
      }
      const today = c.input.today;
      const synced = syncedHealth(ctx, p, today);
      expectParity(
        {
          after,
          feeling: feelingOn(ctx, p, today),
          soreness: sorenessOn(ctx, p, today),
          markers: healthMarkersOn(ctx, p, today),
          synced: {
            lastSynced: synced.lastSynced,
            weeks: synced.weeks.map((w) => ({
              ...w,
              latest: syncedWeekLatest(w),
              strainDays: syncedWeekStrainDays(w),
              syncedDays: syncedWeekSyncedDays(w),
            })),
            isCurrent: syncedHealthIsCurrent(ctx, synced, today),
          },
        },
        c,
      );
    }
  });
});
