// Just enough XML to read workout files, behaving as Foundation's XMLParser (libxml2's push parser fed the file in one
// chunk) does for ZwoReader: the same elements, attributes and text, and on a broken file the same line number.
import { trimWhitespace, trimWhitespaceAndNewlines } from "../core/swift";
import { utf8Length } from "./text";

export interface XMLNode {
  /** Lowercased, as ZwoReader reads names case-blind. */
  name: string;
  original: string;
  /** Lowercased keys; the first of two keys differing only in case wins. */
  attributes: Record<string, string>;
  children: XMLNode[];
  text: string;
}

export class XMLBroken extends Error {
  constructor(readonly line: number) {
    super(`XML broken at line ${line}`);
  }
}

const NAME_START = /[A-Za-z_:\u00C0-\uFFFF]/;
const NAME_CHAR = /[A-Za-z0-9_:.\-\u00B7\u00C0-\uFFFF]/;
const BLANK = new Set([" ", "\t", "\n", "\r"]);
const PREDEFINED: Record<string, string> = { amp: "&", lt: "<", gt: ">", quot: '"', apos: "'" };

class Halt extends Error {}

/**
 * Parses `text`. libxml2 keeps going after an ending tag that doesn't match (closing the open element), an undefined
 * entity, a bad character reference or a repeated attribute, and halts on the rest. XMLParser then reports the line
 * where it stopped: once anything was wrong it never sends the final chunk, so character data at the very end, with no
 * `<` after it, is left unread; without an error the final chunk reads it, unless it's a single byte.
 */
