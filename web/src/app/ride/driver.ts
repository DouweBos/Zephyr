// What the ride screen drives: the ride engine's hosted ride (`ride-engine/crates/web/src/host.rs`), the world its
// workers build and the Web Bluetooth devices. The store talks only to this, so its tests stand a fake in.

/** The HUD's numbers each frame; NaN where there's no reading. */
export interface HudNumbers {
  power: number;
  cadence: number;
  heartRate: number;
  speed: number;
  distance: number;
  routeM: number;
  routeLength: number;
  elevation: number;
  grade: number;
  climbed: number;
  seconds: number;
  /** 0 ready, 1 riding, 2 finished. */
  phase: number;
  paused: number;
  worldReady: number;
  /** Bits by role (trainer, power, cadence, heart rate); bit 4 once the trainer granted control. */
  devices: number;
  manual: number;
}

/** The workout player as the engine's status gives it. */
export interface PlayerStatus {
  /** The workout's steps at the rider's FTP. */
  intervals: { kind: string; durationSec: number; lowWatts: number; highWatts: number; cadence?: number | null }[];
  currentIndex: number | null;
  timeLeftInInterval: number;
  timeLeft: number;
  targetWatts: number | null;
  ergWatts: number | null;
  nextTargetWatts: number | null;
  isFinished: boolean;
  totalSec: number;
}

/** The group of the pacer you're riding with or nearest, as the engine's status gives it. */
export interface PacerGroup {
  pacerId: number;
  name: string;
  country: string;
  wattsPerKg: number;
  riders: number;
  gapSeconds: number;
  isIn: boolean;
}

/** Time ridden in a pacer's group. */
export interface GroupTime {
  pacer: string;
  seconds: number;
}

export interface HostStatus {
  player?: PlayerStatus | null;
  isErg?: boolean;
  isRidingWorkout?: boolean;
  workoutPart?: { name: string } | null;
  intervalAverage?: number | null;
  pacerGroup?: PacerGroup | null;
  /** Everyone riding the island, you included. */
  ridingOnAeolia?: number | null;
  groupTimes?: GroupTime[];
}

export type HostEvent = { type: "started" } | { type: "cue"; cue: string } | { type: "finished"; summary: RideSummary | null } | { type: string };

/** The engine's finished ride: its activity (streams included), the session's load and compliance. */
export interface RideSummary {
  activity: {
    name: string;
    start: number;
    durationSec: number;
    movingSec?: number | null;
    distanceM?: number | null;
    elevationM?: number | null;
    avgPower?: number | null;
    normalizedPower?: number | null;
    avgHeartRate?: number | null;
    maxHeartRate?: number | null;
    avgCadence?: number | null;
    kilojoules?: number | null;
    streams?: Record<string, unknown> | null;
    laps: unknown[];
    tss?: number | null;
    meanMax?: { seconds: number; watts: number }[] | null;
    gearChanges?: unknown[] | null;
    powerSource?: unknown;
    devices?: unknown[] | null;
  };
  sessionTSS?: number | null;
  sessionID?: string | null;
  workoutID?: string | null;
  compliance?: unknown;
  segmentEfforts?: unknown[];
  groupTimes?: GroupTime[];
}

export const DEVICE_ROLES = [
  { role: 0, title: "Trainer" },
  { role: 1, title: "Power meter" },
  { role: 2, title: "Cadence" },
  { role: 3, title: "Heart rate" },
] as const;

export interface RideDriver {
  /** "WebGPU" or "WebGL2". */
  readonly backend: string;
  /** The share of the world round the start that's in, 0 to 1. */
  progress(): number;
  /** Why the world couldn't be built, if it couldn't. */
  worldError(): string | null;
  worldLoaded(): void;
  numbers(): HudNumbers | null;
  status(): HostStatus;
  events(): HostEvent[];
  command(command: Record<string, unknown>): void;
  setManual(watts: number, rpm: number): void;
  clearManual(): void;
  setCamera(mode: number): void;
  /** The route's height every `step` metres round a lap. */
  profile(step: number): number[];
  /** The finished ride's FIT file; empty when there's none. */
  fit(): Uint8Array;
  readonly bluetooth: {
    readonly available: boolean;
    connected(role: number): boolean;
    name(role: number): string | null;
    connect(role: number): Promise<void>;
    disconnect(role: number): void;
  };
  /** Called about ten times a second while the ride runs, for the HUD. */
  onTick: () => void;
  close(): void;
}
