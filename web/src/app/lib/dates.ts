// Calendar days as the API writes them (`2027-01-04`), in the browser's time zone.

export function dayString(d: Date): string {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, "0");
  const day = String(d.getDate()).padStart(2, "0");
  return `${y}-${m}-${day}`;
}

export function parseDay(day: string): Date {
  const [y, m, d] = day.split("-").map(Number);
  return new Date(y!, m! - 1, d!);
}

export function addDays(day: string, n: number): string {
  const d = parseDay(day);
  d.setDate(d.getDate() + n);
  return dayString(d);
}

/** The Monday of `day`'s week. */
export function mondayOf(day: string): string {
  const d = parseDay(day);
  return addDays(day, -((d.getDay() + 6) % 7));
}

export function today(now: Date = new Date()): string {
  return dayString(now);
}

/** An engine instant (`2027-01-04T05:00:00Z`) as a day in this browser. */
export function dayOfInstant(instant: string): string {
  return dayString(new Date(instant));
}

const weekdayFmt = new Intl.DateTimeFormat("en-GB", { weekday: "long" });
const shortWeekdayFmt = new Intl.DateTimeFormat("en-GB", { weekday: "short" });
const dateFmt = new Intl.DateTimeFormat("en-GB", { day: "numeric", month: "short" });
const longFmt = new Intl.DateTimeFormat("en-GB", { weekday: "long", day: "numeric", month: "long" });

export const weekday = (day: string) => weekdayFmt.format(parseDay(day));
export const shortWeekday = (day: string) => shortWeekdayFmt.format(parseDay(day));
export const shortDate = (day: string) => dateFmt.format(parseDay(day));
export const longDate = (day: string) => longFmt.format(parseDay(day));

/** "Today", "Tomorrow", or the weekday and date. */
export function relativeDay(day: string, now: string = today()): string {
  if (day === now) return "Today";
  if (day === addDays(now, 1)) return "Tomorrow";
  if (day === addDays(now, -1)) return "Yesterday";
  return `${shortWeekday(day)} ${shortDate(day)}`;
}
