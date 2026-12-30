import { useEffect, useState } from "react";
import type { TodayView, WeatherSwapCard } from "@zephyr/api";
import { BedDouble, Bike, CloudRain, Laptop, RefreshCw, Repeat2, Shuffle, SlidersHorizontal, Sparkles, TriangleAlert, X } from "lucide-react";
import { dayOfInstant, longDate, relativeDay, weekday } from "../lib/dates";
import { PHASE_TITLES } from "../lib/format";
import { Link } from "../lib/Link";
import { nudgeSentence } from "../lib/nudges";
import type { TrainingBias } from "../lib/engine";
import { Failure, Page, Skeleton } from "../shell/states";
import { sessionInfo, useCatalog } from "../stores/catalog";
import { usePlan } from "../stores/plan";
import { field, useProfile } from "../stores/profile";
import { useToday } from "../stores/views";
import { ReadinessCard } from "../ui/ReadinessCard";
import { SessionCard } from "../ui/SessionCard";
import { BlockCard, FormCard, LevelCard, RecentCard, WeekCard } from "../ui/TodayCards";

export function Today() {
  const { data, error, loading, load } = useToday();
  useEffect(() => {
    if (!data) void load();
  }, [data, load]);

  const refresh = (
    <button type="button" className="button button-secondary button-small" onClick={() => void load()} disabled={loading} aria-label="Refresh">
      <RefreshCw size={16} className={loading ? "spin" : undefined} aria-hidden="true" /> Refresh
    </button>
  );

  if (!data) {
    return (
      <Page title="Today" actions={refresh}>
        {error ? <Failure message={error} retry={() => void load()} /> : <Skeleton height={140} count={4} />}
      </Page>
    );
  }
  return <TodayContent today={data} actions={refresh} />;
}

function TodayContent({ today, actions }: { today: TodayView; actions: React.ReactNode }) {
  const run = usePlan((s) => s.run);
  const busy = usePlan((s) => s.busy);
  const library = useCatalog((s) => s.library);
  const profile = useProfile((s) => s.profile);
  const nudges = nudgeSentence(field<TrainingBias | null>(profile, "trainingBias", null));
  const [longerDismissed, setLongerDismissed] = useState(() => window.localStorage.getItem("zephyr.dismissLonger") === today.date);
  const week = today.week;
  const subtitle = (
    <>
      {longDate(today.date)}
      {week ? (
        <>
          <br />
          <span className={`phase-${week.phase}`}>
            {PHASE_TITLES[week.phase]} week {week.weekInCycle} of 4
          </span>
        </>
      ) : null}
    </>
  );
  const move = today.advice.move;
  const longer = longerDismissed ? null : today.advice.addedLoad;

  return (
    <Page title="Today" subtitle={subtitle} actions={actions}>
      <ChangesBanner />
      <ReadinessCard today={today} />

      <h2 className="section-title">Today's workout</h2>
      {nudges ? (
        <Link to="/plan/shape" className="banner tone-accent card-link">
          <SlidersHorizontal size={18} aria-hidden="true" />
          <span>{nudges}</span>
        </Link>
      ) : null}
      {today.sessions.length === 0 ? (
        <section className="card row">
          <BedDouble size={22} className="secondary" aria-hidden="true" />
          <div>
            <h3>Rest day</h3>
            <p className="secondary small">Recovery is where the training turns into fitness.</p>
          </div>
        </section>
      ) : (
        today.sessions.map((s) => {
          const info = sessionInfo(library, s);
          const canShuffle = info.isRide && s.status === "planned" && info.template?.test === undefined;
          return (
            <section key={s.id} className="card stack">
              <SessionCard session={s} busy={busy === s.id} />
              {s.status === "planned" ? (
                <div className="row wrap spread">
                  {info.isRide ? (
                    <Link to={`/ride?session=${encodeURIComponent(s.id)}`} className="button button-primary button-small">
                      <Bike size={16} aria-hidden="true" /> Ride it
                    </Link>
                  ) : (
                    <span className="secondary small row">
                      <Laptop size={16} aria-hidden="true" /> Do it with Zephyr on your Mac or iPhone
                    </span>
                  )}
                  {canShuffle ? (
                    <button type="button" className="button button-plain button-small" disabled={busy !== null} onClick={() => void run({ kind: "anotherLikeThis", sessionId: s.id })}>
                      <Shuffle size={16} aria-hidden="true" /> Another workout like this
                    </button>
                  ) : null}
                </div>
              ) : null}
              {s.note ? <p className="secondary small">{s.note}</p> : null}
            </section>
          );
        })
      )}
      {move ? (
        <div className="banner tone-warning" role="note">
          <TriangleAlert size={18} aria-hidden="true" />
          <div className="grow stack">
            <span>{move.message}</span>
            <div>
              <button type="button" className="button button-secondary button-small" disabled={busy !== null} onClick={() => void run({ kind: "moveForReadiness", sessionId: move.sessionId })}>
                {move.day ? "Move it" : "Make it easier"}
              </button>
            </div>
          </div>
        </div>
      ) : null}
      {longer ? (
        <div className="banner tone-success" role="note">
          <Sparkles size={18} aria-hidden="true" />
          <div className="grow stack">
            <span>{longer.message}</span>
            <div className="row">
              <button type="button" className="button button-secondary button-small" disabled={busy !== null} onClick={() => void run({ kind: "makeLonger", sessionId: longer.sessionId })}>
                Make it longer
              </button>
              <button
                type="button"
                className="button button-plain button-small"
                onClick={() => {
                  window.localStorage.setItem("zephyr.dismissLonger", today.date);
                  setLongerDismissed(true);
                }}
              >
                Not today
              </button>
            </div>
          </div>
        </div>
      ) : null}

      {today.weather.length > 0 ? (
        <>
          <h2 className="section-title">Weather</h2>
          {today.weather.map((w) => (
            <WeatherCard key={w.sessionId} card={w} />
          ))}
        </>
      ) : null}

      {today.block ? <BlockCard block={today.block} /> : null}
      {week ? <WeekCard week={week} /> : null}
      {today.form ? <FormCard form={today.form} /> : null}
      <LevelCard level={today.level} streak={today.streak} />

      {today.comingUp.length > 0 ? (
        <section className="stack" aria-label="Coming up">
          <h2 className="section-title">Coming up</h2>
          {today.comingUp.map((s) => (
            <div key={s.id} className="stack" style={{ gap: 4 }}>
              <span className="secondary small">{relativeDay(dayOfInstant(s.date))}</span>
              <SessionCard session={s} busy={busy === s.id} />
            </div>
          ))}
        </section>
      ) : null}
      {today.recent.length > 0 ? <RecentCard recent={today.recent} /> : null}

      <div>
        <button type="button" className="button button-secondary" disabled={busy !== null} onClick={() => void run({ kind: "ease" })}>
          <BedDouble size={16} aria-hidden="true" /> Feeling tired? Ease the next days
        </button>
      </div>
    </Page>
  );
}

