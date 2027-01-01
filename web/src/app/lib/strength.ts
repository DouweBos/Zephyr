// The strength library's titles and filters, as the apps name them; lengths and loads come served, never worked out here.
import type { Equipment, Exercise, ExerciseVariant, MovementPattern, StrengthFocus, StrengthPhase, StrengthPrescription } from "./engine";
import type { ServedStrengthSession } from "./library";

export const EQUIPMENTS: Equipment[] = ["gym", "home", "none"];

export const FOCUS_TITLES: Record<StrengthFocus, string> = {
  wholeBody: "Whole body",
  lowerBody: "Lower body",
  upperBody: "Upper body",
  posteriorChain: "Posterior chain",
  power: "Power",
  core: "Core",
  mobility: "Mobility",
};
export const STRENGTH_FOCUSES = Object.keys(FOCUS_TITLES) as StrengthFocus[];

export const PHASE_TITLES: Record<StrengthPhase, string> = { foundation: "Foundation", maintenance: "Maintenance", mobility: "Mobility" };

/** In the order the exercises list groups them: legs, pushes and pulls, the trunk, then the rest. */
export const PATTERN_TITLES: Record<MovementPattern, string> = {
  squat: "Squat",
  hinge: "Hinge",
  lunge: "Lunge",
  stepUp: "Step-up",
  horizontalPush: "Horizontal push",
  verticalPush: "Vertical push",
  horizontalPull: "Horizontal pull",
  verticalPull: "Vertical pull",
  carry: "Carry",
  antiExtension: "Anti-extension",
  antiRotation: "Anti-rotation",
  antiLateralFlexion: "Anti-side bend",
  rotation: "Rotation",
  hip: "Hips & glutes",
  calf: "Calves",
  upperBack: "Upper back",
  grip: "Grip",
  plyometric: "Power",
  mobility: "Mobility",
};
export const PATTERNS = Object.keys(PATTERN_TITLES) as MovementPattern[];

export type LengthFilter = "any" | "short" | "medium" | "long";
export const LENGTH_TITLES: Record<LengthFilter, string> = { any: "Any length", short: "Up to 30 min", medium: "30–40 min", long: "Over 40 min" };

export function fitsLength(minutes: number, length: LengthFilter): boolean {
  if (length === "short") return minutes <= 30;
  if (length === "medium") return minutes > 30 && minutes <= 40;
  if (length === "long") return minutes > 40;
  return true;
}

/** A session written for one kind of equipment (bodyweight) lists only under it; the rest suit any. */
export function fitsEquipment(session: ServedStrengthSession, equipment: Equipment): boolean {
  return !session.equipment || session.equipment.includes(equipment);
}

/** The equipment a session's exercises read in: the one chosen, unless the session was written for another. */
export function sessionEquipment(session: ServedStrengthSession, chosen: Equipment): Equipment {
  return fitsEquipment(session, chosen) ? chosen : session.equipment![0]!;
}

export function variantFor(exercise: Exercise | undefined, equipment: Equipment): ExerciseVariant | undefined {
  return exercise?.variants[equipment] ?? exercise?.variants.none;
}

export function sessionSets(session: ServedStrengthSession): number {
  return session.exercises.reduce((n, p) => n + p.sets, 0);
}

/** "4 × 6", or "2 × 45 s" for a hold. */
export function prescriptionText(p: StrengthPrescription): string {
  return `${p.sets} × ${p.reps}${p.isTimed ? " s" : ""}`;
}

/** One set as done: "8 × 22.5 kg", "8 reps" unloaded, "45 s" for a hold. */
export function setText(set: { reps: number; weightKg: number }, isTimed: boolean): string {
  if (isTimed) return `${set.reps} s`;
  return set.weightKg > 0 ? `${set.reps} × ${kg(set.weightKg)}` : `${set.reps} reps`;
}

export function kg(weight: number): string {
  return `${Number.isInteger(weight) ? weight : weight.toFixed(1)} kg`;
}

export function equipmentParam(value: string | null): Equipment | null {
  return value && (EQUIPMENTS as string[]).includes(value) ? (value as Equipment) : null;
}
