import { useEffect, useState } from "react";
import type { WorkoutImportView, WorkoutPreview } from "@zephyr/api";
import { Info, Loader2, Trash2, TriangleAlert } from "lucide-react";
import { ApiError, api, failureText } from "../lib/api";
import { clock } from "../lib/format";
import { navigate, useRoute } from "../lib/router";
import { Empty, Page, Skeleton } from "../shell/states";
import { toast } from "../stores/toast";
import { useToday } from "../stores/views";
import { newWorkoutId, useWorkouts } from "../stores/workouts";
import { ZoneBars } from "../ui/charts";
import { Metric } from "../ui/TodayCards";
import { StepList, WorkoutProfile } from "../ui/WorkoutProfile";

let imported: WorkoutImportView | null = null;
/** A parsed file waiting for the builder: it opens as a draft, not yet saved. */
export function setImportedDraft(draft: WorkoutImportView | null): void {
  imported = draft;
}

const EXAMPLE = "wu10 3x(12@88-93, 5@55) cd8";

/** New, imported or your own workout in workout notation, with load and profile previewed by the backend. */
export function WorkoutBuilder() {
  const { pattern, params } = useRoute();
  const { workouts, load } = useWorkouts();
  const editing = pattern === "/library/yours/:id";
  useEffect(() => {
    if (editing && !workouts) void load();
  }, [editing, workouts, load]);
  if (editing && !workouts) return <Skeleton count={2} />;
  const existing = editing ? workouts?.find((w) => w.id === params.id) : undefined;
  if (editing && !existing) {
    return (
      <Page title="Workout">
        <Empty icon={null} title="Workout not found" />
      </Page>
    );
  }
  const draft = !editing ? imported : null;
  return <Builder id={existing?.id ?? draft?.workout.id ?? newWorkoutId()} initial={existing ?? draft?.workout} importNotes={draft?.notes} isNew={!editing} />;
}

function Builder({ id, initial, importNotes, isNew }: { id: string; initial?: { name: string; notation: string; notes: string }; importNotes?: string[]; isNew: boolean }) {
  const { save, remove } = useWorkouts();
  const ftp = useToday((s) => s.data?.ftp);
  const [name, setName] = useState(initial?.name ?? "");
  const [notation, setNotation] = useState(initial?.notation ?? "");
  const [notes, setNotes] = useState(initial?.notes ?? "");
  const [preview, setPreview] = useState<WorkoutPreview | null>(null);
  const [refusal, setRefusal] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    if (!useToday.getState().data) void useToday.getState().load({ silent: true });
  }, []);
  useEffect(() => {
    if (!notation.trim()) {
      setPreview(null);
      setRefusal(null);
      return;
    }
    const timer = setTimeout(() => {
      api<WorkoutPreview>("/workouts/preview", { method: "POST", body: { name: name || "Draft", notation } })
        .then((p) => {
          setPreview(p);
          setRefusal(null);
        })
        .catch((err) => {
          setPreview(null);
          setRefusal(err instanceof ApiError && err.reason ? err.reason : failureText(err));
        });
    }, 400);
    return () => clearTimeout(timer);
  }, [notation, name]);

  const onSave = async () => {
    setSaving(true);
    const saved = await save(id, { name: name.trim(), notation, notes });
    setSaving(false);
    if (saved) {
      toast("Saved to your workouts.", "success");
      navigate("/library");
    }
  };
  const onDelete = async () => {
    if (!window.confirm(`Delete “${name}”?`)) return;
    if (await remove(id)) navigate("/library");
  };

  const actions = (
    <>
      {!isNew ? (
        <button type="button" className="button button-danger button-small" onClick={() => void onDelete()}>
          <Trash2 size={16} aria-hidden="true" /> Delete
        </button>
      ) : null}
      <button type="button" className="button button-primary button-small" disabled={!name.trim() || !preview || saving} onClick={() => void onSave()} aria-busy={saving}>
        {saving ? <Loader2 size={16} className="spin" aria-hidden="true" /> : null}
        Save
      </button>
    </>
  );
  return (
    <Page title={isNew ? "New workout" : name || "Your workout"} actions={actions}>
      {importNotes && importNotes.length > 0 ? (
        <div className="banner tone-accent">
          <Info size={18} aria-hidden="true" />
          <div>{importNotes.map((n) => <p key={n}>{n}</p>)}</div>
        </div>
      ) : null}
      <section className="card stack">
        <label className="field">
          <span className="field-label">Name</span>
          <input className="input" value={name} onChange={(e) => setName(e.target.value)} maxLength={200} />
        </label>
        <div className="field">
          <label className="field-label" htmlFor="notation">
            Workout
          </label>
          <textarea id="notation" className="input" value={notation} onChange={(e) => setNotation(e.target.value)} placeholder={EXAMPLE} spellCheck={false} aria-describedby="notation-help" />
          <span id="notation-help" className="secondary tiny">
            Minutes@%FTP, repeats as 3x(…): {EXAMPLE}
          </span>
        </div>
        <label className="field">
          <span className="field-label">Notes</span>
          <textarea className="input" value={notes} onChange={(e) => setNotes(e.target.value)} style={{ minHeight: 64, fontFamily: "inherit" }} maxLength={5000} />
        </label>
      </section>
      {refusal ? (
        <div className="banner tone-danger" role="alert">
          <TriangleAlert size={18} aria-hidden="true" />
          <span>{refusal}</span>
        </div>
      ) : null}
      {preview ? (
        <section className="card stack" aria-label="Preview">
          <div className="metrics">
            <Metric value={preview.kindTitle} label="Kind" />
            <Metric value={clock(preview.durationSec)} label="Duration" />
            <Metric value={String(Math.round(preview.tss))} label="TSS" />
            <Metric value={preview.intensityFactor.toFixed(2)} label="Intensity factor" />
          </div>
          <WorkoutProfile steps={preview.workout.indoor.steps} ftp={ftp} />
          <StepList steps={preview.workout.indoor.steps} ftp={ftp} />
          <ZoneBars seconds={preview.zoneSeconds} />
        </section>
      ) : null}
    </Page>
  );
}
