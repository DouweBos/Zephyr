// Bundles the mock backend for the apps' -ZephyrMock: `npm run build:mock` (the freshness test checks it's current).
import { build } from "esbuild";
import { writeFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
export const OUTPUT = resolve(here, "zephyr-mock-backend.js");

export async function bundle() {
  const result = await build({
    entryPoints: [resolve(here, "entry.ts")],
    bundle: true,
    write: false,
    format: "iife",
    platform: "neutral",
    mainFields: ["module", "main"],
    target: "safari17",
    minify: true,
    legalComments: "none",
    loader: { ".sql": "text" },
    // sql.js's asm build asks for these node modules only when it runs under node.
    external: ["fs", "path", "crypto", "node:fs", "node:path", "node:crypto"],
    logLevel: "warning",
  });
  return result.outputFiles[0].text;
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  writeFileSync(OUTPUT, await bundle());
  console.log(`wrote ${OUTPUT}`);
}
