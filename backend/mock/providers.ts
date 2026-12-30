// The mock's Strava, Garmin, Zwift and intervals.icu: the backend's own provider routes, delivery and imports run as
// they do live, with each provider's network calls answered here. Connecting skips the provider's sign-in, and what
// each provider received is logged for the apps' tests to read.
/* eslint-disable @typescript-eslint/no-explicit-any */
import type { Activity, PlannedWorkout } from "../src/activity";
import type { Env } from "../src/env";
import { PROVIDERS } from "../src/providers/provider";
import { putTokens, saveLink } from "../src/providers/tokens";

/** 32 zero bytes: the mock "seals" tokens without encrypting them. */
export const MOCK_TOKEN_KEY = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";

export interface ProviderEvent {
  provider: string;
  kind: "workouts" | "calendar" | "upload";
  ids: string[];
  names: string[];
}

const RIDES_KEY = (provider: string, userId: string) => `mock-provider-rides:${provider}:${userId}`;
const LOG_KEY = "mock-provider-log";
const CALENDAR_KEY = (provider: string, userId: string) => `mock-calendar:${provider}:${userId}`;

async function append(env: Env, event: ProviderEvent) {
  const log = ((await env.KV.get(LOG_KEY, "json")) as ProviderEvent[] | null) ?? [];
  await env.KV.put(LOG_KEY, JSON.stringify([...log, event]));
}

export async function providerLog(env: Env): Promise<ProviderEvent[]> {
  return ((await env.KV.get(LOG_KEY, "json")) as ProviderEvent[] | null) ?? [];
}

const sent = (workouts: PlannedWorkout[]) =>
  workouts.map((w) => ({ id: w.id, externalId: `mock-${w.id.slice(0, 6)}`, status: "sent" as const, message: null }));

/** Every provider configured, its calls answered without a network. Runs once, when the bundle loads. */
export function installMockProviders() {
  for (const p of PROVIDERS as any[]) {
    p.configured = () => true;
    p.refresh = async (_env: Env, token: unknown) => token;
    p.deauthorize = async () => {};
    p.fetchActivities = async (env: Env, _token: unknown, after: number, userId: string) => {
      const rides = ((await env.KV.get(RIDES_KEY(p.id, userId), "json")) as Activity[] | null) ?? [];
      return rides.filter((r: any) => Date.parse(r.startDate) / 1000 >= after);
    };
    if (p.pushWorkouts) {
      p.pushWorkouts = async (env: Env, _token: unknown, workouts: PlannedWorkout[]) => {
        await append(env, { provider: p.id, kind: "workouts", ids: workouts.map((w) => w.id), names: workouts.map((w) => w.name) });
        return sent(workouts);
      };
    }
    if (p.syncCalendar) {
      p.syncCalendar = async (env: Env, token: { athleteId: string }, window: { from: string; to: string }, workouts: PlannedWorkout[]) => {
        const key = CALENDAR_KEY(p.id, token.athleteId);
        const held = ((await env.KV.get(key, "json")) as PlannedWorkout[] | null) ?? [];
        const wanted = new Set(workouts.map((w) => w.id));
        const stale = held.filter((w) => w.date >= window.from && w.date <= window.to && !wanted.has(w.id));
        const kept = held.filter((w) => !stale.includes(w) && !wanted.has(w.id));
        await env.KV.put(key, JSON.stringify([...kept, ...workouts]));
        await append(env, { provider: p.id, kind: "calendar", ids: workouts.map((w) => w.id), names: workouts.map((w) => w.name) });
        return { results: sent(workouts), removed: stale.length };
      };
    }
    if (p.uploadRide) {
      p.uploadRide = async (env: Env, _token: unknown, activityId: string) => {
        await append(env, { provider: p.id, kind: "upload", ids: [activityId], names: [] });
        return { externalId: `mock-${activityId.slice(0, 6)}`, permanent: false };
      };
    }
  }
}

/** Connects a provider for the rider as its OAuth callback would, with a fixture athlete. */
export async function connectMock(env: Env, provider: string, userId: string, nowMs: number) {
  await putTokens(env, provider, userId, {
    accessToken: `mock-${provider}`, refreshToken: null, expiresAt: Date.UTC(9999, 0, 1), athleteId: `${provider}-${userId}`, athleteName: "Sam Rider",
  });
  await saveLink(env, provider, `${provider}-${userId}`, userId, nowMs);
}

/** Rides waiting on a provider until the rider's next import, as a ride ridden elsewhere would be. */
export async function waitingRides(env: Env, provider: string, userId: string, rides: unknown[]) {
  await env.KV.put(RIDES_KEY(provider, userId), JSON.stringify(rides));
}
