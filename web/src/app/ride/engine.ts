// The real ride: the engine's wasm, its world workers and Bluetooth glue fetched from /ride/<version>/ (laid out by
// scripts/ride-bundle.mjs), drawing into a canvas and running the hosted ride each animation frame.
import type { HostEvent, HostStatus, HudNumbers, RideDriver } from "./driver";

interface WasmEngine {
  backend(): string;
  load_asset(name: string, bytes: Uint8Array): void;
  dress(): void;
  resize(width: number, height: number): void;
  render(intervalMs: number): void;
  world_progress(): number;
  world_error(): string | undefined;
  host_start(setup: string): void;
  host_world_riders(routes: string[]): void;
  host_world_loaded(unix: number): void;
  host_advance(dt: number, unix: number): void;
  host_command(json: string, unix: number): void;
  host_status(): string;
  host_events(): string;
  host_numbers(): HudNumbers | null;
  host_set_manual(watts: number, rpm: number): void;
  host_clear_manual(): void;
  host_set_camera(mode: number): void;
  host_profile(step: number): Float32Array;
  host_fit(utcOffsetS: number): Uint8Array;
  host_close(): void;
  free(): void;
}

interface WasmModule {
  default: () => Promise<unknown>;
  RideEngine: { create(canvas: HTMLCanvasElement, webgl: boolean): Promise<WasmEngine>; asset_files(): string[]; world_rider_routes(): string[] };
}

interface WorldModule {
  World: new (options: { base: string; tiles?: { manifest: string; base: string; packs?: string } }) => {
    error: string | null;
    attach(engine: WasmEngine): Promise<void>;
    route(id: string): Promise<string>;
    frame(): void;
    terminate(): void;
  };
}

interface Bluetooth {
  available: boolean;
  connected(role: number): boolean;
  name(role: number): string | null;
  connect(role: number): Promise<void>;
  disconnect(role: number): void;
  pump(): void;
  onchange: () => void;
  engine: unknown;
}

interface BluetoothModule {
  RideBluetooth: new (engine: WasmEngine, bluetooth: unknown) => Bluetooth;
}

export class RideUnavailable extends Error {
  constructor(readonly reason: "notBuilt" | "cantDraw", message: string) {
    super(message);
  }
}

/** Whether this browser can draw the world at all: WebGPU, or WebGL2 as the engine's fallback. */
export function canDraw(): boolean {
  if (typeof navigator !== "undefined" && "gpu" in navigator) return true;
  try {
    return !!document.createElement("canvas").getContext("webgl2");
  } catch {
    return false;
  }
}

// Absolute, so Vite's dev server doesn't add ?import and load the engine's modules twice.
const load = (url: string) => import(/* @vite-ignore */ new URL(url, location.href).href);

export interface OpenOptions {
  routeId: string;
  /** The hosted ride's setup, given the route as the world built it. */
  setup: (route: unknown) => Record<string, unknown>;
  webgl?: boolean;
  /** The engine page's stand-in devices instead of Web Bluetooth. */
  mockDevices?: boolean;
  /** How far loading has got, 0 to 1, before the ride exists. */
  onStage?: (stage: "starting" | "building") => void;
}

