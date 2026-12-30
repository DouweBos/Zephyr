import evidence from "./evidence.generated.json";

// The science page's topics in plain words. `{spec:E1,E2}` cites a source in that engine spec's Evidence section,
// resolved against evidence.generated.json (scripts/evidence.mjs, run by every build); test/science.test.ts fails on a missing one.

export interface ScienceTopic {
  id: string;
  title: string;
  /** One line for the product page's teaser. */
  summary: string;
  paragraphs: string[];
}

export const zephyrScienceTopics: ScienceTopic[] = [
  {
    id: "load",
    title: "Training load, fitness and fatigue",
    summary:
      "Fitness, fatigue and form from every ride, shown as guidance rather than a prediction of the day.",
    paragraphs: [
      "Every ride gets a training stress score from power: normalised power, intensity factor and TSS, as Coggan defined them {training-load:E11}. As a measure of dose it does about as well as heart-rate TRIMP, not better {training-load:E1,E7}. Without power, heart rate stands in; the two loads correlate but sit on different scales {training-load:E2,E3}, and Zephyr's heart-rate cap and fallbacks are its own conventions, with no study behind them.",
      "Fitness and fatigue are 42- and 7-day averages of that load: Banister's model, as TrainingPeaks' Performance Manager uses it {training-load:E11}. Those time constants are nominal. Fitted ones vary widely between athletes {training-load:E5}, and the experts advise against general constants {training-load:E4}.",
      "So Zephyr shows form (fitness minus fatigue) as guidance, not as a forecast of how you'll feel: out of sample, the fatigue term adds no prediction {training-load:E6}. The forecast on Progress is arithmetic on the plan you have, as TrainerRoad's simulation is {training-load:E13}: only as good as the plan you ride.",
    ],
  },
  {
    id: "ftp",
    title: "FTP without a test, and zones",
    summary:
      "eFTP from a critical-power fit to the rides you already do, with zones that follow it.",
    paragraphs: [
      "Zephyr fits the critical power model to your best 3- to 20-minute efforts of the last 90 days. Efforts of 2–15 minutes are the standard {ftp-estimation:E1}, and fits on efforts under 10 minutes alone overestimate critical power, which a 12- to 20-minute effort fixes {ftp-estimation:E2}, so every fit needs one of 12 minutes or longer. The 90-day window is practice: no study sets one.",
      "eFTP is 95% of critical power, because maximal lactate steady state sits about 5–11% below it {ftp-estimation:E8,E9}. That's the conservative end of the range; riders with a large W′ may sit lower. Bests from training alone run more than 5% below test power {ftp-estimation:E5}, so when your last hard effort is weeks old, Zephyr says the estimate may read low instead of quietly trusting it.",
      "Seven power zones follow Coggan's levels {power-zones:E1} and five heart-rate zones Friel's {power-zones:E2}. Fixed fractions of FTP are coaching practice, not physiology: they track the intensity domains on average, not for every rider {power-zones:E3,E4,E6}.",
      "Where your FTP is heading is shown as a range, not a number: responses to the same training vary widely and little predicts them {ftp-prediction:E4}. The rule behind it is deliberately simple, because fitted dose-response models predict poorly {ftp-prediction:E1,E2}.",
    ],
  },
  {
    id: "intensity",
    title: "Mostly easy, a few hard sessions",
    summary:
      "Pyramidal weeks with two quality sessions, hard days kept a day apart.",
    paragraphs: [
      "Most endurance athletes train mostly easy with a few hard sessions {periodization:E7}. Polarised and pyramidal weeks do about the same overall, and recreational riders gain at least as much from a pyramidal week {periodization:E5,E6}, so base weeks keep one sweet-spot or tempo session inside mostly easy riding.",
      "Weeks heavy in riding between the thresholds trail polarised ones in small trials {periodization:E19,E20,E21,E22}. That's why even the endurance focus brings VO2max work into its build weeks instead of piling on sweet spot.",
      "Two quality sessions a week is the dose in cycling trials. In recreational cyclists on about six hours a week, two interval sessions beat easy riding alone, and 4×8 minutes beat 4×4 and 4×16 {periodization:E23}; in trained cyclists, short 30/15 intervals beat effort-matched long ones {periodization:E24}. No trial compares one quality session with two, or two with three: the counts are Zephyr's call.",
      "Hard days stay at least a day apart. Full autonomic recovery takes 24–48 hours after threshold work and at least 48 after high-intensity work {week-planner:E1}, and longer in less-trained riders {week-planner:E2,E16}, who get two easy days between hard ones where the week allows.",
    ],
  },
  {
    id: "periodisation",
    title: "Cycles, recovery weeks and on-ramps",
    summary:
      "Three loading weeks and a recovery week, repeating, with gentler starts for new and returning riders.",
    paragraphs: [
      "The plan runs in four-week cycles, three loading weeks and a recovery week, as in the traditional arm that matched block periodisation in trained cyclists {periodization:E3}. Blocks give at best a small, uncertain edge {periodization:E1}, and no periodisation model wins over 8–12 weeks in trained cyclists {periodization:E17}. Three-to-one rather than two-to-one is coaching practice; no trial compares them.",
      "Loading weeks ask 120–130% of your current load, the functional overreaching that reversed with recovery in trained cyclists {training-load:E10}; the exact multipliers are Zephyr's convention. Fitness is held to a climb of about 4–8 points a week, after Friel's coaching guidance {training-load:E12}.",
      "The recovery week cuts load by about 45%, inside the 41–60% volume cut of effective tapers {periodization:E4}, and keeps one short hard session: reduced training holds fitness when intensity stays and loses it when intensity drops {periodization:E27,E28,E29}.",
      "New and returning riders start on on-ramps. Untrained people gain a lot from endurance training alone {periodization:E34}, and intervals work for them too {periodization:E35}, with cardiac events rare in both kinds of training even among heart patients {periodization:E36}. A returning rider keeps part of what they had {periodization:E31,E32}: VO2max falls about 4% in the first month off and about 9% beyond {periodization:E41}, so a comeback starts a little above a new rider, by how long the break was.",
      "Base before build is defensible practice, not evidence: the order of interval sessions made no difference in 63 cyclists {periodization:E15}, and putting intensity first is neither better nor worse {periodization:E16}.",
    ],
  },
  {
    id: "strength",
    title: "Strength for cyclists",
    summary:
      "Heavy lifting twice a week to build and once to keep, on the days it costs the riding least.",
    paragraphs: [
      "Heavy strength training added to riding improves cycling performance, through efficiency and anaerobic power {periodization:E9,E11}. Half-squats at four-rep maximum improved economy and time to exhaustion in competitive cyclists {strength-load:E6}, and eleven weeks of it raised 40-minute power in well-trained women {strength-load:E5}.",
      "Twice a week in base weeks builds strength and once a week in build weeks keeps it, as in-season maintenance did for well-trained cyclists {periodization:E10}. New lifters start at 8–12 reps at a moderate effort, the novice loading of ACSM's position stand {week-planner:E13}.",
      "Strength goes on easy days, never the day before a quality session: a strength session leaves fatigue that can lower the quality of riding for hours to days after {week-planner:E7}, and a day between strength and endurance work suits both {week-planner:E4}. When the two must share a day, the intervals come first and strength at least three hours later {week-planner:E6,E7}.",
      "A strength session counts toward fatigue as session RPE times minutes {strength-load:E8}, a valid load measure for lifting {strength-load:E2,E3}. Mapping it onto TSS is Zephyr's convention, recalibrated against your own rides once there are enough of them.",
    ],
  },
  {
    id: "replanning",
    title: "When the week falls apart",
    summary:
      "Missed, extra and tired days re-plan the week; readiness suggests, never moves.",
    paragraphs: [
      "A missed hard session moves to the next free day only where it keeps an easy day either side, since full recovery after high-intensity work takes 48 hours or more {replanning:E1}. Without room, it's dropped: one session costs little, and fitness is lost over 10–14 days of stopping {replanning:E2,E3} or weeks of cutting intensity {replanning:E8}, not a day.",
      "After a hard unplanned ride, tomorrow becomes an easy spin: threshold work needs 24–48 hours, easy riding recovers within a day {replanning:E1}. What counts as hard is Zephyr's convention. Say you're tired and today's hard session becomes an easy spin and moves later in the week; easing on a poor recovery signal matches or beats a fixed plan {replanning:E4,E5}.",
      "Readiness leans on how you say you feel: self-reported wellness tracks the training response better than objective markers {readiness:E7}, and separated overreached riders from adapted ones {readiness:E8}. HRV from Health counts only against your own baseline, its 7-day mean against a 4-week band {readiness:E14}, because watch HRV reads well off a chest strap {readiness:E22}. There's no acute:chronic load-ratio penalty: the ratio predicts no better than chance {readiness:E5,E6}.",
      "Sick or away, the plan pauses, then comes back on a ramp as long as the break. The IOC's return after respiratory illness starts with a symptom-gated session at 60–70% of normal intensity {replanning:E9}; the length of Zephyr's ramp and its tiers are its own, cautious convention.",
    ],
  },
  {
    id: "tests",
    title: "Tests, and what their numbers mean",
    summary:
      "Every test result with its typical error, and changes under 3% called noise.",
    paragraphs: [
      "The 20-minute test takes 93% of your effort as FTP, not the usual 95%: 95% overestimates maximal lactate steady state {fitness-tests:E2,E3}, and riders hold it for 42–51 minutes, not an hour {fitness-tests:E4,E5}. The critical power test, 3 and 12 minutes all out, uses the standard two-effort fit {fitness-tests:E16}.",
      "The ramp test's 75%-of-best-minute factor is a protocol convention with no validation found. Peak power depends on the ramp's slope {fitness-tests:E10,E11}, so the step stays fixed and the result carries a wider error.",
      "Each result shows its typical error, ±8% for the ramp and ±5% for the 20-minute and critical power tests {fitness-tests:E1,E4,E7}, and a change under 3% is called noise: the test–retest variation is 2.9% {fitness-tests:E8}. A test's FTP is offered to you, never applied on its own.",
      "The durability test repeats a 12-minute effort after about 12.5 kJ/kg of riding: the power profile only drops past about 10 kJ/kg {fitness-tests:E14}, and 1,000 kJ of riding cut 20-minute power by about 10% {fitness-tests:E15}.",
    ],
  },
];

