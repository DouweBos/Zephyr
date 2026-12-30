// Workouts on their way out (PlannedWorkout.swift, DeliveryLedger.swift): a planned ride in absolute watts as the
// Worker sends it to Garmin and Zwift, the .zwo text Zwift reads, and the ledger that sends a replan only what changed.
import type { EngineContext } from "../core/context";
import type { PlannedSession, RideVariant, StepKind, WorkoutTemplate } from "../core/models";
import { CATEGORY_TITLES } from "../core/models";
import { formatFixed, int, round } from "../core/swift";
import { releasesTrainer, target } from "../library/notation";
import { stepsFor } from "../library/workout";

export interface PlannedWorkoutStep {
  kind: string;
  durationSec: number;
  targetWattsLow: number;
  targetWattsHigh: number;
  cadence?: number;
}

export interface PlannedWorkout {
  id: string;
  /** `YYYY-MM-DD`. */
  date: string;
  name: string;
  description: string;
  ftp: number;
  steps: PlannedWorkoutStep[];
}

export function deliveryKind(kind: StepKind): string {
  switch (kind) {
    case "warmup":
      return "warmup";
    case "recovery":
      return "recovery";
    case "cooldown":
      return "cooldown";
    default:
      return "active";
  }
}

const sessionVariant = (session: PlannedSession): RideVariant | undefined =>
  "ride" in session.kind ? session.kind.ride.variant : undefined;

export function plannedWorkout(
  ctx: EngineContext,
  session: PlannedSession,
  template: WorkoutTemplate,
  ftp: number,
  variant?: RideVariant,
): PlannedWorkout {
  const v = variant ?? sessionVariant(session) ?? "indoor";
  return {
    id: session.id,
    date: ctx.cal.day(session.date),
    name: template.name,
    description: template.summary,
    ftp: int(round(ftp)),
    steps: stepsFor(template, v).map((step) => {
      // 0 W is the Worker's open target: Garmin shows no power target and Zwift rides it free.
      const out: PlannedWorkoutStep = releasesTrainer(step)
        ? { kind: deliveryKind(step.kind), durationSec: step.durationSec, targetWattsLow: 0, targetWattsHigh: 0 }
        : {
            kind: deliveryKind(step.kind),
            durationSec: step.durationSec,
            targetWattsLow: int(round(Math.min(step.powerLow, step.powerHigh) * ftp)),
            targetWattsHigh: int(round(Math.max(step.powerLow, step.powerHigh) * ftp)),
          };
      if (step.cadence !== undefined) out.cadence = step.cadence;
      return out;
    }),
  };
}

export function plannedWorkoutDuration(workout: PlannedWorkout): number {
  let total = 0;
  for (const s of workout.steps) total += s.durationSec;
  return total;
}

function escape(text: string): string {
  return text.replaceAll("&", "&amp;").replaceAll("<", "&lt;").replaceAll(">", "&gt;").replaceAll('"', "&quot;");
}

const f = (value: number) => formatFixed(value, 3);

