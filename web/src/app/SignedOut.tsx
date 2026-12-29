import { Laptop, LogIn, Smartphone, Wind } from "lucide-react";

/** The signed-out shell: a placeholder until sign-in, Sample plans and the library arrive. */
export function SignedOut() {
  return (
    <div className="shell">
      <header className="topbar">
        <a className="brand" href="/" aria-label="Zephyr home">
          <Wind aria-hidden="true" />
          <span>Zephyr</span>
        </a>
      </header>
      <main className="column">
        <section className="card stack" aria-labelledby="signed-out-title">
          <h1 id="signed-out-title">Zephyr for web</h1>
          <p className="secondary">
            Plan, review and edit your training from any browser: today's sessions, the next four weeks, your
            progress and the workout library.
          </p>
          <div>
            <button type="button" className="button button-primary" disabled aria-label="Sign in, coming soon">
              <LogIn size={18} aria-hidden="true" />
              Sign in
            </button>
          </div>
          <p className="secondary small">Sign-in is coming soon.</p>
        </section>
        <section className="card stack" aria-labelledby="ride-title">
          <h2 id="ride-title">Ride with Zephyr for Mac or the iPhone app</h2>
          <p className="secondary">The web plans; rides, the trainer and Zephyr Ride stay on your Mac and iPhone.</p>
          <ul className="devices">
            <li>
              <Laptop size={18} aria-hidden="true" /> Zephyr for Mac
            </li>
            <li>
              <Smartphone size={18} aria-hidden="true" /> Zephyr for iPhone
            </li>
          </ul>
        </section>
      </main>
    </div>
  );
}
