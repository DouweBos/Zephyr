# Zephyr Worker

Cloudflare Worker behind `https://zephyr.houwert.dev`. Zephyr generates plans on-device, so this backend only:
verifies Clerk sessions, syncs records (last-write-wins), stores FIT files in R2, runs provider OAuth and
holds provider tokens (KV), proxies provider calls, and receives provider webhooks.

## Develop

```sh
npm install
cp .dev.vars.example .dev.vars   # fill in what you have; everything is optional locally
npm run db:migrate:local
npm run dev                      # http://localhost:8787
npm test
npm run typecheck
```

On localhost, `ZEPHYR_DEV_ISSUER` + `ZEPHYR_DEV_JWKS` let you sign your own session JWTs instead of Clerk's.

## Layout

- `src/router.ts`: route table, auth, per-user / per-IP rate limits
- `src/sync.ts`, `src/fit.ts`: `/api/sync`, `/api/fit/:id`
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
