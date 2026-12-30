// The states every screen shares: skeletons at their final size, the failure card, empty states, the page frame.
import { type ReactNode, useEffect } from "react";
import { CloudOff, RefreshCw, WifiOff } from "lucide-react";
import { matchRoute } from "../lib/routes";
import { captureScreen } from "../lib/telemetry";

export function Page({ title, subtitle, actions, children, wide }: { title: string; subtitle?: ReactNode; actions?: ReactNode; children: ReactNode; wide?: boolean }) {
  useEffect(() => {
    document.title = `${title} · Zephyr`;
    const pattern = matchRoute(window.location.pathname);
    if (pattern) captureScreen(pattern);
  }, [title]);
  return (
    <div className={wide ? "page wide" : "page"}>
      <header className="page-header">
        <div>
          <h1>{title}</h1>
          {subtitle ? <p className="secondary page-subtitle">{subtitle}</p> : null}
        </div>
        {actions ? <div className="page-actions">{actions}</div> : null}
      </header>
      {children}
    </div>
  );
}

/** A card's placeholder at its final height, so nothing jumps and no default value flashes. */
export function Skeleton({ height = 120, count = 1 }: { height?: number; count?: number }) {
  return (
    <div className="stack" aria-busy="true" aria-label="Loading">
      {Array.from({ length: count }, (_, i) => (
        <div key={i} className="card skeleton" style={{ height }} />
      ))}
    </div>
  );
}

export function Failure({ message, retry }: { message?: string | null; retry: () => void }) {
  return (
    <section className="card state-card" role="alert">
      <CloudOff size={28} aria-hidden="true" className="secondary" />
      <h2>Couldn't reach Zephyr</h2>
      {message ? <p className="secondary">{message}</p> : null}
      <button type="button" className="button button-secondary" onClick={retry}>
        <RefreshCw size={16} aria-hidden="true" /> Try again
      </button>
    </section>
  );
}

export function Empty({ icon, title, children }: { icon: ReactNode; title: string; children?: ReactNode }) {
  return (
    <section className="card state-card">
      {icon}
      <h2>{title}</h2>
      {children}
    </section>
  );
}

/** Covers every screen while the browser is offline: nothing edits without the backend. */
export function OfflineOverlay() {
  return (
    <div className="offline" role="alertdialog" aria-modal="true" aria-labelledby="offline-title">
      <div className="card state-card">
        <WifiOff size={28} aria-hidden="true" className="secondary" />
        <h2 id="offline-title">You're offline</h2>
        <p className="secondary">Zephyr for web needs a connection.</p>
        <button type="button" className="button button-primary" onClick={() => window.location.reload()}>
          <RefreshCw size={16} aria-hidden="true" /> Try again
        </button>
      </div>
    </div>
  );
}