/** What the last re-plan changed, from an edit's or a rating's answer, until dismissed (Today's re-plan banner). */
function ChangesBanner() {
  const changes = usePlan((s) => s.lastChanges);
  const dismiss = usePlan((s) => s.dismissChanges);
  if (changes.length === 0) return null;
  return (
    <div className="banner tone-success" role="status" aria-label="Your plan changed">
      <Repeat2 size={18} aria-hidden="true" />
      <div className="grow stack" style={{ gap: 4 }}>
        {changes.map((c, i) => (
          <span key={i}>{c}</span>
        ))}
      </div>
      <button type="button" className="icon-button" onClick={dismiss} aria-label="Dismiss">
        <X size={16} aria-hidden="true" />
      </button>
    </div>
  );
}

function WeatherCard({ card }: { card: WeatherSwapCard }) {
  const run = usePlan((s) => s.run);
  const busy = usePlan((s) => s.busy);
  const library = useCatalog((s) => s.library);
  const session = useToday((s) => s.data?.week?.sessions.find((x) => x.id === card.sessionId) ?? s.data?.comingUp.find((x) => x.id === card.sessionId));
  const title = session ? `${sessionInfo(library, session).name}, ${relativeDay(dayOfInstant(session.date))}` : "An outdoor ride";
  const optionTitle = (o: WeatherSwapCard["options"][number]) => {
    if (o.kind === "indoor") return "Ride indoors";
    if (o.kind === "strength") return `${library?.strengthSession(o.templateID)?.name ?? "Strength"} instead`;
    return `Move to ${weekday(dayOfInstant(o.to))}`;
  };
  return (
    <section className="card stack" aria-label={`Weather swap: ${title}`}>
      <div className="card-title">
        <CloudRain size={18} style={{ color: "var(--info)" }} aria-hidden="true" />
        <h3>{title}</h3>
      </div>
      <p className="secondary small">{card.reason}</p>
      <div className="row wrap">
        {card.options.map((o) => (
          <button key={o.id} type="button" className="button button-secondary button-small" disabled={busy !== null} onClick={() => void run({ kind: "swap", sessionId: card.sessionId, option: o.id })}>
            {optionTitle(o)}
          </button>
        ))}
      </div>
    </section>
  );
}
