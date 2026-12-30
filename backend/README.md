# Zephyr backend

The Cloudflare Worker behind `https://zephyr.houwert.dev`. It owns planning: the API under `/api` verifies Clerk
sessions, holds the rider's profile, plan, check-ins, Health summaries and activities in D1, serializes plan writes
through one `RiderLock` Durable Object per rider, and runs the TypeScript engine (`../engine`) in-process. It also
stores FIT files and route islands in R2, runs provider OAuth and holds provider tokens (KV), and receives webhooks.
Everything outside `/api` is the site: `web/`'s build, a landing page at `/` and Zephyr for web at `/app`.

The Mac, iPhone and web ask these routes and the apps cache what they answer; nothing plans on a device.

## Develop

Part of the root npm workspace; install from the repository root.

```sh
npm install                      # from the root
cp .dev.vars.example .dev.vars   # fill in what you have; everything is optional locally
npm run db:migrate:local
npm run dev                      # http://localhost:8787, after building web/ (wrangler's [build])
npm test
npm run typecheck
npm run build:mock               # rebundles mock/ after a backend change (a test fails while it's stale)
```

On localhost, `ZEPHYR_DEV_ISSUER` + `ZEPHYR_DEV_JWKS` let you sign your own session JWTs instead of Clerk's.

## Layout

- `src/index.ts`: `/api/*` to the router, everything else to the site (`src/site.ts`: static assets, the `/app` fallback, CSP and headers)
- `src/router.ts`: route table, auth, per-user / per-IP rate limits
- `src/planning/`: the planning model on the engine. `routes.ts` (profile, plan, ops, check-ins, onboarding, strength, Health days, activities, changes), `views.ts` (Today, Progress, achievements, sample plans, computed per request), `workouts.ts` (custom workouts, import, preview), `ops.ts` and `actions.ts` (the writes that replan, run in the rider's lock), `state.ts` (a rider's engine inputs from D1 and the new revision back: `plan_state` keeps the whole plan, `plan_sessions` its days), `weather.ts` (Open-Meteo for the rider's coarse `trainingArea`, cached an hour per area in KV; none when it fails)
- `src/riderLock.ts`: the `RiderLock` Durable Object, one per rider, serializing plan writes (`/ops`, and `/action` for onboarding, check-ins and strength logs); the data stays in D1
- `src/fit.ts`: `/api/fit/:id`
- `mock/`: the Worker's routes, engine and SQL on sql.js and in-memory bindings, bundled into `zephyr-mock-backend.js`, which the apps' `-ZephyrMock` runs in JavaScriptCore with no network
- `src/importedRoutes.ts`: `/api/routes` (the rider's imported routes, tombstones too), `PUT|GET|DELETE /api/routes/:id?updatedAt=` (an island file in R2 beside the FIT files, last write wins), so routes built on one Mac reach the rider's others
- `src/providers/provider.ts`: the `Provider` interface and registry. A new provider is one module plus one registry line
- `src/providers/routes.ts`: the generic authorize / callback / activities / workouts / webhook routes
- `src/providers/{strava,garmin,zwift,intervals}.ts`: provider modules. Strava and intervals.icu take finished rides (`PUT /api/fit/:id` forwards the FIT to each; a retryable failure answers 502 so the app keeps it, and a KV marker keeps a provider that took it from getting it twice); `POST /api/providers/:id/backfill {days ≤ 90}` sends a rider's stored rides once, as offered on connecting intervals.icu. Strava asks for `activity:write` for uploads. intervals.icu also takes calendar syncs (`PUT /api/providers/intervals/calendar`). Zwift's endpoints sit in one `ZWIFT` constant and still need confirming once partner access is granted

## Production setup

```sh
wrangler d1 create zephyr                 # paste database_id into wrangler.toml
wrangler kv namespace create zephyr       # paste id into wrangler.toml
wrangler r2 bucket create zephyr-fit
wrangler d1 migrations apply zephyr --remote
openssl rand -base64 32 | wrangler secret put TOKEN_ENCRYPTION_KEY   # encrypts provider tokens in KV; rotating it disconnects every provider
wrangler secret put STRAVA_CLIENT_SECRET
wrangler secret put STRAVA_WEBHOOK_VERIFY_TOKEN
wrangler secret put GARMIN_CLIENT_SECRET
wrangler secret put ZWIFT_CLIENT_SECRET
wrangler secret put ZWIFT_WEBHOOK_SECRET
wrangler secret put INTERVALS_CLIENT_SECRET
npm run deploy
```

Set these `[vars]` in `wrangler.toml`: `CLERK_PUBLISHABLE_KEY`, `STRAVA_CLIENT_ID`, `GARMIN_CLIENT_ID`, `ZWIFT_CLIENT_ID`, `INTERVALS_CLIENT_ID`, and `ZWIFT_API_BASE` once Zwift confirms it.

## Provider consoles

| Provider | Register | Callback | Webhook |
|---|---|---|---|
| Strava | strava.com/settings/api (Authorization Callback Domain `zephyr.houwert.dev`; scopes `read,activity:read_all,activity:write`) | `https://zephyr.houwert.dev/api/oauth/strava/callback` | `https://zephyr.houwert.dev/api/webhooks/strava` |
| Garmin | Garmin Connect Developer Program (Health/Activity API + Training API) | `https://zephyr.houwert.dev/api/oauth/garmin/callback` | `https://zephyr.houwert.dev/api/webhooks/garmin` (push: activities, activityDetails, manuallyUpdatedActivities, deregistrations) |
| intervals.icu | intervals.icu/oauth/apply (manual approval; scopes `ACTIVITY:WRITE,CALENDAR:WRITE`) | `https://zephyr.houwert.dev/api/oauth/intervals/callback` | none |
| Zwift | Zwift partner programme (approval required) | `https://zephyr.houwert.dev/api/oauth/zwift/callback` | `https://zephyr.houwert.dev/api/webhooks/zwift` (signed with `x-zwift-signature`) |

Create the Strava push subscription once deployed:

```sh
curl -X POST https://www.strava.com/api/v3/push_subscriptions \
  -F client_id=$STRAVA_CLIENT_ID -F client_secret=$STRAVA_CLIENT_SECRET \
  -F callback_url=https://zephyr.houwert.dev/api/webhooks/strava -F verify_token=$STRAVA_WEBHOOK_VERIFY_TOKEN
```
