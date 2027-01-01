import { Bike, BookOpen, CalendarDays, LayoutList, Link2, LogIn, type LucideIcon, Settings, Sun, TrendingUp } from "lucide-react";

export interface NavItem {
  path: string;
  title: string;
  icon: LucideIcon;
  /** Patterns that count as this item, for the selection. */
  owns: string[];
}

// Today ↔ sun.max, Plan ↔ calendar, Progress ↔ chart.line.uptrend, Library ↔ books, Sample plans ↔ list, Connections ↔ link.
export const SIGNED_IN: NavItem[] = [
  { path: "/today", title: "Today", icon: Sun, owns: ["/today", "/sessions/:id"] },
  { path: "/plan", title: "Plan", icon: CalendarDays, owns: ["/plan", "/plan/shape"] },
  { path: "/progress", title: "Progress", icon: TrendingUp, owns: ["/progress", "/progress/achievements", "/activities", "/activities/:id"] },
  { path: "/library", title: "Library", icon: BookOpen, owns: ["/library", "/library/new", "/library/yours/:id", "/library/:workoutId", "/library/strength/:sessionId", "/library/exercises/:exerciseId"] },
  // Zephyr Ride ↔ bicycle.
  { path: "/ride", title: "Zephyr Ride", icon: Bike, owns: ["/ride", "/ride/:routeId"] },
  { path: "/sample-plans", title: "Sample plans", icon: LayoutList, owns: ["/sample-plans", "/sample-plans/:id"] },
  { path: "/connections", title: "Connections", icon: Link2, owns: ["/connections"] },
  { path: "/settings", title: "Settings", icon: Settings, owns: ["/settings"] },
];

export const SIGNED_OUT: NavItem[] = [
  { path: "/sample-plans", title: "Sample plans", icon: LayoutList, owns: ["/sample-plans", "/sample-plans/:id"] },
  { path: "/library", title: "Library", icon: BookOpen, owns: ["/library", "/library/:workoutId", "/library/strength/:sessionId", "/library/exercises/:exerciseId"] },
  { path: "/sign-in", title: "Sign in", icon: LogIn, owns: ["/sign-in"] },
];

/** The phone's tab bar, as on iPhone: Library and Sample plans hang off Plan, Connections off Settings, Zephyr Ride off Today. */
export const PHONE_TABS = ["/today", "/plan", "/progress", "/settings"];

export function selected(items: NavItem[], pattern: string | null): NavItem | undefined {
  if (!pattern) return undefined;
  const direct = items.find((i) => i.owns.includes(pattern));
  if (direct) return direct;
  // On a phone the hidden items' screens light their parent tab.
  if (pattern.startsWith("/library") || pattern.startsWith("/sample-plans")) return items.find((i) => i.path === "/plan");
  if (pattern === "/connections") return items.find((i) => i.path === "/settings");
  if (pattern.startsWith("/ride")) return items.find((i) => i.path === "/today");
  return undefined;
}
