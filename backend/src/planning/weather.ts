import type { HourlyForecast } from "@zephyr/engine";
import type { Env } from "../env";

export interface TrainingArea {
  latitude: number;
  longitude: number;
  name?: string;
}

const FORECAST_URL = "https://api.open-meteo.com/v1/forecast";
const CACHE_TTL_S = 3600;

/** About 11 km: the area a rider trains in, never their door. */
const coarse = (x: number) => Math.round(x * 10) / 10;

interface OpenMeteo {
  hourly?: {
    time?: string[];
    temperature_2m?: (number | null)[];
    precipitation_probability?: (number | null)[];
    precipitation?: (number | null)[];
    wind_speed_10m?: (number | null)[];
    wind_gusts_10m?: (number | null)[];
    weather_code?: (number | null)[];
  };
}

/** WMO weather codes as Open-Meteo reports them, to the SF Symbol and words the apps show. */
function condition(code: number): [symbol: string, words: string] {
  if (code === 0) return ["sun.max", "Clear"];
  if (code <= 2) return ["cloud.sun", "Partly cloudy"];
  if (code === 3) return ["cloud", "Cloudy"];
  if (code === 45 || code === 48) return ["cloud.fog", "Fog"];
  if (code >= 51 && code <= 57) return ["cloud.drizzle", "Drizzle"];
  if ((code >= 61 && code <= 67) || (code >= 80 && code <= 82)) return ["cloud.rain", "Rain"];
  if ((code >= 71 && code <= 77) || code === 85 || code === 86) return ["cloud.snow", "Snow"];
  if (code >= 95) return ["cloud.bolt.rain", "Thunderstorms"];
  return ["cloud", "Cloudy"];
}

export function parseOpenMeteo(body: OpenMeteo): HourlyForecast[] {
  const h = body.hourly;
  if (!h?.time) return [];
  const at = (xs: (number | null)[] | undefined, i: number) => xs?.[i] ?? 0;
  return h.time.map((time, i) => {
    const [symbol, words] = condition(at(h.weather_code, i));
    return {
      date: `${time.length === 16 ? `${time}:00` : time}Z`,
      temperatureC: at(h.temperature_2m, i),
      precipitationChance: at(h.precipitation_probability, i) / 100,
      precipitationMM: at(h.precipitation, i),
      windSpeedKph: at(h.wind_speed_10m, i),
      windGustKph: at(h.wind_gusts_10m, i),
      symbol,
      condition: words,
    };
  });
}

/** Ten days of hourly weather for the rider's area, cached an hour per area; none when it can't be had, so swaps just don't show. */
export async function forecastFor(env: Env, area: TrainingArea | undefined): Promise<HourlyForecast[]> {
  if (!area) return [];
  const lat = coarse(area.latitude);
  const lon = coarse(area.longitude);
  const key = `weather:${lat},${lon}`;
  const cached = await env.KV.get(key);
  if (cached) return JSON.parse(cached) as HourlyForecast[];
  const params = new URLSearchParams({
    latitude: String(lat),
    longitude: String(lon),
    hourly: "temperature_2m,precipitation_probability,precipitation,wind_speed_10m,wind_gusts_10m,weather_code",
    forecast_days: "10",
    timezone: "UTC",
  });
  try {
    const res = await fetch(`${FORECAST_URL}?${params}`);
    if (!res.ok) return [];
    const forecast = parseOpenMeteo((await res.json()) as OpenMeteo);
    await env.KV.put(key, JSON.stringify(forecast), { expirationTtl: CACHE_TTL_S });
    return forecast;
  } catch {
    return [];
  }
}