export interface EvidenceSource {
  authors: string;
  year: number | null;
  title: string;
  venue: string | null;
  doi: string | null;
  url: string | null;
  supports: string | null;
  grade: string | null;
}

interface EvidenceSpec {
  title: string | null;
  lastReviewed: string | null;
  sources: Record<string, EvidenceSource>;
}

const specs = (evidence as unknown as { specs: Record<string, EvidenceSpec> })
  .specs;

export const zephyrEvidenceSourceUrl = (evidence as { source: string }).source;

export type Segment = { text: string } | { refs: number[] };

export interface Reference extends EvidenceSource {
  number: number;
  /** The specs citing it, as `spec:E1`. */
  keys: string[];
}

/** `{spec:E1,E2}` cites; `{@spec:E1}` also names the first author ("Seiler et al. [29]"). */
const TOKEN = /\{(@?)([a-z-]+):(E\d+(?:,E\d+)*)\}/g;

/** Same work cited from two specs: one reference. */
function workKey(s: EvidenceSource): string {
  if (s.doi) return `doi:${s.doi.toLowerCase()}`;
  if (s.url) return `url:${s.url.toLowerCase()}`;
  return `cite:${s.authors}|${s.year}|${s.title}`.toLowerCase();
}

export function lookupSource(spec: string, id: string): EvidenceSource | null {
  return specs[spec]?.sources[id] ?? null;
}

