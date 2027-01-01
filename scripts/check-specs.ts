// Checks `spec/`: the sections in order, their Status lines, the Conformance table, and that every
// cited preview, test, link and implementation path exists, so a spec can't silently rot.
// Run from the repository root: `npx tsx scripts/check-specs.ts`.
import { execFileSync } from "node:child_process";
import { existsSync, readdirSync, readFileSync, statSync } from "node:fs";
import path from "node:path";

const ROOT = path.join(import.meta.dirname, "..");
const SPEC_DIR = path.join(ROOT, "spec");
const SKIP_FILES = new Set(["README.md", "_template.md", "_engine-template.md"]);

const SECTIONS = [
  "Anatomy",
  "States",
  "Rules",
  "Interactions",
  "Platform notes",
  "Conformance",
  "Open questions",
  "Implementations",
];
// Engine specs (`spec/engine/`) describe models and algorithms rather than screens: no platforms, and every
// parameter names its basis, so the sports-science review can check it against the literature.
const ENGINE_SECTIONS = [
  "Model",
  "Parameters",
  "Rules",
  "Evidence",
  "Open questions",
  "Implementations",
];
const BASIS = /\[E\d+\]|convention: \S|unreviewed/;
const WITHOUT_STATUS = new Set(["Open questions", "Implementations"]);
const PLATFORMS = ["Mac", "iPhone", "iPad", "Web"];
const CONFORMANCE = [
  "Leads",
  "Matches",
  "Drift",
  "Missing",
  "Not applicable",
  "Unverified",
];
const NEEDS_NOTE = new Set(["Drift", "Not applicable"]);
// Where `#Preview("Name")` blocks live: a proof can cite one by name.
const PREVIEW_DIRS = ["app/Zephyr/Zephyr", "app/Zephyr/ZephyrWidgets"];

function files(dir: string, keep: (name: string) => boolean): string[] {
  if (!existsSync(dir)) {
    return [];
  }

  return readdirSync(dir).flatMap((name) => {
    const full = path.join(dir, name);
    if (statSync(full).isDirectory()) {
      return name === "build" || name === ".build" ? [] : files(full, keep);
    }

    return keep(name) ? [full] : [];
  });
}

const tracked = execFileSync("git", ["ls-files"], {
  cwd: ROOT,
  encoding: "utf8",
}).split("\n");
const previewText = PREVIEW_DIRS.flatMap((dir) =>
  files(path.join(ROOT, dir), (n) => n.endsWith(".swift")),
)
  .map((f) => readFileSync(f, "utf8"))
  .join("\n");

function findTest(name: string): string | null {
  const [file, testName] = name.split("#");
  // Two test files can share a name; any of them may hold the test.
  const matches = tracked.filter((p) => path.basename(p) === file);
  if (matches.length === 0) {
    return `test file \`${file}\` not found`;
  }
  if (
    testName &&
    !matches.some((m) =>
      readFileSync(path.join(ROOT, m), "utf8").includes(testName),
    )
  ) {
    return `test \`${testName}\` not found in ${matches.join(", ")}`;
  }

  return null;
}

/** A `#Preview("name")` somewhere in the app. */
function previewExists(name: string): boolean {
  return previewText.includes(`#Preview("${name}"`);
}

