import type { Activity, PlannedWorkout, WorkoutResult } from "../activity";
import type { WaitUntil } from "../context";
import type { Env } from "../env";
import { garmin } from "./garmin";
import { strava } from "./strava";
import { zwift } from "./zwift";

export type ProviderId = "strava" | "garmin" | "zwift";
export type Capability = "activities" | "workouts" | "webhooks";

/** Stored in KV at `tokens:<provider>:<userId>`. `expiresAt` is epoch ms. */
export interface TokenSet {
  accessToken: string;
  refreshToken: string | null;
  expiresAt: number;
  athleteId: string;
  athleteName: string | null;
}

/**
 * One module per provider; the generic routes in routes.ts only talk to this.
 * Adding a provider is a new module plus a line in PROVIDERS.
 */
export interface Provider {
  id: ProviderId;
  name: string;
  capabilities: Capability[];
  /** PKCE S256 on the authorize/exchange legs. */
  pkce: boolean;
  configured(env: Env): boolean;
  authorizeUrl(env: Env, state: string, redirectUri: string, challenge?: string): string;
  exchange(env: Env, code: string, redirectUri: string, verifier?: string): Promise<TokenSet>;
  refresh(env: Env, token: TokenSet): Promise<TokenSet>;
  deauthorize?(env: Env, token: TokenSet): Promise<void>;
  /** `after` is epoch seconds. Push-only providers may return [] and rely on stored webhook rows. */
  fetchActivities?(env: Env, token: TokenSet, after: number, userId: string): Promise<Activity[]>;
  pushWorkouts?(env: Env, token: TokenSet, workouts: PlannedWorkout[]): Promise<WorkoutResult[]>;
  webhook?(request: Request, env: Env, waitUntil: WaitUntil): Promise<Response>;
}

export const PROVIDERS: Provider[] = [strava, garmin, zwift];

export function providerById(id: string): Provider | undefined {
  return PROVIDERS.find((p) => p.id === id);
}
