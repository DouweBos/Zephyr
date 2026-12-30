import { type DragEvent, useEffect, useRef } from "react";
import { ArrowDownCircle, CheckCircle2, FileUp, History, Loader2, Plug, Send } from "lucide-react";
import { selectProviders, useSession } from "../auth/session";
import { Failure, Page, Skeleton } from "../shell/states";
import { PAST_RIDES_DAYS, takeOAuthResult, useConnections } from "../stores/connections";
import { ToggleRow } from "../ui/fields";

const DESCRIPTIONS: Record<string, string> = {
  strava: "Imports your rides and their power, and uploads rides you finish in Zephyr.",
  garmin: "Imports rides from your Garmin and sends planned workouts to it.",
  zwift: "Imports your Zwift rides and sends it your indoor workouts.",
  intervals: "Imports rides, takes rides you finish in Zephyr, and can keep your plan on its calendar.",
};

const spinner = <Loader2 size={16} className="spin" aria-hidden="true" />;

/** Each provider the backend offers, the rides and workouts that move through them, and ride files. */
export function Connections() {
  const providers = useSession(selectProviders);
  const { links, error, load, connect, disconnect, busy, calendars, setCalendar, importFile } = useConnections();
  useEffect(() => {
    takeOAuthResult();
    void load();
  }, [load]);
  const onDrop = (e: DragEvent) => {
    e.preventDefault();
    const f = e.dataTransfer.files[0];
    if (f) void importFile(f);
  };
  if (!links) return <Page title="Connections">{error ? <Failure message={error} retry={() => void load()} /> : <Skeleton height={96} count={4} />}</Page>;
  return (
    <Page title="Connections" subtitle="Bring in rides from elsewhere and send your plan out. The Zwift workouts folder is on Zephyr for Mac.">
      <div className="stack" onDragOver={(e) => e.preventDefault()} onDrop={onDrop}>
        <PastRidesOffer />
        <RidesAndWorkouts />
        {providers.map((p) => {
          const link = links.find((l) => l.id === p.id);
          const calendar = link?.connected && p.capabilities.includes("calendar");
          return (
            <section key={p.id} className="card stack" aria-label={p.name}>
              <div className="row wrap">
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
                    {busy === p.id ? spinner : null}
                    Connect
                  </button>
                ) : (
                  <span className="secondary small">Not available yet</span>
                )}
              </div>
              {calendar ? (
                <ToggleRow
                  label={`Keep my plan on the ${p.name} calendar`}
                  detail="Today and the next six days, in your watts, updated whenever the plan changes, on any device. Your own entries stay."
                  checked={calendars.includes(p.id)}
                  onChange={(on) => void setCalendar(p.id, on)}
                />
              ) : null}
            </section>
          );
        })}
      </div>
    </Page>
  );
}

/** Import rides from connected services or a file, and Send the next 7 days, with when rides last came in. */
function RidesAndWorkouts() {
  const providers = useSession(selectProviders);
  const { links, busy, lastImport, importRides, importFile, sendWeek, calendars, delivery, setAutoSend } = useConnections();
  const file = useRef<HTMLInputElement>(null);
  const connected = (capability: string) => providers.filter((p) => p.capabilities.includes(capability) && links?.some((l) => l.id === p.id && l.connected));
  const canImport = connected("activities").length > 0;
  const destinations = connected("workouts").filter((p) => !p.capabilities.includes("calendar"));
  const canSend = destinations.length > 0 || calendars.length > 0;
  return (
    <section className="card stack" aria-label="Rides and workouts">
      <div className="row wrap">
        <button type="button" className="button button-secondary button-small" disabled={!canImport || busy !== null} onClick={() => void importRides()} aria-busy={busy === "import"}>
          {busy === "import" ? spinner : <ArrowDownCircle size={16} aria-hidden="true" />}
          {busy === "import" ? "Importing" : "Import rides"}
        </button>
        <button type="button" className="button button-secondary button-small" disabled={busy !== null} onClick={() => file.current?.click()} aria-busy={busy === "file"}>
          {busy === "file" ? spinner : <FileUp size={16} aria-hidden="true" />}
          Import a ride file
        </button>
        <button type="button" className="button button-primary button-small" disabled={!canSend || busy !== null} onClick={() => void sendWeek()} aria-busy={busy === "send"}>
          {busy === "send" ? spinner : <Send size={16} aria-hidden="true" />}
          Send the next 7 days
        </button>
        <input
          ref={file}
          type="file"
          accept=".fit,.gpx,.tcx"
          hidden
          aria-label="Ride file"
          onChange={(e) => {
            const f = e.target.files?.[0];
            e.target.value = "";
            if (f) void importFile(f);
          }}
        />
      </div>
      <p className="secondary small">
        {lastImport ? `Last imported at ${new Date(lastImport).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" })}. ` : ""}
        Drop a .fit, .gpx or .tcx file here to add a ride; it goes on to the services that take rides. Garmin gets every ride of
        the next 7 days, Zwift the indoor ones.
      </p>
      {destinations.length > 0 && delivery ? (
        <ToggleRow
          label="Send changed workouts after a replan"
          detail={`When your plan changes, on any device, ${destinations.map((p) => p.name).join(" and ")} get the rides that changed.`}
          checked={delivery.autoSend}
          onChange={(on) => void setAutoSend(on)}
        />
      ) : null}
    </section>
  );
}

/** Offered once on first connecting intervals.icu: the last 90 days of rides recorded in Zephyr. */
function PastRidesOffer() {
  const { pastRidesOffer, uploadPastRides, declinePastRides } = useConnections();
  const name = useSession((s) => s.config?.providers.find((p) => p.id === pastRidesOffer)?.name ?? pastRidesOffer);
  if (!pastRidesOffer) return null;
  return (
    <section className="banner tone-accent" style={{ flexWrap: "wrap" }} aria-label="Upload past rides">
      <History size={18} aria-hidden="true" />
      <span style={{ flex: "1 1 220px" }}>
        {name} only sees rides from now on. Send it your Zephyr rides from the last {PAST_RIDES_DAYS} days?
      </span>
      <span className="row" style={{ marginLeft: "auto" }}>
        <button type="button" className="button button-secondary button-small" onClick={declinePastRides}>
          Not now
        </button>
        <button type="button" className="button button-primary button-small" onClick={() => void uploadPastRides()}>
          Upload rides
        </button>
      </span>
    </section>
  );
}
