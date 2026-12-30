import { ArrowLeft, ArrowRight } from "lucide-react";
import { useEffect } from "react";
import { APP_URL, chartShots, REPO_URL } from "./content";
import { type Reference, zephyrEvidenceSourceUrl, zephyrScience } from "./evidence";
import { CitedText, Footer, Nav, SectionRule, ShotImage } from "./ui";

// The sports-science-review skill's grades, as the engine specs use them.
const GRADES: { grade: string; means: string }[] = [
  { grade: "strong", means: "a meta-analysis or several consistent trials in a relevant group" },
  { grade: "moderate", means: "one good trial, or consistent controlled or observational studies" },
  { grade: "limited", means: "small, indirect (another sport, elite only) or conflicting" },
  { grade: "practice", means: "coaching convention with no controlled evidence behind it" },
];

function formatDate(iso: string): string {
  return new Date(`${iso}T12:00:00Z`).toLocaleDateString("en-GB", {
    day: "numeric",
    month: "long",
    year: "numeric",
    timeZone: "UTC",
  });
}

const specUrl = (spec: string) => `${REPO_URL}/blob/main/spec/engine/${spec}.md#evidence`;

function Grade({ grade }: { grade: string | null }) {
  return grade ? <span className={`grade grade-${grade}`}>{grade}</span> : null;
}

function ReferenceItem({ reference: r }: { reference: Reference }) {
  const specs = [...new Set(r.keys.map((k) => k.split(":")[0]))];
  return (
    <li id={`ref-${r.number}`} className="reference">
      <span className="reference-number">{r.number}</span>
      <div>
        <p>
          <span className="secondary">{r.authors}</span>
          {r.year ? ` (${r.year}). ` : ". "}
          <strong>{r.title}</strong>
          {r.venue ? `. ${r.venue}.` : "."}{" "}
          {r.url && (
            <a className="reference-link" href={r.url} target="_blank" rel="noopener noreferrer">
              {r.doi ? `doi:${r.doi}` : r.url.replace(/^https?:\/\//, "")}
            </a>
          )}
        </p>
        <p className="reference-meta">
          <Grade grade={r.grade} />
          <span className="secondary">
            cited in{" "}
            {specs.map((spec, i) => (
              <span key={spec}>
                {i > 0 && ", "}
                <a href={specUrl(spec)} target="_blank" rel="noopener noreferrer">
                  {spec}
                </a>
              </span>
            ))}
          </span>
        </p>
      </div>
    </li>
  );
}

export function Science() {
  const { topics, references, lastReviewed } = zephyrScience;
  // The browser looks for `#ref-29` before React has drawn it, so a link from the landing page lands at the top.
  useEffect(() => {
    if (location.hash) document.getElementById(decodeURIComponent(location.hash.slice(1)))?.scrollIntoView();
  }, []);
  return (
    <>
      <Nav links={[{ label: "Zephyr", href: "/" }, { label: "References", href: "#references" }]} />

      <main>
        <header className="hero science-hero">
          <a className="text-link back" href="/">
            <ArrowLeft size={16} aria-hidden="true" />
            Zephyr
          </a>
          <p className="eyebrow">The science</p>
          <h1>The research behind the plan</h1>
          <p className="lede secondary">
            Every rule in Zephyr's planner is written up with the studies behind it, and each study is graded for how
            far it carries. Where a number is coaching convention or Zephyr's own call rather than evidence, the spec
            says so, and so does this page.
          </p>
          <dl className="stats">
            <div>
              <dt>Sources cited</dt>
              <dd>{references.length}</dd>
            </div>
            <div>
              <dt>Topics</dt>
              <dd>{topics.length}</dd>
            </div>
            {lastReviewed && (
              <div>
                <dt>Last reviewed</dt>
                <dd>{formatDate(lastReviewed)}</dd>
              </div>
            )}
          </dl>
          <nav className="chips" aria-label="Topics">
            {topics.map((t) => (
              <a key={t.id} href={`#${t.id}`}>
                {t.title}
              </a>
            ))}
            <a href="#references">References</a>
          </nav>
        </header>

        {topics.map((topic, index) => {
          const chart = chartShots[topic.id];
          return (
            <section key={topic.id} id={topic.id} className="band narrow topic">
              <span className="topic-number">{String(index + 1).padStart(2, "0")}</span>
              <h2>{topic.title}</h2>
              {topic.paragraphs.map((p, i) => (
                <p key={i} className="secondary">
                  <CitedText segments={p} />
                </p>
              ))}
              {chart && (
                <figure className="topic-chart">
                  <ShotImage shot={chart} />
                  <figcaption className="secondary">{chart.caption}</figcaption>
                </figure>
              )}
            </section>
          );
        })}

        <section id="references" className="band narrow">
          <SectionRule title="References" />
          <dl className="grades card">
            {GRADES.map((g) => (
              <div key={g.grade}>
                <dt>
                  <Grade grade={g.grade} />
                </dt>
                <dd className="secondary">{g.means}</dd>
              </div>
            ))}
          </dl>
          <ol className="references">
            {references.map((r) => (
              <ReferenceItem key={r.number} reference={r} />
            ))}
          </ol>
          <p className="note secondary">
            Taken from the Evidence sections of <a href={zephyrEvidenceSourceUrl}>Zephyr's engine specs</a> each time
            this page is built. A grade is the spec's own, from the topic that first cites the source here.
          </p>
        </section>

        <section className="band narrow closing">
          <h2>Training you can check.</h2>
          <p className="secondary">Zephyr plans the weeks ahead on these rules, and keeps them up to date as you ride.</p>
          <div className="ctas">
            <a className="button button-primary" href={APP_URL}>
              Open Zephyr for web
              <ArrowRight size={18} aria-hidden="true" />
            </a>
            <a className="button button-secondary" href="/">
              Back to Zephyr
            </a>
          </div>
        </section>
      </main>

      <Footer />
    </>
  );
}
