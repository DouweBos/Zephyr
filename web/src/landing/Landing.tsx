import { ArrowRight, Check, CodeXml, Globe } from "lucide-react";
import {
  APP_URL,
  capabilities,
  companionShot,
  faq,
  heroShot,
  meta,
  REPO_URL,
  SAMPLE_PLANS_URL,
  SCIENCE_URL,
} from "./content";
import { Platforms, ScienceTeaser, Tour } from "./sections";
import { Footer, Nav, SectionRule, ShotImage } from "./ui";

const NAV_LINKS = [
  { label: "Features", href: "#features" },
  { label: "Zephyr Ride", href: "#ride" },
  { label: "The science", href: "#science" },
];

export function Landing() {
  return (
    <>
      <Nav links={NAV_LINKS} />

      <main>
        <section className="hero">
          <p className="eyebrow">Mac, iPhone and web</p>
          <h1>{meta.tagline}</h1>
          <p className="lede secondary">{meta.description}</p>
          <div className="ctas">
            <a className="button button-primary" href={APP_URL}>
              <Globe size={18} aria-hidden="true" />
              Open Zephyr for web
            </a>
            <a className="button button-secondary" href={SAMPLE_PLANS_URL}>
              Browse sample plans
            </a>
          </div>
          <p className="note secondary">
            Zephyr for web is open today · Mac app coming soon ·{" "}
            <a href={SCIENCE_URL}>The science behind it</a>
          </p>
        </section>

        <figure className="hero-shots">
          <div className="hero-ride">
            <ShotImage shot={heroShot} eager />
          </div>
          <div className="hero-phone">
            <ShotImage shot={companionShot} eager />
          </div>
          <figcaption className="secondary">
            <strong>Zephyr Ride, with the iPhone as companion.</strong> {heroShot.caption} The iPhone shows the numbers,
            the interval and the next turn.
          </figcaption>
        </figure>

        <ul className="proof">
          {meta.proof.map((point) => (
            <li key={point}>
              <Check size={16} aria-hidden="true" />
              {point}
            </li>
          ))}
        </ul>

        <section className="band narrow">
          <h2>{meta.problem.title}</h2>
          <p className="secondary lede">{meta.problem.body}</p>
        </section>

        <section className="band" aria-label="How it works">
          <SectionRule title="How it works" />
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

        <Tour />

        <ScienceTeaser />

        <Platforms />

        <section className="band">
          <SectionRule title="And the rest" />
          <ul className="grid">
            {capabilities.map((item) => (
              <li key={item.title} className="card">
                <h3>{item.title}</h3>
                <p className="secondary">{item.description}</p>
              </li>
            ))}
          </ul>
        </section>

        <section className="band narrow">
          <SectionRule title="Questions" />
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
          <div className="ctas">
            <a className="button button-primary" href={APP_URL}>
              Open Zephyr for web
              <ArrowRight size={18} aria-hidden="true" />
            </a>
            <a className="button button-secondary" href={`${REPO_URL}/releases`}>
              <CodeXml size={18} aria-hidden="true" />
              Follow the Mac app's releases
            </a>
          </div>
          <p className="note secondary">Mac app coming soon · {meta.requirements}</p>
        </section>
      </main>

      <Footer />
    </>
  );
}
