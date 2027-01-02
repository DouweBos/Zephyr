// Every structured ride Zephyr can plan, built from the catalog (WorkoutLibrary.swift and StrengthLibrary.swift). The
// Swift library is a global; here it's a value the caller holds, so one rider's custom workouts never reach another's.
import type {
  Catalog,
  CatalogWorkout,
  Exercise,
  StrengthPhase,
  StrengthSessionTemplate,
  WorkoutCategory,
  WorkoutTemplate,
} from "../core/models";
import { minBy, sortedBy } from "../core/swift";
import { parseNotation } from "./notation";
import { durationMinutes, durationSec, makeTemplate, otherLengths } from "./workout";

/** Whether extra lengths are derived; nil picks the default for the category. */
export function derivesLengths(entry: CatalogWorkout): boolean {
  return (
    entry.scales ??
    (entry.family === undefined &&
      entry.test === undefined &&
      entry.longRide !== true &&
      !["recovery", "endurance", "test"].includes(entry.category))
  );
}

export class Library {
  readonly all: WorkoutTemplate[];
  /** One template per workout, the length closest to an hour, in library order. */
  readonly families: WorkoutTemplate[];
  readonly catalog: Catalog;
  private readonly byID: Map<string, WorkoutTemplate> = new Map();
  private readonly byFamily: Map<string, WorkoutTemplate[]> = new Map();
  private readonly exercisesByID: Map<string, Exercise> = new Map();
  private readonly sessionsByID: Map<string, StrengthSessionTemplate> = new Map();
  private readonly custom = new Map<string, WorkoutTemplate>();

  /**
   * The catalog's library, or a new one sharing `from`'s parsed catalog with custom workouts of its own: parsing and
   * scoring every length takes a request's worth of time, and a rider's library differs only in their own workouts.
   */
  constructor(from: Catalog | Library) {
    if (from instanceof Library) {
      this.catalog = from.catalog;
      this.all = from.all;
      this.families = from.families;
      this.byID = from.byID;
      this.byFamily = from.byFamily;
      this.exercisesByID = from.exercisesByID;
      this.sessionsByID = from.sessionsByID;
      return;
    }
    const catalog = from;
    this.catalog = catalog;
    const base: [WorkoutTemplate, boolean][] = [];
    for (const entry of catalog.workouts) {
      let steps;
      try {
        steps = parseNotation(entry.notation);
      } catch {
        continue;
      }
      const t = makeTemplate({
        id: entry.id,
        name: entry.name,
        category: entry.category,
        summary: entry.summary,
        steps,
        family: entry.family,
        test: entry.test,
        isLongRide: entry.longRide ?? false,
      });
      base.push([t, derivesLengths(entry)]);
    }
    this.all = base.flatMap(([t, scales]) => (scales ? [t, ...otherLengths(t)] : [t]));
    for (const t of this.all) if (!this.byID.has(t.id)) this.byID.set(t.id, t);
    for (const t of this.all) {
      const list = this.byFamily.get(t.family) ?? [];
      list.push(t);
      this.byFamily.set(t.family, list);
    }
    for (const [family, list] of this.byFamily) {
      this.byFamily.set(
        family,
        sortedBy(list, (a, b) => durationSec(a) < durationSec(b)),
      );
    }
    const seen = new Set<string>();
    const families: WorkoutTemplate[] = [];
    for (const t of this.all) {
      if (seen.has(t.family)) continue;
      seen.add(t.family);
      const pick = minBy(
        this.byFamily.get(t.family) ?? [],
        (a, b) => Math.abs(durationMinutes(a) - 60) < Math.abs(durationMinutes(b) - 60),
      );
      if (pick) families.push(pick);
    }
    this.families = families;
    for (const e of catalog.exercises) if (!this.exercisesByID.has(e.id)) this.exercisesByID.set(e.id, e);
    for (const s of catalog.strengthSessions) if (!this.sessionsByID.has(s.id)) this.sessionsByID.set(s.id, s);
  }

  get version(): string {
    return this.catalog.version;
  }

  get isLoaded(): boolean {
    return this.all.length > 0;
  }

  template(id: string): WorkoutTemplate | undefined {
    return this.byID.get(id) ?? this.custom.get(id);
  }

  /** Adds or replaces the rider's own workouts: found by id like any other, never picked by the planner. */
  register(templates: readonly WorkoutTemplate[]): this {
    for (const t of templates) this.custom.set(t.id, t);
    return this;
  }

  unregister(id: string): void {
    this.custom.delete(id);
  }

  templates(category: WorkoutCategory): WorkoutTemplate[] {
    return this.all.filter((t) => t.category === category);
  }

  /** Every length of a workout, shortest first. */
  lengths(family: string): WorkoutTemplate[] {
    return this.byFamily.get(family) ?? [];
  }

  // Strength

  get exercises(): Exercise[] {
    return this.catalog.exercises;
  }

  get strengthSessions(): StrengthSessionTemplate[] {
    return this.catalog.strengthSessions;
  }

  exercise(id: string): Exercise | undefined {
    return this.exercisesByID.get(id);
  }

  strengthSession(id: string): StrengthSessionTemplate | undefined {
    return this.sessionsByID.get(id);
  }

  /** The phase's sessions for riders past the novice ones. */
  strengthSessionsFor(phase: StrengthPhase): StrengthSessionTemplate[] {
    return this.strengthSessions.filter((s) => s.phase === phase && !(s.novice ?? false));
  }

  /** Sessions for riders new to lifting: 8–12 reps, no jumps. */
  get noviceSessions(): StrengthSessionTemplate[] {
    return this.strengthSessions.filter((s) => s.novice ?? false);
  }
}
