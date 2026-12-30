import { useEffect } from "react";
import { CheckCircle2, Loader2, Plug } from "lucide-react";
import { useSession } from "../auth/session";
import { Failure, Page, Skeleton } from "../shell/states";
import { takeOAuthResult, useConnections } from "../stores/connections";

const DESCRIPTIONS: Record<string, string> = {
  strava: "Imports your rides and their power, and uploads rides you finish in Zephyr.",
  garmin: "Imports rides from your Garmin and sends planned workouts to it.",
  zwift: "Imports your Zwift rides.",
  intervals: "Imports rides and keeps your plan in intervals.icu's calendar.",
};

/** Each provider the backend offers: connected, Connect, or unavailable until its OAuth app is registered. */
export function Connections() {
  const providers = useSession((s) => s.config?.providers ?? []);
  const { links, error, load, connect, disconnect, busy } = useConnections();
  useEffect(() => {
    takeOAuthResult((id) => useSession.getState().config?.providers.find((p) => p.id === id)?.name ?? id);
    void load();
  }, [load]);
  if (!links) return <Page title="Connections">{error ? <Failure message={error} retry={() => void load()} /> : <Skeleton height={96} count={4} />}</Page>;
  return (
    <Page title="Connections" subtitle="Bring in rides from elsewhere and send your plan out. The Zwift workouts folder is on Zephyr for Mac.">
      {providers.map((p) => {
        const link = links.find((l) => l.id === p.id);
        return (
          <section key={p.id} className="card row wrap" aria-label={p.name}>
            <Plug size={22} style={{ color: p.id === "strava" ? "var(--strava-orange)" : "var(--accent)", flex: "none" }} aria-hidden="true" />
            <span className="grow">
              <strong>{p.name}</strong>
              <div className="secondary small">{DESCRIPTIONS[p.id] ?? ""}</div>
              {link?.connected ? (
                <div className="small row" style={{ color: "var(--success)", gap: 4 }}>
                  <CheckCircle2 size={14} aria-hidden="true" /> Connected{link.athleteName ? ` as ${link.athleteName}` : ""}
                </div>
              ) : null}
            </span>
            {link?.connected ? (
              <button type="button" className="button button-secondary button-small" disabled={busy === p.id} onClick={() => void disconnect(p.id)}>
                Disconnect
              </button>
            ) : p.configured ? (
              <button type="button" className="button button-primary button-small" disabled={busy !== null} onClick={() => void connect(p.id)} aria-busy={busy === p.id}>
                {busy === p.id ? <Loader2 size={16} className="spin" aria-hidden="true" /> : null}
                Connect
              </button>
            ) : (
              <span className="secondary small">Not available yet</span>
            )}
          </section>
        );
      })}
    </Page>
  );
}