export function parseXML(text: string): XMLNode {
  const s = text.replace(/^\uFEFF/, "");
  let i = 0;
  let line = 1;
  let failed = false;
  let root: XMLNode | undefined;
  let rootClosed = false;
  const stack: XMLNode[] = [];

  const advance = (n: number) => {
    for (let k = 0; k < n; k++) if (s[i + k] === "\n") line++;
    i += n;
  };
  const halt = (): never => {
    throw new Halt();
  };
  const skipBlanks = () => {
    while (i < s.length && BLANK.has(s[i]!)) advance(1);
  };
  const readName = (): string => {
    if (i >= s.length || !NAME_START.test(s[i]!)) halt();
    let j = i + 1;
    while (j < s.length && NAME_CHAR.test(s[j]!)) j++;
    const name = s.slice(i, j);
    i = j;
    return name;
  };
  // An entity or character reference at `i` (on the `&`): its text, or "" for one libxml2 drops with an error.
  const reference = (): string => {
    const end = s.indexOf(";", i);
    const body = end < 0 ? "" : s.slice(i + 1, end);
    if (end < 0 || !/^(#[0-9]+|#x[0-9A-Fa-f]+|[A-Za-z_:][A-Za-z0-9_:.\-]*)$/.test(body)) halt();
    advance(end + 1 - i);
    if (body.startsWith("#")) {
      const code = body[1] === "x" ? parseInt(body.slice(2), 16) : parseInt(body.slice(1), 10);
      const valid =
        code === 0x9 || code === 0xa || code === 0xd || (code >= 0x20 && code <= 0xd7ff) || (code >= 0xe000 && code <= 0xfffd) ||
        (code >= 0x10000 && code <= 0x10ffff);
      if (!valid) {
        failed = true;
        return "";
      }
      return String.fromCodePoint(code);
    }
    const known = PREDEFINED[body];
    if (known === undefined) {
      failed = true;
      return "";
    }
    return known;
  };
  const skipPast = (terminator: string) => {
    const end = s.indexOf(terminator, i);
    if (end < 0) {
      advance(s.length - i);
      halt();
    }
    advance(end + terminator.length - i);
  };
  // Comments, processing instructions, the declaration and a doctype; true when one was skipped.
  const misc = (): boolean => {
    if (s.startsWith("<!--", i)) {
      skipPast("-->");
      return true;
    }
    if (s.startsWith("<?", i)) {
      skipPast("?>");
      return true;
    }
    if (s.startsWith("<!DOCTYPE", i)) {
      const bracket = s.indexOf("[", i);
      const close = s.indexOf(">", i);
      if (bracket >= 0 && (close < 0 || bracket < close)) skipPast("]");
      skipPast(">");
      return true;
    }
    return false;
  };
  const characters = (chunk: string) => {
    const top = stack[stack.length - 1];
    if (top) top.text += chunk;
  };
  const startTag = () => {
    advance(1);
    const original = readName();
    const attributes: Record<string, string> = {};
    const seen = new Set<string>();
    for (;;) {
      const before = i;
      skipBlanks();
      if (s.startsWith("/>", i) || s[i] === ">") break;
      if (i === before || i >= s.length) halt();
      const key = readName();
      skipBlanks();
      if (s[i] !== "=") halt();
      advance(1);
      skipBlanks();
      const quote = s[i];
      if (quote !== '"' && quote !== "'") halt();
      advance(1);
      let value = "";
      while (i < s.length && s[i] !== quote) {
        const c = s[i]!;
        if (c === "<") halt();
        if (c === "&") value += reference();
        else if (c === "\r") {
          value += " ";
          advance(s[i + 1] === "\n" ? 2 : 1);
        } else {
          value += c === "\n" || c === "\t" ? " " : c;
          advance(1);
        }
      }
      if (i >= s.length) halt();
      advance(1);
      if (seen.has(key)) failed = true;
      seen.add(key);
      const lower = key.toLowerCase();
      if (!(lower in attributes)) attributes[lower] = value;
    }
    const node: XMLNode = { name: original.toLowerCase(), original, attributes, children: [], text: "" };
    stack[stack.length - 1]?.children.push(node);
    if (stack.length === 0) root = node;
    stack.push(node);
    if (s.startsWith("/>", i)) {
      advance(2);
      endElement();
    } else advance(1);
  };
  const endElement = () => {
    const node = stack.pop()!;
    node.text = trimWhitespaceAndNewlines(node.text);
    if (stack.length === 0) rootClosed = true;
  };
  const endTag = () => {
    advance(2);
    const name = readName();
    skipBlanks();
    if (s[i] !== ">") halt();
    advance(1);
    if (name !== stack[stack.length - 1]!.original) failed = true;
    endElement();
  };

  try {
    // Prolog: blanks and misc, then the root's start tag.
    for (;;) {
      skipBlanks();
      if (i >= s.length) break;
      if (misc()) continue;
      if (s[i] === "<" && NAME_START.test(s[i + 1] ?? "")) break;
      halt();
    }
    if (i >= s.length) throw new XMLBroken(0);
    startTag();
    while (!rootClosed) {
      if (i >= s.length) {
        failed = true;
        break;
      }
      if (s[i] === "<") {
        if (s.startsWith("</", i)) endTag();
        else if (s.startsWith("<![CDATA[", i)) {
          const end = s.indexOf("]]>", i);
          if (end < 0) {
            advance(s.length - i);
            halt();
          }
          const data = s.slice(i + 9, end);
          advance(end + 3 - i);
          characters(data);
        } else if (misc()) continue;
        else startTag();
        continue;
      }
      // Character data up to the next markup; at the very end it's read only by the final chunk.
      let end = i;
      while (end < s.length && s[end] !== "<") end++;
      if (end >= s.length) {
        const bytes = utf8Length(s.slice(i));
        if (failed || bytes < 2) break;
      }
      let chunk = "";
      while (i < end) {
        const c = s[i]!;
        if (c === "&") {
          chunk += reference();
          continue;
        }
        if (c === "\r") {
          chunk += "\n";
          advance(s[i + 1] === "\n" ? 2 : 1);
          continue;
        }
        chunk += c;
        advance(1);
      }
      characters(chunk);
    }
    if (rootClosed) {
      for (;;) {
        skipBlanks();
        if (i >= s.length) break;
        if (misc()) continue;
        halt();
      }
    }
  } catch (error) {
    if (error instanceof Halt) throw new XMLBroken(line);
    throw error;
  }
  if (failed || !rootClosed || !root) throw new XMLBroken(line);
  return root;
}

export const xmlChild = (node: XMLNode, name: string): XMLNode | undefined => node.children.find((c) => c.name === name);

/** `Double(attribute.trimmed)`, finite only. */
export function xmlNumber(node: XMLNode, attribute: string, parse: (t: string) => number | null): number | undefined {
  const raw = node.attributes[attribute];
  if (raw === undefined) return undefined;
  const value = parse(trimWhitespace(raw));
  return value !== null && Number.isFinite(value) ? value : undefined;
}
