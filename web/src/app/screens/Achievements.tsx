import { useEffect } from "react";
import { Award, Lock } from "lucide-react";
import { Failure, Page, Skeleton } from "../shell/states";
import { useAchievements, useToday } from "../stores/views";
import { LevelCard } from "../ui/TodayCards";

const GROUPS: Record<string, string> = { training: "Training", consistency: "Consistency", challenges: "Challenges", events: "Events" };

/** Level and badges; Zephyr Ride's own badges are listed as being for the rides on the Mac and iPhone. */
export function Achievements() {
  const { data, error, load } = useAchievements();
  const today = useToday((s) => s.data);
  useEffect(() => {
    void load();
  }, [load]);
  if (!data) return <Page title="Achievements">{error ? <Failure message={error} retry={() => void load()} /> : <Skeleton count={3} />}</Page>;
  return (
    <Page title="Achievements" subtitle={`${data.achievements.filter((a) => a.earned.length > 0).length} of ${data.achievements.length} earned · best streak ${data.bestStreak} ${data.bestStreak === 1 ? "day" : "days"}`}>
      <LevelCard level={data.level} streak={today?.streak ?? data.streak} />
      {Object.entries(GROUPS).map(([group, title]) => {
        const list = data.achievements.filter((a) => a.group === group);
        if (list.length === 0) return null;
        return (
          <section key={group} className="stack" aria-label={title}>
            <h2 className="section-title">{title}</h2>
            {group === "events" ? <p className="secondary small">Earned in Zephyr Ride on your Mac.</p> : null}
            <div className="badges">
              {list.map((a) => {
                const earned = a.earned.length > 0;
                return (
                  <div key={a.id} className={earned ? "badge" : "badge locked"} aria-label={`${a.title}, ${earned ? "earned" : "not earned yet"}`}>
                    {earned ? <Award size={22} aria-hidden="true" /> : <Lock size={22} className="secondary" aria-hidden="true" />}
                    <strong className="small">
                      {a.title}
                      {a.earned.length > 1 ? ` ×${a.earned.length}` : ""}
                    </strong>
                    <span className="secondary tiny">{a.detail}</span>
                    {a.progressLabel ? <span className="mono tiny">{a.progressLabel}</span> : null}
                  </div>
                );
              })}
            </div>
          </section>
        );
      })}
    </Page>
  );
}
