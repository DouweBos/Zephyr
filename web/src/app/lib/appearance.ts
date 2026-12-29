// System, Light or Dark, kept in this browser; theme.css reads `data-appearance` on the root.
export type Appearance = "system" | "light" | "dark";
const KEY = "zephyr.appearance";

export function storedAppearance(): Appearance {
  const v = window.localStorage.getItem(KEY);
  return v === "light" || v === "dark" ? v : "system";
}

export function applyAppearance(next: Appearance = storedAppearance()): void {
  window.localStorage.setItem(KEY, next);
  if (next === "system") delete document.documentElement.dataset.appearance;
  else document.documentElement.dataset.appearance = next;
}
