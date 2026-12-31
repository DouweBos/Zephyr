// The ride page's community challenges: the week's distance (or the year's end), Route and Climb of the Week, each
// with your progress, how many take part and the days left; Join, and Ride it for a route or climb.
import { useEffect } from "react";
import { Check, CircleCheck, Map as MapIcon, Mountain, Play, Route as RouteIcon } from "lucide-react";
import { Link } from "../lib/Link";
import { Skeleton } from "../shell/states";
import { challengeLabel, peopleText, progressText, type RideChallenge, useChallenges } from "./challenges";

const ICONS = { distance: RouteIcon, route: MapIcon, climb: Mountain };

export function RideChallenges({ carry = "" }: { carry?: string }) {
  const { challenges, offline, joining, error } = useChallenges();
  useEffect(() => void useChallenges.getState().load(), []);
  return (
    <section className="stack" aria-label="Challenges">
      <h2>Challenges</h2>
      {challenges === null ? <Skeleton height={150} count={1} /> : null}
      {error ? <p className="secondary small" role="alert">{error}</p> : null}
      <div className="challenge-grid">
        {(challenges ?? []).map((c) => (
          <ChallengeCard key={c.id} challenge={c} offline={offline} joining={joining === c.id} carry={carry} />
        ))}
      </div>
    </section>
  );
}

function ChallengeCard({ challenge: c, offline, joining, carry }: { challenge: RideChallenge; offline: boolean; joining: boolean; carry: string }) {
  const Icon = ICONS[c.kind];
  const done = c.rider?.completedAt !== undefined;
  const share = c.rider ? Math.min(1, c.rider.value / Math.max(c.target, 1)) : 0;
  return (
    <article className="card stack challenge-card" aria-label={`${challengeLabel(c)}: ${c.title}`}>
      <div className="row spread">
        <span className="row small challenge-label">
          <Icon size={16} aria-hidden="true" /> {challengeLabel(c)}
        </span>
        {done ? (
          <span className="row small challenge-done">
            <CircleCheck size={16} aria-hidden="true" /> Done
          </span>
        ) : null}
      </div>
      <h3>{c.title}</h3>
      <p className="secondary small">{c.detail}</p>
      {c.rider ? (
        <>
          <div className="progress-bar" role="progressbar" aria-label={`${c.title} progress`} aria-valuemin={0} aria-valuemax={100} aria-valuenow={Math.round(share * 100)}>
            <span style={{ width: `${share * 100}%` }} />
          </div>
          <p className="small mono">{progressText(c, c.rider.value)}</p>
        </>
      ) : offline ? (
        <p className="secondary small">Your progress shows once Zephyr can reach its server.</p>
      ) : null}
      <p className="secondary small mono">{peopleText(c)}</p>
      <div className="row wrap">
        {c.routeID ? (
          <Link to={`/ride/${c.routeID}${carry}`} className="button button-primary" aria-label={`Ride ${c.title}`}>
            <Play size={16} aria-hidden="true" /> Ride it
          </Link>
        ) : null}
        {c.rider?.joined ? (
          <span className="row small">
            <Check size={16} aria-hidden="true" /> Joined
          </span>
        ) : c.rider && !offline ? (
          <button type="button" className="button button-secondary" disabled={joining} onClick={() => void useChallenges.getState().join(c.id)} aria-label={`Join ${c.title}`}>
            {joining ? "Joining" : "Join"}
          </button>
        ) : null}
      </div>
    </article>
  );
}
