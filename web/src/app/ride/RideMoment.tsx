// What a saved ride earned, as the backend's answer to its upload says: the Mac's ride moment, in the browser.
import type { ProgressMoment } from "@zephyr/api";
import { ArrowUpCircle, Award } from "lucide-react";

const BONUS: Record<ProgressMoment["bonus"], string> = { none: "Time trained", onPlan: "On plan", nailed: "Nailed it" };

export function RideMoment({ moment }: { moment: ProgressMoment }) {
  const { level } = moment;
  const span = level.nextXP ? level.nextXP - level.startXP : 1;
  const share = level.nextXP ? (level.xp - level.startXP) / span : 1;
  const levelLine = level.nextXP
    ? `Level ${level.number}, ${(level.nextXP - level.xp).toLocaleString("en")} XP to level ${level.number + 1}`
    : `Level ${level.number}, the top level`;
  const lines = [
    ...moment.unlocks.map((i) => ({ ...i, label: `Unlocked in the Garage: ${i.title}` })),
    ...moment.routeBadges.map((i) => ({ ...i, label: `Route badge: ${i.title}` })),
    ...moment.achievements.map((i) => ({ ...i, label: `Achievement: ${i.title}` })),
  ];
  return (
    <section className="stack" aria-label="What this ride earned">
      <p className="row">
        <strong className="mono">+{moment.xp.toLocaleString("en")} XP</strong>
        {moment.bonus !== "none" ? (
          <span className="mono small done-check">
            {BONUS[moment.bonus]}, +{moment.bonusXP.toLocaleString("en")}
          </span>
        ) : null}
      </p>
      <div className="progress-bar" aria-hidden="true">
        <span style={{ width: `${share * 100}%` }} />
      </div>
      <p className="secondary small mono">{levelLine}</p>
      {level.number > moment.previousLevel ? (
        <p className="row">
          <ArrowUpCircle size={18} aria-hidden="true" /> <strong>Level {level.number}</strong>
        </p>
      ) : null}
      {lines.map((line) => (
        <p key={line.label} className="row small" aria-label={line.label}>
          <Award size={16} aria-hidden="true" /> {line.title}
        </p>
      ))}
    </section>
  );
}
