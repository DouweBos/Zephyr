// How a ridden session followed its plan, as the apps' SessionComplianceCard: compliance, load planned against done,
// what the week does about it, each work interval's target against the power ridden, and the workout's time in zones.
import type { SessionReviewView } from "@zephyr/api";
import { ArrowRight, ArrowUpRight, BedDouble, CalendarDays, CheckCircle2, CircleAlert } from "lucide-react";
import { clock, watts } from "../lib/format";
import { ZoneBars } from "./charts";
import { Metric } from "./TodayCards";

/** An interval is hit within 10% of its target; an all-out one once it reaches the lower edge. Load within 80–120%. */
const BAND = [0.9, 1.1] as const;
const LOAD_BAND = [0.8, 1.2] as const;

type Compliance = NonNullable<SessionReviewView["compliance"]>;
type Interval = Compliance["intervals"][number];

const ratio = (i: Interval) => (i.targetWatts > 0 ? i.averageWatts / i.targetWatts : 0);
export const isHit = (i: Interval) => (i.allOut ? ratio(i) >= BAND[0] : ratio(i) >= BAND[0] && ratio(i) <= BAND[1]);

/** Each interval's closeness weighted by its seconds; undefined without work intervals. */
export function complianceScore(c: Compliance): number | undefined {
  const seconds = c.intervals.reduce((t, i) => t + i.seconds, 0);
  if (seconds <= 0) return undefined;
  const score = (i: Interval) => {
    const r = ratio(i);
    if (!(r > 0)) return 0;
    return i.allOut ? Math.min(1, r / BAND[0]) : Math.min(r, 1 / r);
  };
  return c.intervals.reduce((t, i) => t + score(i) * i.seconds, 0) / seconds;
}

const VERDICTS = {
  asPlanned: { text: "The week carries on as planned.", Icon: CalendarDays },
  overdone: { text: "Much harder than planned: the next days ease to recover.", Icon: BedDouble },
  cutShort: { text: "Under half its load: the week looks for a day to ride it again.", Icon: ArrowUpRight },
} as const;

export function HowItWent({ review }: { review: SessionReviewView }) {
  const c = review.compliance;
  const verdict = VERDICTS[review.verdict];
  const score = c ? complianceScore(c) : undefined;
  const loadOk = c?.loadRatio === undefined || (c.loadRatio >= LOAD_BAND[0] && c.loadRatio <= LOAD_BAND[1]);
  return (
    <>
      <section className="card stack" aria-label="How it went">
        <h2>How it went</h2>
        {c ? (
          <div className="metrics">
            {score !== undefined ? (
              <Metric value={`${Math.round(score * 100)}%`} label="Compliance" color={score >= BAND[0] ? "var(--success)" : "var(--warning)"} />
            ) : null}
            {c.plannedTSS !== undefined ? <Metric value={String(Math.round(c.plannedTSS))} label="Load planned" /> : null}
            {c.actualTSS !== undefined ? <Metric value={String(Math.round(c.actualTSS))} label="Load done" color={loadOk ? undefined : "var(--warning)"} /> : null}
          </div>
        ) : null}
        <p className="small row" style={{ color: review.verdict === "asPlanned" ? "var(--text-secondary)" : "var(--warning)" }}>
          <verdict.Icon size={16} aria-hidden="true" /> {verdict.text}
        </p>
        {c && c.intervals.length > 0 ? (
          <ol className="intervals">
            {c.intervals.map((i, n) => {
              const hit = isHit(i);
              return (
                <li
                  key={i.index}
                  aria-label={`Interval ${n + 1}, ${hit ? "on target" : "off target"}: ${
                    i.allOut ? `${Math.round(i.averageWatts)} watts, all out` : `target ${Math.round(i.targetWatts)} watts, ridden ${Math.round(i.averageWatts)} watts`
                  }`}
                >
                  {hit ? (
                    <CheckCircle2 size={16} style={{ color: "var(--success)" }} aria-hidden="true" />
                  ) : (
                    <CircleAlert size={16} style={{ color: "var(--warning)" }} aria-hidden="true" />
                  )}
                  <span aria-hidden="true">Interval {n + 1}</span>
                  <span className="mono secondary" aria-hidden="true">
                    {clock(i.seconds)}
                  </span>
                  <span className="mono secondary grow" style={{ textAlign: "right" }} aria-hidden="true">
                    {i.allOut ? "All out" : watts(i.targetWatts)}
                  </span>
                  <ArrowRight size={12} className="secondary" aria-hidden="true" />
                  <span className="mono" style={{ minWidth: 56, textAlign: "right" }} aria-hidden="true">
                    {watts(i.averageWatts)}
                  </span>
                </li>
              );
            })}
          </ol>
        ) : null}
      </section>
      {c && Object.keys(c.timeInZone).length > 0 ? (
        <section className="card stack" aria-label="Time in zones">
          <div className="row spread">
            <h2>Time in zones</h2>
            <span className="secondary small">This workout</span>
          </div>
          <ZoneBars seconds={[1, 2, 3, 4, 5, 6, 7].map((z) => c.timeInZone[String(z)] ?? 0)} />
        </section>
      ) : null}
    </>
  );
}