/** "Seiler S, Jøranson K, …" → "Seiler et al."; organisations stay whole. */
export function shortAuthors(authors: string): string {
  const surname = (a: string) => a.trim().replace(/\s+[A-ZÀ-Ý]{1,3}$/, "");
  const list = authors.split(",").map((a) => a.trim());
  const first = surname(list[0].replace(/\s+et al\.?$/, ""));
  if (list.length === 1 && !/et al/.test(authors)) return first;
  if (list.length === 2 && !/et al/.test(authors)) {
    return `${first} and ${surname(list[1])}`;
  }
  return `${first} et al.`;
}

/** Number references in order of first citation, splitting each paragraph into text and citation runs. */
export function resolveScience(topics: ScienceTopic[], highlights: string[]) {
  const byWork = new Map<string, Reference>();
  const references: Reference[] = [];
  const missing: string[] = [];
  const uncitedInTopics: string[] = [];

  const cite = (spec: string, id: string, allowNew: boolean) => {
    const source = lookupSource(spec, id);
    if (!source) {
      missing.push(`${spec}:${id}`);
      return null;
    }
    const key = workKey(source);
    let ref = byWork.get(key);
    if (!ref) {
      if (!allowNew) uncitedInTopics.push(`${spec}:${id}`);
      ref = { ...source, number: references.length + 1, keys: [] };
      byWork.set(key, ref);
      references.push(ref);
    }
    if (!ref.keys.includes(`${spec}:${id}`)) ref.keys.push(`${spec}:${id}`);
    return ref;
  };

  const segmentsOf = (p: string, allowNew: boolean): Segment[] => {
    const segments: Segment[] = [];
    let last = 0;
    for (const m of p.matchAll(TOKEN)) {
      // A non-breaking space keeps a citation on the line of the word it follows.
      const before = p.slice(last, m.index).replace(/ $/, "\u00a0");
      if (before) segments.push({ text: before });
      const refs = m[3]
        .split(",")
        .map((id) => cite(m[2], id, allowNew))
        .filter((r): r is Reference => r !== null);
      if (m[1] === "@" && refs[0]) {
        segments.push({ text: `${shortAuthors(refs[0].authors)}\u00a0` });
      }
      segments.push({ refs: [...new Set(refs.map((r) => r.number))] });
      last = m.index + m[0].length;
    }
    if (last < p.length) segments.push({ text: p.slice(last) });
    return segments;
  };

  const resolved = topics.map((topic) => ({
    ...topic,
    paragraphs: topic.paragraphs.map((p) => segmentsOf(p, true)),
  }));
  const resolvedHighlights = highlights.map((h) => segmentsOf(h, false));

  const lastReviewed = Object.values(specs)
    .map((s) => s.lastReviewed)
    .filter((d): d is string => !!d)
    .sort()
    .at(-1);

  return {
    topics: resolved,
    highlights: resolvedHighlights,
    references,
    missing,
    uncitedInTopics,
    lastReviewed,
  };
}

/** For the product page: decisions in the form "We do A, based on B et al. [n]". Cite only what the topics cite. */
export const zephyrScienceHighlights = [
  "We plan two quality sessions a week, because two interval sessions a week beat easy riding alone in recreational cyclists, based on {@periodization:E23}.",
  "We keep base weeks pyramidal, mostly easy with one sweet-spot or tempo session, because recreational riders gain at least as much from that as from polarised training, based on {@periodization:E5} and {@periodization:E6}.",
  "We take 93% of a 20-minute test as FTP, not 95%, because 95% overestimates the maximal lactate steady state, based on {@fitness-tests:E2} and {@fitness-tests:E3}.",
  "We plan strength twice a week in base weeks and once in build weeks, because that built and then kept strength in well-trained cyclists, based on {@periodization:E10}.",
  "We don't penalise load spikes with the acute:chronic ratio, because it predicts no better than chance, based on {@readiness:E5,E6}.",
];

export const zephyrScience = resolveScience(
  zephyrScienceTopics,
  zephyrScienceHighlights,
);