/** Zwift workout files (.zwo). Power is a fraction of FTP with `ftpOverride` set, so Zwift rides Zephyr's watts. */
export function zwoXML(template: WorkoutTemplate, ftp: number, variant: RideVariant = "indoor"): string {
  const lines = [
    "<workout_file>",
    "  <author>Zephyr</author>",
    `  <name>${escape(template.name)}</name>`,
    `  <description>${escape(template.summary)}</description>`,
    "  <sportType>bike</sportType>",
    `  <ftpOverride>${int(round(ftp))}</ftpOverride>`,
    `  <tags><tag name="${escape(CATEGORY_TITLES[template.category])}"/></tags>`,
    "  <workout>",
  ];
  for (const step of stepsFor(template, variant)) {
    const cadence = step.cadence !== undefined ? ` Cadence="${step.cadence}"` : "";
    const ramp = `Duration="${step.durationSec}" PowerLow="${f(step.powerLow)}" PowerHigh="${f(step.powerHigh)}"${cadence}`;
    let element: string;
    if (step.kind === "warmup") element = `Warmup ${ramp}`;
    else if (step.kind === "cooldown") element = `Cooldown ${ramp}`;
    else if (step.kind === "ramp") element = `Ramp ${ramp}`;
    else if (releasesTrainer(step)) element = `FreeRide Duration="${step.durationSec}"${cadence}`;
    else element = `SteadyState Duration="${step.durationSec}" Power="${f(target(step))}"${cadence}`;
    if (step.cues.length === 0) {
      lines.push(`    <${element}/>`);
      continue;
    }
    // Cues become Zwift's text events, timed from the start of their step.
    lines.push(`    <${element}>`);
    for (const cue of step.cues) lines.push(`      <textevent timeoffset="${cue.offsetSec}" message="${escape(cue.text)}"/>`);
    lines.push(`    </${element.split(" ")[0]}>`);
  }
  lines.push("  </workout>", "</workout_file>");
  return lines.join("\n") + "\n";
}

/** The planned ride's file in Zwift's workouts folder. */
export function zwoFileName(ctx: EngineContext, session: PlannedSession, template: WorkoutTemplate): string {
  const safe = template.name.replace(/[^A-Za-z0-9]+/g, "-");
  return `Zephyr-${ctx.cal.day(session.date)}-${safe}.zwo`;
}

export type ProviderID = "strava" | "garmin" | "zwift" | "intervals";

export interface WorkoutDeliveryResult {
  id: string;
  externalId?: string;
  status: "sent" | "unsupported" | "failed";
  message?: string;
}

/** What each destination last received for each planned ride, encoded as Swift encodes DeliveryLedger. */
export interface DeliveryLedger {
  sent: Partial<Record<string, Record<string, PlannedWorkout>>>;
}

export const emptyLedger = (): DeliveryLedger => ({ sent: {} });

function sameWorkout(a: PlannedWorkout, b: PlannedWorkout): boolean {
  return (
    a.id === b.id &&
    a.date === b.date &&
    a.name === b.name &&
    a.description === b.description &&
    a.ftp === b.ftp &&
    a.steps.length === b.steps.length &&
    a.steps.every((s, k) => {
      const t = b.steps[k]!;
      return (
        s.kind === t.kind &&
        s.durationSec === t.durationSec &&
        s.targetWattsLow === t.targetWattsLow &&
        s.targetWattsHigh === t.targetWattsHigh &&
        s.cadence === t.cadence
      );
    })
  );
}

/** The rides a destination hasn't received in this form: new ones, and ones moved or reworked since. */
export function changedWorkouts(ledger: DeliveryLedger, upcoming: readonly PlannedWorkout[], provider: ProviderID): PlannedWorkout[] {
  const known = ledger.sent[provider] ?? {};
  return upcoming.filter((w) => {
    const had = known[w.id];
    return had === undefined || !sameWorkout(had, w);
  });
}

/** Records what went through; rides no longer coming up are forgotten, so the ledger stays a week long. */
export function recordDelivery(
  ledger: DeliveryLedger,
  delivered: readonly PlannedWorkout[],
  results: readonly WorkoutDeliveryResult[],
  upcoming: readonly PlannedWorkout[],
  provider: ProviderID,
): DeliveryLedger {
  const ok = new Set(results.filter((r) => r.status === "sent").map((r) => r.id));
  const wanted = new Set(upcoming.map((w) => w.id));
  const known: Record<string, PlannedWorkout> = {};
  for (const [id, w] of Object.entries(ledger.sent[provider] ?? {})) if (wanted.has(id)) known[id] = w;
  for (const w of delivered) if (ok.has(w.id)) known[w.id] = w;
  return { sent: { ...ledger.sent, [provider]: known } };
}

export function forgetProvider(ledger: DeliveryLedger, provider: ProviderID): DeliveryLedger {
  const sent = { ...ledger.sent };
  delete sent[provider];
  return { sent };
}
