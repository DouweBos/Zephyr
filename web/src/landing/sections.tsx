import { ArrowRight, Check, ChevronRight, FlaskConical } from "lucide-react";
import { platforms, SCIENCE_URL, sections, shots, worldShots } from "./content";
import { zephyrScience } from "./evidence";
import { CitedText, SectionRule, ShotImage } from "./ui";

/** Aeolia at the rider's eye, three stills in a row. */
function WorldStrip() {
  return (
    <ul className="world-strip" aria-label="Aeolia">
      {worldShots.map((shot) => (
        <li key={shot.title}>
          <figure>
            <ShotImage shot={shot} />
            <figcaption>
              <strong>{shot.title}</strong> · {shot.caption}
            </figcaption>
          </figure>
        </li>
      ))}
    </ul>
  );
}

/** Each feature beside the real screen it describes, alternating sides. */
export function Tour() {
  return (
    <div id="features">
      {sections.map((section, i) => {
        const shot = shots[section.id];
        return (
          <section key={section.id} id={section.id} className={i % 2 ? "band tour tour-flip" : "band tour"}>
            <div className="tour-text">
              <p className="eyebrow">{section.eyebrow}</p>
              <h2>{section.title}</h2>
              <p className="secondary">{section.body}</p>
              <ul className="points">
                {section.points.map((point) => (
                  <li key={point}>
                    <Check size={16} aria-hidden="true" />
                    {point}
                  </li>
                ))}
              </ul>
              {section.id === "plan" && (
                <a className="text-link" href={SCIENCE_URL}>
                  Why it plans this way
                  <ArrowRight size={16} aria-hidden="true" />
                </a>
              )}
            </div>
            {shot && (
              <figure className="tour-shot">
                <ShotImage shot={shot} />
                <figcaption className="secondary">{shot.caption}</figcaption>
              </figure>
            )}
            {section.id === "ride" && <WorldStrip />}
          </section>
        );
      })}
    </div>
  );
}

/** Decisions written as "We do A, based on B et al. [n]", linking into the science page's references. */
export function ScienceTeaser() {
  return (
    <section id="science" className="band narrow">
      <SectionRule title="The science" />
      <h2>Every rule cites its research</h2>
      <p className="secondary">
        Zephyr's planner is written up rule by rule with the studies behind it, {zephyrScience.references.length} of them
        on the science page, each graded for how far it carries. Where a number is coaching convention or Zephyr's own
        call rather than evidence, it says so.
      </p>
      <ul className="decisions">
        {zephyrScience.highlights.map((segments, i) => (
          <li key={i} className="card">
            <FlaskConical size={18} aria-hidden="true" />
            <p>
              <CitedText segments={segments} referencesHref={SCIENCE_URL} />
            </p>
          </li>
        ))}
      </ul>
      <ul className="topic-links">
        {zephyrScience.topics.map((t) => (
          <li key={t.id}>
            <a href={`${SCIENCE_URL}#${t.id}`}>
              <ChevronRight size={16} aria-hidden="true" />
              {t.title}
            </a>
          </li>
        ))}
      </ul>
      <a className="button button-secondary" href={SCIENCE_URL}>
        Read the science
        <ArrowRight size={16} aria-hidden="true" />
      </a>
    </section>
  );
}

export function Platforms() {
  return (
    <section className="band narrow" id="platforms">
      <SectionRule title="Platforms" />
      <ul className="platforms">
        {platforms.map((p) => (
          <li key={p.name} className={p.coming ? "card platform coming" : "card platform"}>
            <div className="platform-head">
              <h3>{p.name}</h3>
              <span className="pill">{p.label}</span>
            </div>
            <p className="secondary">{p.body}</p>
            {p.link && (
              <a className="text-link" href={p.link.href}>
                {p.link.label}
                <ArrowRight size={16} aria-hidden="true" />
              </a>
            )}
          </li>
        ))}
      </ul>
    </section>
  );
}
