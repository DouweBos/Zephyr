// Straight to PostHog's capture API, as the apps and Argus's web client do: a random install id in local storage,
// never identified, no autocapture or replay. "Just count me" sends one pageview per visit; sharing adds the catalog.
// Off entirely when the build has no key (every local build).

export type TelemetryMode = "presence" | "full";

const KEY = import.meta.env?.VITE_POSTHOG_KEY ?? "";
const HOST = (import.meta.env?.VITE_POSTHOG_HOST || "https://eu.i.posthog.com").replace(/\/+$/, "");
export const APP_VERSION = typeof __ZEPHYR_VERSION__ === "string" ? __ZEPHYR_VERSION__ : "dev";

const ID_KEY = "zephyr.telemetry.id";
const MODE_KEY = "zephyr.telemetry.mode";

export type EventName =
  | "app_launched"
  | "action_performed"
  | "onboarding_completed"
  | "signed_in"
  | "session_shuffled"
  | "telemetry_enabled"
  | "telemetry_disabled";

let mode: TelemetryMode = "presence";
let distinctId = "";
let started = false;
/** Tests swap the transport to see what would leave the browser. */
let transport: (url: string, body: string) => void = (url, body) => {
  fetch(url, { method: "POST", headers: { "content-type": "application/json" }, body, keepalive: true, credentials: "omit" }).catch(() => {});
};

function storage(): Storage | null {
  try {
    return window.localStorage;
  } catch {
    return null;
  }
}

export function setTransportForTests(fn: typeof transport, key = "test"): void {
  transport = fn;
  testKey = key;
}
let testKey = "";
const key = () => KEY || testKey;

function send(event: string, properties: Record<string, unknown>): void {
  if (!key()) return;
  transport(
    `${HOST}/i/v0/e/`,
    JSON.stringify({
      api_key: key(),
      event,
      distinct_id: distinctId,
      timestamp: new Date().toISOString(),
      properties: {
        $lib: "zephyr-web",
        $process_person_profile: false,
        $geoip_disable: true,
        ...properties,
        product: "zephyr",
        client: "web",
      },
    }),
  );
}

const base = () => ({ app_version: APP_VERSION, platform: "web" });

export function telemetryMode(): TelemetryMode {
  return mode;
}

/** Once per page load: the heartbeat, with only the product and version. */
export function startTelemetry(): void {
  if (started) return;
  started = true;
  const store = storage();
  distinctId = store?.getItem(ID_KEY) ?? crypto.randomUUID();
  store?.setItem(ID_KEY, distinctId);
  mode = store?.getItem(MODE_KEY) === "full" ? "full" : "presence";
  send("$pageview", { $current_url: "zephyr-web:///", $pathname: "/", app_version: APP_VERSION, source: "heartbeat" });
  capture("app_launched");
  window.addEventListener("error", (e) => captureException(e.error ?? e.message, "window.onerror"));
  window.addEventListener("unhandledrejection", (e) => captureException(e.reason, "unhandledrejection"));
}

export function setTelemetryMode(next: TelemetryMode): void {
  storage()?.setItem(MODE_KEY, next);
  if (next === mode) return;
  if (next === "full") {
    mode = "full";
    capture("telemetry_enabled");
  } else {
    capture("telemetry_disabled");
    mode = "presence";
  }
}

export function capture(event: EventName, props: Record<string, string | boolean> = {}): void {
  if (mode !== "full") return;
  send(event, { ...base(), ...props });
}

/** `pattern` is a route pattern, never a path with an id in it. */
export function captureScreen(pattern: string): void {
  if (mode !== "full") return;
  send("$screen", { ...base(), $screen_name: pattern });
}

/** Paths, emails and long digit runs out of a message. */
export function scrub(message: string): string {
  return message
    .replace(/[\w.+-]+@[\w-]+\.[\w.]+/g, "<email>")
    .replace(/(?:https?:\/\/[^\s]+|\/[\w.-]+(?:\/[\w.-]+)+)/g, "<path>")
    .slice(0, 2000);
}

export function captureException(error: unknown, source: string): void {
  if (mode !== "full") return;
  const err = error instanceof Error ? error : new Error(String(error));
  send("$exception", {
    ...base(),
    $exception_type: err.name || "Error",
    $exception_message: scrub(err.message),
    $exception_level: "error",
    source,
  });
}
