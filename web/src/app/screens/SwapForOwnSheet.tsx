import { useEffect } from "react";
import { Plus } from "lucide-react";
import { Link } from "../lib/Link";
import { Sheet } from "../shell/Sheet";
import { usePlan } from "../stores/plan";
import { useWorkouts } from "../stores/workouts";

/** Pick one of your own workouts to ride instead; the planner checks it fits the day. */
export function SwapForOwnSheet({ sessionId, onClose }: { sessionId: string; onClose: () => void }) {
  const { workouts, load, loading } = useWorkouts();
  const run = usePlan((s) => s.run);
  useEffect(() => {
    if (!workouts) void load();
  }, [workouts, load]);
  return (
    <Sheet title="Swap for your own workout" onClose={onClose}>
      {loading && !workouts ? <p className="secondary">Loading your workouts</p> : null}
      {workouts && workouts.length === 0 ? <p className="secondary">You haven't made a workout yet.</p> : null}
      <div className="panel">
        {(workouts ?? []).map((w) => (
          <button
            key={w.id}
            type="button"
            className="form-row choice"
            style={{ border: 0, borderRadius: 0 }}
            onClick={async () => {
              if (await run({ kind: "swapForCustom", sessionId, workoutId: w.id })) onClose();
            }}
          >
            <span className="grow">{w.name}</span>
          </button>
        ))}
      </div>
      <Link to="/library/new" className="button button-secondary">
        <Plus size={16} aria-hidden="true" /> New workout
      </Link>
    </Sheet>
  );
}