/** Fetches and starts the engine on `canvas`, building the world and starting the ride on `routeId`. */
export async function openEngineRide(canvas: HTMLCanvasElement, opts: OpenOptions): Promise<RideDriver> {
  const manifest = (await fetch("/ride/manifest.json").then((r) => (r.ok ? r.json() : null), () => null)) as { engine?: boolean; base?: string } | null;
  if (!manifest?.engine || !manifest.base) throw new RideUnavailable("notBuilt", "This build of Zephyr for web doesn't include Zephyr Ride.");
  if (!canDraw()) throw new RideUnavailable("cantDraw", "This browser can't draw Zephyr Ride: it needs WebGPU or WebGL2.");
  const base = manifest.base;
  opts.onStage?.("starting");
  const [wasm, worldModule, btModule] = (await Promise.all([load(`${base}pkg/ride_web.js`), load(`${base}world/world.js`), load(`${base}ride/bluetooth.js`)])) as [WasmModule, WorldModule, BluetoothModule];
  // The workers start building at once, while the engine and its models load.
  // The published level streams by hash from the backend (spec/composites/world-tiles.md); the bundled one until then.
  const world = new worldModule.World({ base: `${base}design/`, tiles: { manifest: "/api/world/manifest", base: "/api/world/tiles/", packs: "/api/world/packs/" } });
  await wasm.default();
  const fit = () => {
    const scale = Math.min(window.devicePixelRatio || 1, 2);
    canvas.width = Math.max(1, Math.round(canvas.clientWidth * scale));
    canvas.height = Math.max(1, Math.round(canvas.clientHeight * scale));
  };
  fit();
  let engine: WasmEngine;
  try {
    engine = await wasm.RideEngine.create(canvas, !!opts.webgl);
  } catch (e) {
    world.terminate();
    throw new RideUnavailable("cantDraw", `This browser can't draw Zephyr Ride: ${String((e as Error)?.message ?? e)}`);
  }
  const files = wasm.RideEngine.asset_files();
  const loaded = await Promise.all(files.map(async (name) => {
    const r = await fetch(`${base}assets/${name}`).catch(() => null);
    return r?.ok ? ([name, new Uint8Array(await r.arrayBuffer())] as const) : null;
  }));
  for (const item of loaded) if (item) engine.load_asset(item[0], item[1]);
  engine.dress();
  opts.onStage?.("building");
  await world.attach(engine);
  const route = JSON.parse(await world.route(opts.routeId));
  engine.host_start(JSON.stringify(opts.setup(route)));
  // The world's riders' routes, so the island is ridden round you (a pacer start in its group) before you start.
  try {
    engine.host_world_riders(await Promise.all(wasm.RideEngine.world_rider_routes().map((id) => world.route(id))));
  } catch (e) {
    console.warn("The world's riders stay home:", e);
  }
  let mock: unknown = null;
  if (opts.mockDevices) mock = ((await load(`${base}ride/mock-ble.js`)) as { installMockBluetooth(): unknown }).installMockBluetooth();
  const bt = new btModule.RideBluetooth(engine, mock ?? (navigator as Navigator & { bluetooth?: unknown }).bluetooth);
  const unix = () => Date.now() / 1000;
  // The backend's lobby once a minute, as an online game's client hears from its server; offline the engine works
  // out the same lobby itself.
  const askLobby = async () => {
    const lobby = await fetch("/api/world/lobby").then((r) => (r.ok ? r.json() : null), () => null);
    if (lobby) engine.host_command(JSON.stringify({ do: "lobby", lobby }), unix());
  };
  const firstLobby = setTimeout(askLobby, 5000);
  const lobbyTimer = setInterval(askLobby, 60_000);

  let running = true, previous = 0, shown = 0, frame = 0;
  const resize = new ResizeObserver(() => {
    fit();
    engine.resize(canvas.width, canvas.height);
  });
  resize.observe(canvas);

  const driver: RideDriver = {
    backend: engine.backend() === "Gl" ? "WebGL2" : "WebGPU",
    progress: () => engine.world_progress(),
    worldError: () => world.error ?? engine.world_error() ?? null,
    worldLoaded: () => engine.host_world_loaded(unix()),
    numbers: () => engine.host_numbers(),
    status: () => JSON.parse(engine.host_status() || "{}") as HostStatus,
    events: () => JSON.parse(engine.host_events() || "[]") as HostEvent[],
    command: (c) => engine.host_command(JSON.stringify(c), unix()),
    setManual: (w, rpm) => engine.host_set_manual(w, rpm),
    clearManual: () => engine.host_clear_manual(),
    setCamera: (k) => engine.host_set_camera(k),
    profile: (step) => Array.from(engine.host_profile(step)),
    fit: () => engine.host_fit(-new Date().getTimezoneOffset() * 60),
    bluetooth: {
      get available() {
        return bt.available;
      },
      connected: (role) => bt.connected(role),
      name: (role) => bt.name(role),
      connect: (role) => bt.connect(role),
      disconnect: (role) => bt.disconnect(role),
    },
    onTick: () => {},
    close: () => {
      running = false;
      clearTimeout(firstLobby);
      clearInterval(lobbyTimer);
      cancelAnimationFrame(frame);
      resize.disconnect();
      for (const role of [0, 1, 2, 3]) if (bt.connected(role)) bt.disconnect(role);
      // A notification or write already under way lands on nothing rather than the freed engine.
      bt.engine = new Proxy({}, { get: () => () => [] });
      world.terminate();
      engine.host_close();
      engine.free();
    },
  };

  const step = (now: number) => {
    if (!running) return;
    const interval = previous ? now - previous : 0;
    previous = now;
    engine.host_advance(Math.min(interval, 250) / 1000, unix());
    world.frame();
    try {
      engine.render(interval);
    } catch (e) {
      console.warn(e);
    }
    bt.pump();
    if (now - shown >= 100) {
      shown = now;
      driver.onTick();
    }
    frame = requestAnimationFrame(step);
  };
  frame = requestAnimationFrame(step);
  return driver;
}
