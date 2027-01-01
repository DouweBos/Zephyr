import { useSession } from "../auth/session";
import type { Equipment, StrengthFocus } from "../lib/engine";
import { minutes } from "../lib/format";
import type { ServedLibrary, ServedStrengthSession } from "../lib/library";
import { Link } from "../lib/Link";
import { navigate, useRoute } from "../lib/router";
import {
  EQUIPMENTS,
  FOCUS_TITLES,
  LENGTH_TITLES,
  type LengthFilter,
  PATTERN_TITLES,
  PATTERNS,
  STRENGTH_FOCUSES,
  equipmentParam,
  fitsEquipment,
  fitsLength,
  sessionSets,
  variantFor,
} from "../lib/strength";
import { Empty } from "../shell/states";
import { field, useProfile } from "../stores/profile";
import { EQUIPMENT_TITLES, Segmented } from "../ui/fields";
import { PATTERN_ICONS, STRENGTH_FOCUS_ICONS, StrengthIcon } from "../ui/icons";

/** Where the rider trains, from the URL once picked, else the profile (home signed out, as elsewhere). */
export function useChosenEquipment(): Equipment {
  const { query } = useRoute();
  const signedIn = useSession((s) => s.status === "signedIn");
  const profile = useProfile((s) => s.profile);
  return equipmentParam(query.get("equipment")) ?? (signedIn ? field<Equipment>(profile, "equipment", "home") : "home");
}

/** The Library's strength section: sessions or exercises, filtered by equipment, length and focus, kept in the URL. */
export function StrengthLibrary({ library }: { library: ServedLibrary }) {
  const { query } = useRoute();
  const equipment = useChosenEquipment();
  const view = query.get("view") === "exercises" ? "exercises" : "sessions";
  const length = (Object.keys(LENGTH_TITLES).includes(query.get("length") ?? "") ? query.get("length") : "any") as LengthFilter;
  const focus = (STRENGTH_FOCUSES as string[]).includes(query.get("focus") ?? "") ? (query.get("focus") as StrengthFocus) : null;
  const set = (patch: Record<string, string | null>) => {
    const next = new URLSearchParams(query);
    next.set("section", "strength");
    for (const [k, v] of Object.entries(patch)) {
      if (v === null) next.delete(k);
      else next.set(k, v);
    }
    navigate(`/library?${next}`, { replace: true });
  };

  return (
    <div className="stack">
      <Segmented
        label="Sessions or exercises"
        value={view}
        options={[
          { value: "sessions", title: "Sessions" },
          { value: "exercises", title: "Exercises" },
        ]}
        onChange={(v) => set({ view: v === "sessions" ? null : v })}
      />
      <ChipRow label="Equipment" value={equipment} options={EQUIPMENTS.map((e) => ({ value: e, title: EQUIPMENT_TITLES[e] }))} onChange={(v) => set({ equipment: v })} />
      {view === "sessions" ? (
        <>
          <ChipRow
            label="Length"
            value={length}
            options={(Object.keys(LENGTH_TITLES) as LengthFilter[]).map((l) => ({ value: l, title: LENGTH_TITLES[l] }))}
            onChange={(v) => set({ length: v === "any" ? null : v })}
          />
          <ChipRow
            label="Focus"
            value={focus ?? "all"}
            options={[{ value: "all", title: "All" }, ...STRENGTH_FOCUSES.map((f) => ({ value: f, title: FOCUS_TITLES[f] }))]}
            onChange={(v) => set({ focus: v === "all" ? null : v })}
          />
          <Sessions
            sessions={library.catalog.strengthSessions.filter(
              (s) => fitsEquipment(s, equipment) && fitsLength(s.durationMinutes, length) && (!focus || s.focus === focus),
            )}
            equipment={equipment}
            clear={() => set({ length: null, focus: null })}
          />
        </>
      ) : (
        <Exercises library={library} equipment={equipment} />
      )}
    </div>
  );
}

function ChipRow<T extends string>({ label, value, options, onChange }: { label: string; value: T; options: { value: T; title: string }[]; onChange: (v: T) => void }) {
  return (
    <div className="chips" role="group" aria-label={label}>
      {options.map((o) => (
        <button key={o.value} type="button" className="chip" aria-pressed={o.value === value} onClick={() => onChange(o.value)}>
          {o.title}
        </button>
      ))}
    </div>
  );
}

function Sessions({ sessions, equipment, clear }: { sessions: ServedStrengthSession[]; equipment: Equipment; clear: () => void }) {
  if (sessions.length === 0) {
    return (
      <Empty icon={<StrengthIcon size={28} className="secondary" aria-hidden="true" />} title="No sessions match">
        <button type="button" className="button button-secondary" onClick={clear}>
          Clear filters
        </button>
      </Empty>
    );
  }
  return (
    <>
      <h2 className="section-title">
        {sessions.length} {sessions.length === 1 ? "session" : "sessions"}
      </h2>
      <div className="panel">
        {sessions.map((s) => {
          const Icon = STRENGTH_FOCUS_ICONS[s.focus] ?? StrengthIcon;
          return (
            <Link key={s.id} to={`/library/strength/${encodeURIComponent(s.id)}?equipment=${equipment}`} className="form-row card-link">
              <Icon size={18} style={{ color: "var(--accent)", flex: "none" }} aria-hidden="true" />
              <span className="grow">
                <strong>{s.name}</strong>
                <div className="secondary small">
                  <span className="mono">
                    {minutes(s.durationMinutes)} · {sessionSets(s)} sets
                  </span>{" "}
                  · {FOCUS_TITLES[s.focus]}
                </div>
                <div className="secondary small">{s.summary}</div>
                {s.novice || s.equipment?.includes("none") ? (
                  <div className="row wrap" style={{ gap: 6, marginTop: 4 }}>
                    {s.novice ? <span className="chip static small">New to lifting</span> : null}
                    {s.equipment?.includes("none") ? <span className="chip static small">Bodyweight</span> : null}
                  </div>
                ) : null}
              </span>
            </Link>
          );
        })}
      </div>
    </>
  );
}

function Exercises({ library, equipment }: { library: ServedLibrary; equipment: Equipment }) {
  const exercises = library.catalog.exercises;
  return (
    <>
      <h2 className="section-title">{exercises.length} exercises</h2>
      {PATTERNS.map((pattern) => {
        const group = exercises.filter((e) => e.pattern === pattern);
        if (group.length === 0) return null;
        const Icon = PATTERN_ICONS[pattern] ?? StrengthIcon;
        return (
          <section key={pattern} className="stack" style={{ gap: 6 }} aria-label={PATTERN_TITLES[pattern]}>
            <h3 className="secondary small">{PATTERN_TITLES[pattern]}</h3>
            <div className="panel">
              {group.map((e) => (
                <Link key={e.id} to={`/library/exercises/${encodeURIComponent(e.id)}?equipment=${equipment}`} className="form-row card-link">
                  <Icon size={18} style={{ color: "var(--accent)", flex: "none" }} aria-hidden="true" />
                  <span className="grow">
                    <strong>{variantFor(e, equipment)?.name ?? e.id}</strong>
                  </span>
                </Link>
              ))}
            </div>
          </section>
        );
      })}
    </>
  );
}
