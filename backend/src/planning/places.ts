// Place search for the training area: Open-Meteo's geocoding through the backend, so the browser talks only to Zephyr
// and every answer is already coarse.
import type { Place } from "@zephyr/api";
import type { Ctx } from "../context";
import { HttpError, json } from "../http";

const GEOCODING_URL = "https://geocoding-api.open-meteo.com/v1/search";
const CACHE_TTL_S = 7 * 86_400;
const MAX_PLACES = 6;

/** About 11 km, as the forecast rounds it: the area a rider trains in, never their door. */
const coarse = (x: number) => Math.round(x * 10) / 10;

interface GeocodingResult {
  name?: string;
  latitude?: number;
  longitude?: number;
  admin1?: string;
  country?: string;
}

export function parseGeocoding(body: { results?: GeocodingResult[] }): Place[] {
  const out: Place[] = [];
  for (const r of body.results ?? []) {
    if (typeof r.name !== "string" || typeof r.latitude !== "number" || typeof r.longitude !== "number") continue;
    out.push({ name: r.name, region: r.admin1 ?? null, country: r.country ?? null, latitude: coarse(r.latitude), longitude: coarse(r.longitude) });
    if (out.length === MAX_PLACES) break;
  }
  return out;
}

/** `GET /api/places?q=`: up to six places by name, cached a week per query; none when Open-Meteo can't be reached. */
export async function searchPlaces(ctx: Ctx): Promise<Response> {
  const q = (ctx.url.searchParams.get("q") ?? "").trim().replace(/\s+/g, " ");
  if (q.length < 2 || q.length > 100) throw new HttpError("bad_request");
  const key = `places:${q.toLowerCase()}`;
  const cached = await ctx.env.KV.get(key);
  if (cached) return json({ places: JSON.parse(cached) as Place[] });
  const params = new URLSearchParams({ name: q, count: String(MAX_PLACES), language: "en", format: "json" });
  let res: Response;
  try {
    res = await fetch(`${GEOCODING_URL}?${params}`);
  } catch {
    throw new HttpError("unavailable");
  }
  if (!res.ok) throw new HttpError("unavailable");
  const places = parseGeocoding((await res.json()) as { results?: GeocodingResult[] });
  await ctx.env.KV.put(key, JSON.stringify(places), { expirationTtl: CACHE_TTL_S });
  return json({ places });
}
