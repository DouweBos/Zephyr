import type { ActivityDetail } from "@zephyr/api";
import type { Equipment } from "../lib/engine";
import { kg, setText, variantFor } from "../lib/strength";
import { useCatalog } from "../stores/catalog";
import { field, useProfile } from "../stores/profile";

/** A logged strength session's sets, exercise by exercise, in the variant of where it was done. */
export function StrengthSets({ log }: { log: NonNullable<ActivityDetail["strength"]> }) {
  const library = useCatalog((s) => s.library);
  const profile = useProfile((s) => s.profile);
  const equipment = log.equipment ?? field<Equipment>(profile, "equipment", "home");
  const name = (id: string) => variantFor(library?.exercise(id), equipment)?.name ?? id;
  // Counted as the backend's strength summary counts them: completed sets of exercises not skipped.
  const done = log.exercises.filter((e) => !(e.skipped ?? false)).flatMap((e) => e.sets.filter((s) => s.completed));
  // Holds and carries count seconds, not reps, so they add no volume.
  const volume = log.exercises
    .filter((e) => !(e.skipped ?? false) && !(e.isTimed ?? false))
    .flatMap((e) => e.sets.filter((s) => s.completed))
    .reduce((sum, s) => sum + s.reps * s.weightKg, 0);
  return (
    <section className="card stack" aria-label="Sets">
      <h2>Sets</h2>
      <ol className="steps">
        {log.exercises.map((e, i) => {
          const sets = e.sets.filter((s) => s.completed);
          return (
            <li key={`${e.exerciseID}-${i}`} style={{ gridTemplateColumns: "1fr auto" }}>
              <span>
                <strong>{name(e.exerciseID)}</strong>
                {e.replaces ? <div className="secondary small">for {name(e.replaces)}</div> : null}
              </span>
              <span className="mono" style={{ textAlign: "right" }}>
                {e.skipped ? (
                  <span className="secondary">Skipped</span>
                ) : sets.length === 0 ? (
                  <span className="secondary">No sets</span>
                ) : (
                  sets.map((s) => <div key={s.id}>{setText(s, e.isTimed ?? false)}</div>)
                )}
              </span>
            </li>
          );
        })}
      </ol>
      <p className="secondary small mono">
        {done.length} {done.length === 1 ? "set" : "sets"} done{volume > 0 ? ` · ${kg(Math.round(volume))} volume` : ""}
      </p>
    </section>
  );
}
