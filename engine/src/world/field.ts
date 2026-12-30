// An event's field, drawn from the same roster as the lobby, so the riders in a race or group ride are people you
// also meet riding on Aeolia. The backend answers it beside each event (`field`); the same event and field seed give
// the same field to everyone.
import { u64 } from "../core/swift";
import type { RideEventKind } from "../events/rideEvent";
import { SeededRandom } from "../events/schedule";
import { type Habit, type Person, people } from "./people";

export interface FieldRider {
  id: number;
  name: string;
  country: string;
  kg: number;
  wattsPerKg: number;
  build: number;
  kit: number;
  habit: Habit;
}

export interface FieldEvent {
  id: string;
  kind: RideEventKind;
  fieldSize: number;
  band?: [number, number];
}

const REFERENCE_DATE_MS = Date.UTC(2001, 0, 1);

/** The day an event's field is drawn from: days since 2001 at its start, as sign-ups answer it. */
export function fieldSeed(start: string): number {
  return Math.floor((Date.parse(start) - REFERENCE_DATE_MS) / 86_400_000);
}

/** FNV-1a over the event's id, so each event of a day draws its own field. */
function hash(text: string): bigint {
  let h = 0xcbf29ce484222325n;
  for (let i = 0; i < text.length; i++) h = u64.mul(h ^ BigInt(text.charCodeAt(i) & 0xff), 0x100000001b3n);
  return h;
}

/** How likely `p` is to sign up: a group ride's riders sit near its band, races take the stronger, hammers skip workouts. */
function suits(p: Person, e: FieldEvent): number {
  switch (e.kind) {
    case "groupRide": {
      const [low, high] = e.band ?? [1.5, 2.5];
      const gap = p.wattsPerKg < low ? low - p.wattsPerKg : Math.max(0, p.wattsPerKg - high * 1.25);
      return 1 / (1 + gap * gap * 8);
    }
    case "race":
      return (p.habit === "hammer" || p.habit === "sprinter" ? 2 : 1) * (0.4 + p.wattsPerKg / 4.5);
    case "groupWorkout":
      return p.habit === "hammer" ? 0.3 : 1;
  }
}

/** `event.fieldSize` people from the roster who signed up for `event`; `fieldSeed` is the sign-up's (days since 2001). */
export function eventField(event: FieldEvent, fieldSeed: number): FieldRider[] {
  const random = new SeededRandom(u64.mul(u64.from(fieldSeed), 0x9e3779b97f4a7c15n) ^ hash(event.id));
  const pool = people().map((p) => ({ p, weight: suits(p, event) }));
  const field: FieldRider[] = [];
  for (let k = 0; k < event.fieldSize && pool.length > 0; k++) {
    const total = pool.reduce((s, c) => s + c.weight, 0);
    let roll = random.doubleHalfOpen(0, total);
    let at = pool.findIndex((c) => (roll -= c.weight) < 0);
    if (at < 0) at = pool.length - 1;
    const { p } = pool.splice(at, 1)[0]!;
    field.push({ id: p.id, name: p.name, country: p.country, kg: p.kg, wattsPerKg: p.wattsPerKg, build: p.build, kit: p.kit, habit: p.habit });
  }
  return field;
}
