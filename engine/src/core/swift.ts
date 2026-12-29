// Swift's arithmetic where JavaScript's differs, so the port computes exactly what ZephyrKit did.

/** `Double.rounded()`: to nearest, halves away from zero (Math.round sends -2.5 to -2). */
export function round(x: number): number {
  return x < 0 ? -Math.round(-x) : Math.round(x);
}

/** `Int(x)`: truncates towards zero. */
export function int(x: number): number {
  return Math.trunc(x);
}

/** `a / b` on Ints: truncates towards zero. */
export function idiv(a: number, b: number): number {
  return Math.trunc(a / b);
}

/** `Double.rounded(.down)`. */
export const floor = Math.floor;

/** Swift's `min`/`max` on two values return the first when equal; JS's agree for numbers, but keep NaN out. */
export function clamp(x: number, low: number, high: number): number {
  return Math.min(Math.max(x, low), high);
}

/** `Int("…")`: an optional sign and decimal digits only. */
export function parseInt10(text: string): number | null {
  return /^[+-]?\d+$/.test(text) ? Number(text) : null;
}

/** `Double("…")`: a decimal or hex float, `inf`, `nan`; no surrounding spaces. */
export function parseDouble(text: string): number | null {
  if (/^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?$/.test(text)) return Number(text);
  if (/^[+-]?(inf|infinity)$/i.test(text)) return text.startsWith("-") ? -Infinity : Infinity;
  if (/^[+-]?nan$/i.test(text)) return NaN;
  return null;
}

/** `reduce(0, +)` left to right, as Swift sums. */
export function sum(values: readonly number[]): number {
  let total = 0;
  for (const v of values) total += v;
  return total;
}

/** `array.min(by:)`: the first of the smallest, as Swift keeps the first on ties. */
export function minBy<T>(items: readonly T[], less: (a: T, b: T) => boolean): T | undefined {
  let best: T | undefined;
  let found = false;
  for (const item of items) {
    if (!found || less(item, best as T)) {
      best = item;
      found = true;
    }
  }
  return best;
}

/** `array.max(by:)`: the first of the largest, as Swift keeps the first on ties. */
export function maxBy<T>(items: readonly T[], less: (a: T, b: T) => boolean): T | undefined {
  let best: T | undefined;
  let found = false;
  for (const item of items) {
    if (!found || less(best as T, item)) {
      best = item;
      found = true;
    }
  }
  return best;
}

/** `array.max()` on numbers, nil when empty. */
export function maxOf(values: readonly number[]): number | undefined {
  return values.length === 0 ? undefined : values.reduce((a, b) => (b > a ? b : a));
}

/** `array.min()` on numbers, nil when empty. */
export function minOf(values: readonly number[]): number | undefined {
  return values.length === 0 ? undefined : values.reduce((a, b) => (b < a ? b : a));
}

/** `sorted(by:)`: a stable sort, as Swift's is, by a strict "less" predicate. */
export function sortedBy<T>(items: readonly T[], less: (a: T, b: T) => boolean): T[] {
  return [...items].sort((a, b) => (less(a, b) ? -1 : less(b, a) ? 1 : 0));
}

const MASK64 = (1n << 64n) - 1n;

/** UInt64 arithmetic with Swift's wrapping operators (`&*`, `&+`). */
export const u64 = {
  mul: (a: bigint, b: bigint): bigint => (a * b) & MASK64,
  add: (a: bigint, b: bigint): bigint => (a + b) & MASK64,
  sub: (a: bigint, b: bigint): bigint => (a - b) & MASK64,
  xor: (a: bigint, b: bigint): bigint => (a ^ b) & MASK64,
  from: (n: number | bigint): bigint => BigInt.asUintN(64, BigInt(n)),
};

/** `Int` (64-bit) multiplication with `&*`: wraps on overflow. */
export function wrappingMulInt(a: number, b: number): number {
  return Number(BigInt.asIntN(64, BigInt(a) * BigInt(b)));
}

/**
 * `String.split(separator:maxSplits:)` with Swift's default of omitting empty pieces; omitted pieces don't count
 * towards `maxSplits`.
 */
export function split(text: string, separator: string, maxSplits = Number.POSITIVE_INFINITY): string[] {
  const chars = [...text];
  const result: string[] = [];
  let start = 0;
  const append = (end: number): boolean => {
    if (start === end) return false;
    result.push(chars.slice(start, end).join(""));
    return true;
  };
  if (maxSplits === 0 || chars.length === 0) {
    append(chars.length);
    return result;
  }
  let end = 0;
  while (end !== chars.length) {
    if (chars[end] === separator) {
      const appended = append(end);
      end += 1;
      start = end;
      if (appended && result.length === maxSplits) break;
      continue;
    }
    end += 1;
  }
  if (start !== chars.length) result.push(chars.slice(start).join(""));
  return result;
}

/** `trimmingCharacters(in: .whitespaces)`: spaces and tabs, not newlines. */
export function trimWhitespace(text: string): string {
  return text.replace(/^[\p{Zs}\t]+|[\p{Zs}\t]+$/gu, "");
}

/** `trimmingCharacters(in: .whitespacesAndNewlines)`. */
export function trimWhitespaceAndNewlines(text: string): string {
  return text.replace(/^[\p{Zs}\t\n\r\u000B\u000C\u0085\u2028\u2029]+|[\p{Zs}\t\n\r\u000B\u000C\u0085\u2028\u2029]+$/gu, "");
}

/**
 * `String(format: "%.<digits>f", x)`: the exact binary value rounded, ties to even, as printf does (`toFixed` sends
 * exact ties up: 2.25 is "2.3" there and "2.2" in Swift).
 */
export function formatFixed(x: number, digits: number): string {
  if (!Number.isFinite(x)) return String(x);
  const view = new DataView(new ArrayBuffer(8));
  view.setFloat64(0, Math.abs(x));
  const bits = view.getBigUint64(0);
  const exponentBits = Number((bits >> 52n) & 0x7ffn);
  const fraction = bits & ((1n << 52n) - 1n);
  const mantissa = exponentBits === 0 ? fraction : fraction | (1n << 52n);
  const exponent = (exponentBits === 0 ? 1 : exponentBits) - 1075;
  // |x| · 10^digits · 2 is an odd integer exactly when |x| sits halfway between two outputs.
  const shift = -(exponent + 1);
  const q = mantissa * 10n ** BigInt(digits);
  if (shift > 0 && q % (1n << BigInt(shift)) === 0n && (q >> BigInt(shift)) % 2n === 1n) {
    let n = ((q >> BigInt(shift)) - 1n) / 2n;
    if (n % 2n === 1n) n += 1n;
    const text = n.toString().padStart(digits + 1, "0");
    const body = digits === 0 ? text : `${text.slice(0, -digits)}.${text.slice(-digits)}`;
    return x < 0 ? `-${body}` : body;
  }
  return x.toFixed(digits);
}
