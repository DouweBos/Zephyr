import { CodeXml, LogIn, Wind } from "lucide-react";
import { APP_URL, REPO_URL, SCIENCE_URL, SIGN_IN_URL, type Shot } from "./content";
import type { Segment } from "./evidence";

export function ShotImage({ shot, eager = false }: { shot: Shot; eager?: boolean }) {
  return (
    <picture>
      {shot.dark !== shot.light && <source srcSet={shot.dark} media="(prefers-color-scheme: dark)" />}
      <img
        src={shot.light}
        alt={shot.caption}
        width={shot.width}
        height={shot.height}
        loading={eager ? "eager" : "lazy"}
        decoding="async"
      />
    </picture>
  );
}

/** Prose with bracketed citation numbers linking to the reference list (`referencesHref` when it's on another page). */
export function CitedText({ segments, referencesHref = "" }: { segments: Segment[]; referencesHref?: string }) {
  return (
    <>
      {segments.map((s, i) =>
        "text" in s ? (
          <span key={i}>{s.text}</span>
        ) : (
          <span key={i} className="cite">
            [
            {s.refs.map((n, j) => (
              <span key={n}>
                {j > 0 && ", "}
                <a href={`${referencesHref}#ref-${n}`} aria-label={`Reference ${n}`}>
                  {n}
                </a>
              </span>
            ))}
            ]
          </span>
        ),
      )}
    </>
  );
}

export function Nav({ links }: { links: { label: string; href: string }[] }) {
  return (
    <header className="nav">
      <a className="brand" href="/" aria-label="Zephyr home">
        <Wind aria-hidden="true" />
        <span>Zephyr</span>
      </a>
      <nav className="nav-links" aria-label="Sections">
        {links.map((l) => (
          <a key={l.href} href={l.href}>
            {l.label}
          </a>
        ))}
      </nav>
      <div className="nav-actions">
        <a className="button button-plain button-small nav-sign-in" href={SIGN_IN_URL}>
          <LogIn size={16} aria-hidden="true" />
          Sign in
        </a>
        <a className="button button-primary button-small" href={APP_URL}>
          Open Zephyr
        </a>
      </div>
    </header>
  );
}

export function Footer() {
  return (
    <footer className="footer secondary">
      <a className="brand" href="/" aria-label="Zephyr home">
        <Wind aria-hidden="true" />
        <span>Zephyr</span>
      </a>
      <nav aria-label="Footer">
        <a href={APP_URL}>Zephyr for web</a>
        <a href={SCIENCE_URL}>The science</a>
        <a href={REPO_URL}>
          <CodeXml size={14} aria-hidden="true" />
          GitHub
        </a>
        <a href="/privacy">Privacy</a>
        <a href="/terms">Terms</a>
        <a href="https://houwert.dev">houwert.dev</a>
      </nav>
    </footer>
  );
}

export function SectionRule({ title }: { title: string }) {
  return (
    <div className="rule">
      <span>{title}</span>
    </div>
  );
}
