// Writes src/landing/evidence.generated.json from the Evidence sections of the engine specs, which the science page cites.
// Usage: node scripts/evidence.mjs [--check]
import { existsSync, readdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const SPEC_DIR = resolve(here, "../../spec/engine");
export const OUTPUT = resolve(here, "../src/landing/evidence.generated.json");
const SOURCE = "https://github.com/DouweBos/Zephyr/tree/main/spec/engine";

// The training model's specs; the ride's and devices' specs cite manuals and protocols.
export const SPECS = [
  "training-load", "ftp-estimation", "ftp-prediction", "power-zones", "fitness-tests", "periodization", "week-planner",
  "replanning", "readiness", "strength-load", "workout-library", "zone-nudges", "rider-profile", "progression",
];

/** One Evidence line: `- [E1] Authors (2017). Title. Journal. doi:… Supports: … Grade: …`; practice sources may lack a year or DOI. */
export function parseSource(line) {
  const m = line.match(/^- \[(E\d+)\]\s+(.*)$/);
  if (!m) return null;
  const [, id, rest] = m;

  const gradeMatch = rest.match(/\s+Grade:\s*([a-z-]+)\.?\s*$/i);
  const grade = gradeMatch ? gradeMatch[1].toLowerCase() : null;
  const withoutGrade = gradeMatch ? rest.slice(0, gradeMatch.index) : rest;

  const supportsIdx = withoutGrade.indexOf(" Supports: ");
  const supports = supportsIdx >= 0 ? withoutGrade.slice(supportsIdx + " Supports: ".length).trim() : null;
  let citation = (supportsIdx >= 0 ? withoutGrade.slice(0, supportsIdx) : withoutGrade).trim();

  let doi = null;
  const doiMatch = citation.match(/\s*doi:\s*(\S+?)\.?(?=\s|$)/i);
  if (doiMatch) {
    doi = doiMatch[1];
    citation = (citation.slice(0, doiMatch.index) + citation.slice(doiMatch.index + doiMatch[0].length)).trim();
  }
  let url = doi ? `https://doi.org/${doi}` : null;
  const urlMatch = citation.match(/\s*(https?:\/\/\S+?)\.?(?=\s|$)/);
  if (urlMatch) {
    url ??= urlMatch[1];
    citation = (citation.slice(0, urlMatch.index) + citation.slice(urlMatch.index + urlMatch[0].length)).trim();
  }
  citation = citation.replace(/\.$/, "");

  let authors;
  let year = null;
  let work;
  const yearMatch = citation.match(/^(.*?)\s*\((\d{4})[a-z]?\)\.\s*(.*)$/);
  if (yearMatch) {
    [, authors, year, work] = yearMatch;
    year = Number(year);
  } else {
    const dot = citation.indexOf(". ");
    authors = dot >= 0 ? citation.slice(0, dot) : citation;
    work = dot >= 0 ? citation.slice(dot + 2) : "";
  }

  // The venue is the last sentence; titles may end in "?" or "!".
  const split = work.match(/^(.*[.?!])\s+([^.?!]+)$/);
  const title = split ? split[1].replace(/\.$/, "") : work;
  const venue = split ? split[2] : null;

  return { id, authors, year, title, venue, doi, url, supports, grade };
}

export function parseSpec(md) {
  const title = md.match(/^#\s+(.+)$/m)?.[1]?.trim() ?? null;
  const section = md.match(/^## Evidence\s*\n([\s\S]*?)(?=^## |(?![\s\S]))/m);
  if (!section) return null;
  const body = section[1];
  const lastReviewed = body.match(/^Last reviewed:\s*(\d{4}-\d{2}-\d{2})/m)?.[1] ?? null;
  const sources = {};
  for (const line of body.split("\n")) {
    const source = parseSource(line.trim());
    if (source) {
      const { id, ...rest } = source;
      sources[id] = rest;
    }
  }
  return { title, lastReviewed, sources };
}

export function render() {
  const specs = {};
  for (const file of readdirSync(SPEC_DIR).filter((f) => SPECS.includes(f.replace(/\.md$/, ""))).sort()) {
    const spec = parseSpec(readFileSync(resolve(SPEC_DIR, file), "utf8"));
    if (spec && Object.keys(spec.sources).length > 0) specs[file.replace(/\.md$/, "")] = spec;
  }
  return `${JSON.stringify({ source: SOURCE, specs }, null, 2)}\n`;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const json = render();
  const current = existsSync(OUTPUT) ? readFileSync(OUTPUT, "utf8") : "";
  if (process.argv.includes("--check")) {
    if (current !== json) {
      console.error("src/landing/evidence.generated.json is out of date: run `npm run evidence`");
      process.exit(1);
    }
    // Rewriting an unchanged file would restart `wrangler dev`'s watched build forever.
  } else if (current !== json) {
    writeFileSync(OUTPUT, json);
  }
}
