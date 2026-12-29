import { ArrowRight, Code2, Globe, Wind } from "lucide-react";
import { capabilities, companionShot, faq, features, meta, REPO_URL, rideShot, sections, shots, type Shot } from "./content";

function ShotImage({ shot }: { shot: Shot }) {
  return (
    <picture>
      <source srcSet={shot.dark} media="(prefers-color-scheme: dark)" />
      <img src={shot.light} alt={shot.caption} width={shot.width} height={shot.height} loading="lazy" />
    </picture>
  );
}

function Grid({ title, items }: { title?: string; items: { title: string; description: string }[] }) {
  return (
    <section className="band">
      {title && <h2 className="band-title">{title}</h2>}
      <ul className="grid">
        {items.map((item) => (
          <li key={item.title} className="card">
            <h3>{item.title}</h3>
            <p className="secondary">{item.description}</p>
          </li>
        ))}
      </ul>
    </section>
  );
}

export function Landing() {
  return (
    <>
      <header className="nav">
        <a className="brand" href="/" aria-label="Zephyr home">
          <Wind aria-hidden="true" />
          <span>Zephyr</span>
        </a>
        <a className="button button-secondary" href="/app/">
          Open in your browser
        </a>
      </header>

      <main>
        <section className="hero">
          <p className="eyebrow">Mac and iPhone app</p>
          <h1>{meta.tagline}</h1>
          <p className="lede secondary">{meta.description}</p>
          <div className="ctas">
            <a className="button button-primary" href={REPO_URL}>
              <Code2 size={18} aria-hidden="true" />
              Source on GitHub
            </a>
            <a className="button button-secondary" href="/app/">
              <Globe size={18} aria-hidden="true" />
              Zephyr for web
            </a>
          </div>
          <p className="note secondary">Coming soon: no release yet · {meta.requirements}</p>
          <ul className="proof">
            {meta.proof.map((point) => (
              <li key={point}>
                <ArrowRight size={16} aria-hidden="true" />
                {point}
              </li>
            ))}
          </ul>
        </section>

        <figure className="pair">
          <div className="pair-ride">
            <ShotImage shot={rideShot} />
          </div>
          <div className="pair-phone">
            <ShotImage shot={companionShot} />
          </div>
          <figcaption className="secondary">
            Zephyr Ride, with the iPhone as companion: the Mac rides the finish straight in Zephyr World while the
            iPhone shows the numbers, the group, the interval and the next turn.
          </figcaption>
        </figure>

        <section className="band narrow">
          <h2>{meta.problem.title}</h2>
          <p className="secondary">{meta.problem.body}</p>
        </section>

        <section className="band">
          <ol className="steps">
            {meta.steps.map((step, i) => (
              <li key={step.title} className="card">
                <span className="step-number">{i + 1}</span>
                <h3>{step.title}</h3>
                <p className="secondary">{step.body}</p>
              </li>
            ))}
          </ol>
        </section>

        <Grid items={features} />

        {sections.map((section) => {
          const shot = shots[section.id];
          return (
            <section key={section.id} className="band feature" id={section.id}>
              <div>
                <p className="eyebrow">{section.eyebrow}</p>
                <h2>{section.title}</h2>
                <p className="secondary">{section.body}</p>
                <ul className="points">
                  {section.points.map((point) => (
                    <li key={point}>{point}</li>
                  ))}
                </ul>
              </div>
              {shot && (
                <figure className={shot.width === 640 ? "shot narrow-shot" : "shot"}>
                  <ShotImage shot={shot} />
                </figure>
              )}
            </section>
          );
        })}

        <Grid title="And the rest" items={capabilities} />

        <section className="band narrow">
          <h2 className="band-title">Questions</h2>
          {faq.map((item) => (
            <details key={item.q} className="card faq">
              <summary>{item.q}</summary>
              <p className="secondary">{item.a}</p>
            </details>
          ))}
        </section>

        <section className="band narrow closing">
          <h2>Keep getting stronger, rain or shine.</h2>
          <p className="secondary">
            Tell Zephyr how you ride and how much time you have, and it plans the weeks ahead and keeps them up to
            date.
          </p>
          <a className="button button-primary" href={`${REPO_URL}/releases`}>
            Follow releases on GitHub
          </a>
          <p className="note secondary">Coming soon · {meta.requirements}</p>
        </section>
      </main>

      <footer className="footer secondary">
        <a href="https://houwert.dev">houwert.dev</a> · <a href="/privacy">Privacy</a> · <a href="/terms">Terms</a>
      </footer>
    </>
  );
}