function checkSpec(file: string): string[] {
  const rel = path.relative(ROOT, file);
  const lines = readFileSync(file, "utf8").split("\n");
  const problems: string[] = [];
  const report = (i: number, message: string) =>
    problems.push(`${rel}:${i + 1}: ${message}`);
  const engine = rel.startsWith(`spec${path.sep}engine${path.sep}`);
  const sections = engine ? ENGINE_SECTIONS : SECTIONS;
  const platforms = engine ? ["Engine"] : PLATFORMS;

  if (!lines[0]?.startsWith("# ")) {
    report(0, "a spec starts with a `# Title`");
  }

  const headings = lines.flatMap((line, i) =>
    line.startsWith("## ") ? [{ title: line.slice(3).trim(), i }] : [],
  );
  const titles = headings.map((h) => h.title);
  if (titles.join("|") !== sections.join("|")) {
    report(
      0,
      `sections must be exactly, in order: ${sections.join(", ")} (found: ${titles.join(", ")})`,
    );
  }

  for (const [n, heading] of headings.entries()) {
    const end = headings[n + 1]?.i ?? lines.length;
    const body = lines.slice(heading.i + 1, end);
    const first = body.find((l) => l.trim() !== "");
    if (!WITHOUT_STATUS.has(heading.title)) {
      if (!first?.startsWith("Status: ")) {
        report(
          heading.i,
          `"${heading.title}" needs a \`Status:\` line right under its heading`,
        );
      } else if (!/^Status: (observed|proposed|confirmed by (the maintainer|.*[@#]).*)$/.test(first)) {
        report(
          heading.i,
          "Status is `observed`, `proposed` or `confirmed by the maintainer` or `confirmed by <@person or #ref>`",
        );
      }
    }
    if (heading.title === "Conformance") {
      checkConformance(body, heading.i + 1, report);
    }
    if (engine && heading.title === "Parameters") {
      checkParameters(body, heading.i + 1, report);
    }
    if (engine && heading.title === "Evidence") {
      checkEvidence(lines, body, heading.i + 1, report);
    }
    if (heading.title === "Implementations") {
      body.forEach((line, j) => {
        for (const [, p] of line.matchAll(/`([^`]+\/[^`]+)`/g)) {
          if (!existsSync(path.join(ROOT, p))) {
            report(
              heading.i + 1 + j,
              `implementation path \`${p}\` does not exist`,
            );
          }
        }
      });
    }
  }

  const tag = new RegExp(`^- (\\[(${platforms.join("|")})\\] )+`);
  lines.forEach((line, i) => {
    for (const [, target] of line.matchAll(/\]\(([^)#]+\.md)(#[^)]*)?\)/g)) {
      if (!existsSync(path.resolve(path.dirname(file), target))) {
        report(i, `link to ${target} does not resolve`);
      }
    }
    if (/^- \[[^\]]+\] /.test(line) && !tag.test(line) && !/^- \[E\d+\] /.test(line)) {
      report(
        i,
        `platform tags are ${platforms.map((p) => `[${p}]`).join(", ")}`,
      );
    }
    if (!tag.test(line)) {
      return;
    }
    const statement = line.replace(tag, "");
    if (!/^Given .+, when .+, then .+/.test(statement)) {
      report(i, "a tagged line reads `Given …, when …, then …`");
    }
    const previews = [...line.matchAll(/preview `([^`]+)`/g)].map((m) => m[1]);
    const tests = [...line.matchAll(/test `([^`]+)`/g)].map((m) => m[1]);
    if (previews.length + tests.length === 0 && !/no coverage: \S/.test(line)) {
      report(
        i,
        "a tagged line cites a preview `Name`, a test `File#name`, or says `no coverage: <reason>`",
      );
    }
    for (const name of previews) {
      if (!previewExists(name)) {
        report(i, `#Preview("${name}") not found`);
      }
    }
    for (const name of tests) {
      const missing = findTest(name);
      if (missing) {
        report(i, missing);
      }
    }
  });

  return problems;
}

function tableRows(body: string[]): { cells: string[]; j: number }[] {
  return body
    .map((line, j) => ({
      cells: line
        .split("|")
        .slice(1, -1)
        .map((c) => c.trim()),
      j,
    }))
    .filter(({ cells }) => cells.length >= 3 && !/^-+$/.test(cells[0]));
}

/** `| Parameter | Value | Basis |`: the basis cites evidence, names a convention, or admits it's unreviewed. */
function checkParameters(
  body: string[],
  offset: number,
  report: (i: number, message: string) => void,
): void {
  const rows = tableRows(body).filter(({ cells }) => cells[0] !== "Parameter");
  if (rows.length === 0) {
    report(offset, "Parameters is a `| Parameter | Value | Basis |` table");
  }
  for (const { cells, j } of rows) {
    if (!BASIS.test(cells[2] ?? "")) {
      report(
        offset + j,
        "a parameter's basis cites `[E1]`, says `convention: <whose>`, or says `unreviewed`",
      );
    }
  }
}

/** A `Last reviewed:` date, and every `[E1]` cited anywhere in the spec defined here. */
function checkEvidence(
  all: string[],
  body: string[],
  offset: number,
  report: (i: number, message: string) => void,
): void {
  if (!body.some((l) => /^Last reviewed: (never|\d{4}-\d{2}-\d{2})$/.test(l))) {
    report(offset, "Evidence has a `Last reviewed: YYYY-MM-DD` (or `never`) line");
  }
  const defined = new Set(
    body.flatMap((l) => {
      const m = l.match(/^- \[(E\d+)\] /);
      return m ? [m[1]] : [];
    }),
  );
  body.forEach((l, j) => {
    if (/^- \[E\d+\] /.test(l) && !/Grade: (strong|moderate|limited|practice)/.test(l)) {
      report(offset + j, "evidence ends with `Grade: strong|moderate|limited|practice`");
    }
  });
  // Once reviewed, every numeric decision in Model names its source next to it.
  if (body.some((l) => /^Last reviewed: \d{4}/.test(l))) {
    const model = all.findIndex((l) => l === "## Model");
    const end = all.findIndex((l, i) => i > model && l.startsWith("## "));
    all.slice(model + 1, end).forEach((l, j) => {
      if (/^- .*\d/.test(l) && !/\[E\d+\]|convention|\(\.\.?\/|\]\([^)]*\.md\)/.test(l)) {
        report(model + 1 + j, "a reviewed Model line with a number cites `[E1]`, a linked spec, or says `convention`");
      }
    });
  }
  all.forEach((l, i) => {
    for (const [, id] of l.matchAll(/\[(E\d+)\](?!\()/g)) {
      if (!defined.has(id)) {
        report(i, `[${id}] is cited but not listed under Evidence`);
      }
    }
  });
}

function checkConformance(
  body: string[],
  offset: number,
  report: (i: number, message: string) => void,
): void {
  const rows = body
    .map((line, j) => ({
      cells: line
        .split("|")
        .slice(1, -1)
        .map((c) => c.trim()),
      j,
    }))
    .filter(
      ({ cells }) =>
        cells.length >= 3 && cells[0] !== "Platform" && !/^-+$/.test(cells[0]),
    );
  const seen = new Set<string>();
  for (const { cells, j } of rows) {
    const [platforms, status, note] = cells;
    for (const p of platforms.split(",").map((s) => s.trim())) {
      if (!PLATFORMS.includes(p)) {
        report(
          offset + j,
          `unknown platform "${p}"; use ${PLATFORMS.join(", ")}`,
        );
      }
      seen.add(p);
    }
    if (!CONFORMANCE.includes(status)) {
      report(offset + j, `conformance is one of ${CONFORMANCE.join(", ")}`);
    }
    if (NEEDS_NOTE.has(status) && !note) {
      report(offset + j, `"${status}" says what, in the notes`);
    }
  }
  const missing = PLATFORMS.filter((p) => !seen.has(p));
  if (missing.length > 0) {
    report(offset, `Conformance has no row for ${missing.join(", ")}`);
  }
}

const specs = files(SPEC_DIR, (n) => n.endsWith(".md") && !SKIP_FILES.has(n));
const problems = specs.flatMap(checkSpec);
const index = readFileSync(path.join(SPEC_DIR, "README.md"), "utf8");
for (const spec of specs) {
  const link = path.relative(SPEC_DIR, spec);
  if (!index.includes(`](${link})`)) {
    problems.push(`spec/README.md: the index doesn't list ${link}`);
  }
}

if (problems.length > 0) {
  process.stderr.write(`${problems.join("\n")}\n`);
  process.stderr.write(
    `\n${problems.length} spec problem(s). See spec/README.md.\n`,
  );
  process.exit(1);
}
process.stdout.write(`${specs.length} specs OK\n`);
