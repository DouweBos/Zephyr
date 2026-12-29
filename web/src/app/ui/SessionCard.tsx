import type { ReactNode } from "react";
import { CheckCircle2, Loader2 } from "lucide-react";
import { minutes } from "../lib/format";
import { Link } from "../lib/Link";
import type { PlannedSession } from "../lib/engine";
import { sessionInfo, useCatalog } from "../stores/catalog";
import { CATEGORY_ICONS, CATEGORY_ZONES, StrengthIcon, zoneColor } from "./icons";

/** A planned session as a compact card coloured by what it trains, opening its detail. */
export function SessionCard({ session, busy, trailing, compact, linkless }: { session: PlannedSession; busy?: boolean; trailing?: ReactNode; compact?: boolean; linkless?: boolean }) {
  const library = useCatalog((s) => s.library);
  const info = sessionInfo(library, session);
  const zone = info.category ? CATEGORY_ZONES[info.category] ?? 2 : 3;
  const Icon = info.isRide ? (info.category ? CATEGORY_ICONS[info.category] : undefined) ?? CATEGORY_ICONS.endurance! : StrengthIcon;
  const color = info.isRide ? zoneColor(zone) : "var(--text-secondary)";
  const detail = `${minutes(session.durationMinutes)} · ${Math.round(session.plannedTSS)} TSS${info.isRide && info.variant === "outdoor" ? " · Outdoor" : ""}`;
  const body = (
    <>
      <div className="title">{info.name}</div>
      <div className="secondary small mono">
        {detail}
        {session.status === "skipped" ? " · Skipped" : session.status === "missed" ? " · Missed" : ""}
      </div>
    </>
  );
  return (
    <div className={`session-card ${session.status}${busy ? " busy" : ""}`} aria-busy={busy || undefined}>
      <span className="swatch" style={{ background: color }} aria-hidden="true" />
      <Icon size={compact ? 16 : 20} className="session-icon" style={{ color }} aria-hidden="true" />
      {linkless ? (
        <div className="grow">{body}</div>
      ) : (
        <Link to={`/sessions/${encodeURIComponent(session.id)}`} className="grow card-link">
          {body}
        </Link>
      )}
      {session.status === "completed" ? <CheckCircle2 size={18} className="done-check" aria-label="Done" /> : null}
      {busy ? <Loader2 size={18} className="spin secondary" aria-label="Working" /> : trailing}
    </div>
  );
}
