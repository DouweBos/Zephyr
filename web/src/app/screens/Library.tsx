import { type DragEvent, useEffect, useRef, useState } from "react";
import type { WorkoutImportView } from "@zephyr/api";
import { FileUp, Plus, Search, TriangleAlert, User } from "lucide-react";
import { useSession } from "../auth/session";
import { api, failureText } from "../lib/api";
import { CATEGORY_TITLES, WORKOUT_CATEGORIES } from "../lib/engine";
import type { ServedWorkout } from "../lib/library";
import { minutes } from "../lib/format";
import { Link } from "../lib/Link";
import { navigate, useRoute } from "../lib/router";
import { Failure, Page, Skeleton } from "../shell/states";
import { useCatalog } from "../stores/catalog";
import { useWorkouts } from "../stores/workouts";
import { Segmented } from "../ui/fields";
import { CATEGORY_ICONS, CATEGORY_ZONES, zoneColor } from "../ui/icons";
import { StrengthLibrary } from "./StrengthLibrary";
import { setImportedDraft } from "./WorkoutBuilder";

/** The Rides / Strength picker; the section lives in the URL so a detail's Back returns to it. */
function SectionPicker({ strength }: { strength: boolean }) {
  return (
    <Segmented
      label="Rides or strength"
      value={strength ? "strength" : "rides"}
      options={[
        { value: "rides", title: "Rides" },
        { value: "strength", title: "Strength" },
      ]}
      onChange={(v) => navigate(v === "strength" ? "/library?section=strength" : "/library", { replace: true })}
    />
  );
}

export function Library() {
  const { query } = useRoute();
  const strength = query.get("section") === "strength";
  const { library, error, load } = useCatalog();
  const signedIn = useSession((s) => s.status === "signedIn");
  const { workouts, load: loadWorkouts } = useWorkouts();
  const [chip, setChip] = useState<string>("all");
  const [search, setSearch] = useState("");
  const [importError, setImportError] = useState<string | null>(null);
  const [importing, setImporting] = useState(false);
  const file = useRef<HTMLInputElement>(null);
  // Back on the list, any imported draft has been used or dropped.
  useEffect(() => setImportedDraft(null), []);
  useEffect(() => {
    if (signedIn && !workouts) void loadWorkouts();
  }, [signedIn, workouts, loadWorkouts]);

  const importFile = async (f: File) => {
    setImporting(true);
    setImportError(null);
    try {
      const draft = await api<WorkoutImportView>(`/workouts/import?fileName=${encodeURIComponent(f.name)}`, {
        method: "POST",
        raw: { data: await f.arrayBuffer(), type: "application/octet-stream" },
      });
      setImportedDraft(draft);
      navigate("/library/new");
    } catch (err) {
      setImportError(failureText(err));
    } finally {
      setImporting(false);
    }
  };
  const onDrop = (e: DragEvent) => {
    e.preventDefault();
    const f = e.dataTransfer.files[0];
    if (f && signedIn) void importFile(f);
  };

  const actions = signedIn ? (
    <>
      <button type="button" className="button button-secondary button-small" onClick={() => file.current?.click()} disabled={importing} aria-busy={importing}>
        <FileUp size={16} aria-hidden="true" /> Import workout
      </button>
      <Link to="/library/new" className="button button-primary button-small">
        <Plus size={16} aria-hidden="true" /> New workout
      </Link>
      <input ref={file} type="file" accept=".zwo,.erg,.mrc,.fit" hidden onChange={(e) => e.target.files?.[0] && void importFile(e.target.files[0])} />
    </>
  ) : undefined;

  if (!library) {
    return (
      <Page title="Library" actions={strength ? undefined : actions}>
        <SectionPicker strength={strength} />
        {error ? <Failure message="Workouts need a connection." retry={() => void load()} /> : <Skeleton height={64} count={6} />}
      </Page>
    );
  }
  if (strength) {
    return (
      <Page title="Library">
        <SectionPicker strength />
        <StrengthLibrary library={library} />
      </Page>
    );
  }
  const q = search.trim().toLowerCase();
  const matches = (t: ServedWorkout) => (chip === "all" || t.category === chip) && (!q || t.name.toLowerCase().includes(q) || t.summary.toLowerCase().includes(q));
  const yours = (workouts ?? []).filter((w) => !q || w.name.toLowerCase().includes(q));
  const families = library.families.filter(matches);
  const chips = ["all", ...(signedIn ? ["yours"] : []), ...WORKOUT_CATEGORIES.filter((c) => library.families.some((t) => t.category === c))];

  return (
    <Page title="Library" actions={actions}>
      <SectionPicker strength={false} />
      <div onDragOver={(e) => signedIn && e.preventDefault()} onDrop={onDrop} className="stack">
        <label className="row input" style={{ padding: "6px 12px" }}>
          <Search size={16} className="secondary" aria-hidden="true" />
          <input
            type="search"
            placeholder="Search workouts"
            aria-label="Search workouts"
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            style={{ border: 0, background: "transparent", font: "inherit", color: "inherit", outline: "none", flex: 1, minWidth: 0 }}
          />
        </label>
        <div className="chips" role="group" aria-label="Categories">
          {chips.map((c) => (
            <button key={c} type="button" className="chip" aria-pressed={chip === c} onClick={() => setChip(c)}>
              {c === "all" ? "All" : c === "yours" ? "Your workouts" : CATEGORY_TITLES[c as keyof typeof CATEGORY_TITLES]}
            </button>
          ))}
        </div>
        {importError ? (
          <div className="banner tone-danger" role="alert">
            <TriangleAlert size={18} aria-hidden="true" />
            <span>{importError}</span>
          </div>
        ) : null}
        {signedIn && (chip === "all" || chip === "yours") && yours.length > 0 ? (
          <>
            <h2 className="section-title">Your workouts</h2>
            <div className="panel">
              {yours.map((w) => {
                const t = library.template(w.id);
                return (
                  <Link key={w.id} to={`/library/yours/${encodeURIComponent(w.id)}`} className="form-row card-link">
                    <User size={18} className="secondary" aria-hidden="true" />
                    <span className="grow">
                      <strong>{w.name}</strong>
                      {t ? <div className="secondary small mono">{minutes(t.indoor.durationSec / 60)} · {Math.round(t.indoor.tss)} TSS</div> : null}
                    </span>
                  </Link>
                );
              })}
            </div>
          </>
        ) : null}
        {chip !== "yours" ? (
          <>
            <h2 className="section-title">Catalog</h2>
            <div className="panel">
              {families.length === 0 ? <p className="form-row secondary">No workouts match.</p> : null}
              {families.map((t) => {
                const Icon = CATEGORY_ICONS[t.category] ?? CATEGORY_ICONS.endurance!;
                const color = zoneColor(CATEGORY_ZONES[t.category] ?? 2);
                return (
                  <Link key={t.id} to={`/library/${encodeURIComponent(t.id)}`} className="form-row card-link">
                    <Icon size={18} style={{ color, flex: "none" }} aria-hidden="true" />
                    <span className="grow">
                      <strong>{t.name}</strong>
                      <div className="secondary small">{t.summary}</div>
                    </span>
                    <span className="secondary small mono" style={{ flex: "none" }}>
                      {minutes(t.indoor.durationSec / 60)}
                    </span>
                  </Link>
                );
              })}
            </div>
          </>
        ) : null}
      </div>
    </Page>
  );
}
