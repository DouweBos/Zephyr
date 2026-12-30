import { type ReactNode, useEffect } from "react";
import { Wind } from "lucide-react";
import { useSession } from "../auth/session";
import { Link } from "../lib/Link";
import { navigate, useRoute } from "../lib/router";
import { type NavItem, PHONE_TABS, SIGNED_IN, SIGNED_OUT, selected } from "./nav";
import { Toasts } from "./Toasts";

/** Sidebar from 600 px (icons only up to 900), top bar and tab bar below. */
export function Shell({ children }: { children: ReactNode }) {
  const signedIn = useSession((s) => s.status === "signedIn");
  const account = useSession((s) => s.account);
  const route = useRoute();
  const items = signedIn ? SIGNED_IN : SIGNED_OUT;
  const current = items.find((i) => i.owns.includes(route.pattern ?? ""));
  const tabs = signedIn ? items.filter((i) => PHONE_TABS.includes(i.path)) : items;
  const tab = signedIn ? selected(tabs, route.pattern) : current;

  // ⌘1 to ⌘8 (Ctrl elsewhere) open the sidebar's items.
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (!(e.metaKey || e.ctrlKey) || e.altKey || e.shiftKey) return;
      const n = Number(e.key);
      if (!Number.isInteger(n) || n < 1 || n > items.length) return;
      e.preventDefault();
      navigate(items[n - 1]!.path);
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [items]);

  return (
    <div className="app-shell">
      <a className="skip-link" href="#main">
        Skip to content
      </a>
      <nav className="sidebar" aria-label="Zephyr">
        <a className="brand" href="/" aria-label="Zephyr home">
          <Wind aria-hidden="true" />
          <span className="label">Zephyr</span>
        </a>
        <ul>
          {items.map((item) => (
            <NavLink key={item.path} item={item} active={item === current} />
          ))}
        </ul>
      </nav>
      <header className="phone-bar">
        <a className="brand" href="/" aria-label="Zephyr home">
          <Wind aria-hidden="true" />
          <span>Zephyr</span>
        </a>
        {signedIn ? (
          <Link to="/settings" className="avatar" aria-label="Account and settings">
            {account?.imageUrl ? <img src={account.imageUrl} alt="" /> : <span aria-hidden="true">{initials(account?.name)}</span>}
          </Link>
        ) : null}
      </header>
      <main id="main" className="content" tabIndex={-1}>
        {children}
      </main>
      <nav className="tabbar" aria-label="Tabs">
        <ul>
          {tabs.map((item) => (
            <NavLink key={item.path} item={item} active={item === tab} />
          ))}
        </ul>
      </nav>
      <Toasts />
    </div>
  );
}

function NavLink({ item, active }: { item: NavItem; active: boolean }) {
  const Icon = item.icon;
  return (
    <li>
      <Link to={item.path} className={active ? "nav-item active" : "nav-item"} aria-current={active ? "page" : undefined} title={item.title}>
        <Icon size={20} aria-hidden="true" />
        <span className="label">{item.title}</span>
      </Link>
    </li>
  );
}

function initials(name: string | undefined): string {
  return (name ?? "R")
    .split(/\s+/)
    .map((p) => p[0])
    .join("")
    .slice(0, 2)
    .toUpperCase();
}
