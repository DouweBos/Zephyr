// The served catalog as the web reads it: every workout already expanded by the backend, found by id.
import type { CustomWorkoutView, ServedCatalog, ServedWorkout } from "@zephyr/api";
import type { Exercise } from "./engine";

export type { ServedStep, ServedWorkout } from "@zephyr/api";

/** A strength session with the length and load the backend worked out. */
export type ServedStrengthSession = ServedCatalog["strengthSessions"][number];

export class ServedLibrary {
  private readonly byId = new Map<string, ServedWorkout>();
  private readonly custom = new Map<string, ServedWorkout>();
  private readonly sessions = new Map<string, ServedStrengthSession>();
  /** One workout per family, the length closest to an hour, in library order. */
  readonly families: ServedWorkout[];

  constructor(readonly catalog: ServedCatalog) {
    for (const w of catalog.workouts) if (!this.byId.has(w.id)) this.byId.set(w.id, w);
    for (const s of catalog.strengthSessions) this.sessions.set(s.id, s);
    this.families = catalog.families.flatMap((id) => this.byId.get(id) ?? []);
  }

  template(id: string): ServedWorkout | undefined {
    return this.byId.get(id) ?? this.custom.get(id);
  }

  /** Every length of a workout, shortest first. */
  lengths(family: string): ServedWorkout[] {
    return this.catalog.workouts.filter((w) => w.family === family).sort((a, b) => a.outdoor.durationSec - b.outdoor.durationSec);
  }

  exercise(id: string): Exercise | undefined {
    return this.catalog.exercises.find((e) => e.id === id);
  }

  strengthSession(id: string): ServedStrengthSession | undefined {
    return this.sessions.get(id);
  }

  /** The strength sessions that have an exercise, in catalog order. */
  sessionsUsing(exerciseID: string): ServedStrengthSession[] {
    return this.catalog.strengthSessions.filter((s) => s.exercises.some((p) => p.exerciseID === exerciseID));
  }

  /** The rider's own workouts, as the backend expanded them. */
  register(workouts: readonly CustomWorkoutView[]): this {
    for (const w of workouts) if (w.template) this.custom.set(w.id, w.template);
    return this;
  }
}
