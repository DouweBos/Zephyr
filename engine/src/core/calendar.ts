// The training calendar: Gregorian, Monday first, in the rider's time zone, as ZephyrKit's `Calendar.training`.
// Instants are ISO 8601 strings in UTC without fractions ("2026-03-02T23:00:00Z"), the way the apps encode dates,
// so they compare as strings and round-trip through the API unchanged.

export type Instant = string;
/** `YYYY-MM-DD` in the rider's time zone. */
export type DayString = string;

const DAY_MS = 86_400_000;

interface Parts {
  year: number;
  month: number;
  day: number;
  hour: number;
  minute: number;
  second: number;
}

const formatters = new Map<string, Intl.DateTimeFormat>();

function formatter(timeZone: string): Intl.DateTimeFormat {
  let f = formatters.get(timeZone);
  if (!f) {
    f = new Intl.DateTimeFormat("en-US", {
      timeZone,
      hourCycle: "h23",
      year: "numeric",
      month: "2-digit",
      day: "2-digit",
      hour: "2-digit",
      minute: "2-digit",
      second: "2-digit",
    });
    formatters.set(timeZone, f);
  }
  return f;
}

export function toMs(instant: Instant): number {
  const ms = Date.parse(instant);
  if (Number.isNaN(ms)) throw new Error(`Bad instant ${instant}`);
  return ms;
}

/** The apps' encoding: whole seconds, `Z`. */
export function fromMs(ms: number): Instant {
  return new Date(Math.floor(ms / 1000) * 1000).toISOString().replace(".000Z", "Z");
}

/** Seconds from `a` to `b`, as `b.timeIntervalSince(a)`. */
export function secondsBetween(a: Instant, b: Instant): number {
  return (toMs(b) - toMs(a)) / 1000;
}

/** `date.addingTimeInterval(seconds)`. */
export function addSeconds(instant: Instant, seconds: number): Instant {
  return fromMs(toMs(instant) + seconds * 1000);
}

export class TrainingCalendar {
  constructor(readonly timeZone: string = "UTC") {}

  /** Wall times already read: Intl's formatToParts is most of the engine's date cost. Callers never mutate them. */
  private readonly seen = new Map<number, Parts>();

  private parts(ms: number): Parts {
    let hit = this.seen.get(ms);
    if (!hit) {
      if (this.seen.size > 8192) this.seen.clear();
      hit = this.readParts(ms);
      this.seen.set(ms, hit);
    }
    return hit;
  }

  private readParts(ms: number): Parts {
    const out: Record<string, number> = {};
    for (const p of formatter(this.timeZone).formatToParts(new Date(ms))) {
      if (p.type !== "literal") out[p.type] = Number(p.value);
    }
    return {
      year: out.year!,
      month: out.month!,
      day: out.day!,
      hour: out.hour === 24 ? 0 : out.hour!,
      minute: out.minute!,
      second: out.second!,
    };
  }

  private offset(ms: number): number {
    const p = this.parts(ms);
    return Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second) - Math.floor(ms / 1000) * 1000;
  }

  /** Local wall time to an instant. A time skipped by a DST change moves forward by the gap; a repeated one takes the earlier. */
  private fromLocal(p: Parts): number {
    const guess = Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second);
    const before = this.offset(guess - DAY_MS / 2);
    const after = this.offset(guess + DAY_MS / 2);
    const matches = [guess - before, guess - after].filter((t) => {
      const q = this.parts(t);
      return q.year === p.year && q.month === p.month && q.day === p.day && q.hour === p.hour && q.minute === p.minute;
    });
    if (matches.length > 0) return Math.min(...matches);
    return guess - before;
  }

  private local(instant: Instant): Parts {
    return this.parts(toMs(instant));
  }

  startOfDay(instant: Instant): Instant {
    const p = this.local(instant);
    return fromMs(this.fromLocal({ ...p, hour: 0, minute: 0, second: 0 }));
  }

  /** `date(byAdding: .day, value:)`: the same wall time `n` days on. */
  addDays(instant: Instant, n: number): Instant {
    const p = this.local(instant);
    const shifted = new Date(Date.UTC(p.year, p.month - 1, p.day + n));
    return fromMs(
      this.fromLocal({
        ...p,
        year: shifted.getUTCFullYear(),
        month: shifted.getUTCMonth() + 1,
        day: shifted.getUTCDate(),
      }),
    );
  }

  /** `date(byAdding: .hour, value:)`: absolute hours. */
  addHours(instant: Instant, n: number): Instant {
    return fromMs(toMs(instant) + n * 3_600_000);
  }

  /** `date(bySettingHour:minute:second:of:)`. */
  setTime(instant: Instant, hour: number, minute = 0, second = 0): Instant {
    const p = this.local(instant);
    return fromMs(this.fromLocal({ ...p, hour, minute, second }));
  }

  /** Calendar days from `a`'s day to `b`'s, as `Calendar.days(from:to:)`. */
  daysBetween(a: Instant, b: Instant): number {
    const p = this.local(a);
    const q = this.local(b);
    return Math.round((Date.UTC(q.year, q.month - 1, q.day) - Date.UTC(p.year, p.month - 1, p.day)) / DAY_MS);
  }

  isSameDay(a: Instant, b: Instant): boolean {
    return this.day(a) === this.day(b);
  }

  /** ISO weekday, Monday 1 to Sunday 7. */
  weekday(instant: Instant): number {
    const p = this.local(instant);
    const js = new Date(Date.UTC(p.year, p.month - 1, p.day)).getUTCDay();
    return js === 0 ? 7 : js;
  }

  hour(instant: Instant): number {
    return this.local(instant).hour;
  }

  minute(instant: Instant): number {
    return this.local(instant).minute;
  }

  /** The Monday that starts the instant's week, at the start of the day. */
  startOfWeek(instant: Instant): Instant {
    return this.startOfDay(this.addDays(instant, 1 - this.weekday(instant)));
  }

  /** `ISO8601.day`: `YYYY-MM-DD` in this time zone. */
  day(instant: Instant): DayString {
    const p = this.local(instant);
    return `${String(p.year).padStart(4, "0")}-${String(p.month).padStart(2, "0")}-${String(p.day).padStart(2, "0")}`;
  }

  /** The start of a `YYYY-MM-DD` day. */
  dayStart(day: DayString): Instant {
    const [year, month, dayOfMonth] = day.split("-").map(Number) as [number, number, number];
    return fromMs(this.fromLocal({ year, month, day: dayOfMonth, hour: 0, minute: 0, second: 0 }));
  }

  /** Year, month and day in this time zone. */
  ymd(instant: Instant): { year: number; month: number; day: number } {
    const p = this.local(instant);
    return { year: p.year, month: p.month, day: p.day };
  }

  /** Every day from `start`'s through `end`'s, each at its start. */
  days(start: Instant, end: Instant): Instant[] {
    const out: Instant[] = [];
    for (let d = this.startOfDay(start); d <= this.startOfDay(end); d = this.addDays(d, 1)) out.push(d);
    return out;
  }
}
