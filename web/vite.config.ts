import { createHash } from "node:crypto";
import { createReadStream, readFileSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import react from "@vitejs/plugin-react";
import { defineConfig, type Plugin } from "vite";
import { engineBuilt, rideFiles } from "./scripts/ride-bundle.mjs";

/** The apps' marketing version, so the web reports the release it shipped with. */
function appVersion(): string {
  try {
    const pbx = readFileSync(resolve(__dirname, "../app/Zephyr/Zephyr.xcodeproj/project.pbxproj"), "utf8");
    return pbx.match(/MARKETING_VERSION = ([\d.]+);/)?.[1] ?? "dev";
  } catch {
    return "dev";
  }
}

/** The landing page at `/`, the science page at `/science/` and the app at `/app/`; assets stay at the root. */
const PAGES = ["index.html", "science/index.html", "app/index.html"];

/** Subresource Integrity on each page's entry script and stylesheet, pinning the HTML to the bundle it shipped with. */
function subresourceIntegrity(): Plugin {
  return {
    name: "zephyr-sri",
    apply: "build",
    writeBundle(options) {
      const outDir = options.dir!;
      for (const page of PAGES) {
        const htmlPath = join(outDir, page);
        const html = readFileSync(htmlPath, "utf8").replace(
          /(<(?:script|link)\b[^>]*?(?:src|href)=")(\/assets\/[^"]+)(")/g,
          (_tag: string, start: string, url: string, end: string) => {
            const digest = createHash("sha384").update(readFileSync(join(outDir, url.slice(1)))).digest("base64");
            return `${start}${url}${end} integrity="sha384-${digest}"`;
          },
        );
        writeFileSync(htmlPath, html);
      }
    },
  };
}

/** In dev, deep links under /app load the app's page as the Worker's fallback does in production. */
function appFallback(): Plugin {
  return {
    name: "zephyr-app-fallback",
    configureServer(server) {
      server.middlewares.use((req, _res, next) => {
        const path = req.url?.split("?")[0] ?? "";
        if ((path === "/app" || path.startsWith("/app/")) && !path.slice(5).includes(".")) req.url = "/app/index.html";
        next();
      });
    },
  };
}

const TYPES: Record<string, string> = { wasm: "application/wasm", js: "text/javascript", json: "application/json", glb: "model/gltf-binary", png: "image/png", jpg: "image/jpeg", webp: "image/webp" };

/** In dev, Zephyr Ride's files straight from the repository at /ride/dev/, as `ride-bundle.mjs` lays them out for a build. */
function rideFilesInDev(): Plugin {
  let files: Promise<Map<string, { source?: string; text?: string }>> | null = null;
  return {
    name: "zephyr-ride-files",
    configureServer(server) {
      server.middlewares.use((req, res, next) => {
        const path = decodeURIComponent(req.url?.split("?")[0] ?? "");
        if (path === "/ride/manifest.json") {
          res.setHeader("content-type", "application/json");
          res.end(JSON.stringify(engineBuilt() ? { engine: true, base: "/ride/dev/" } : { engine: false }));
          return;
        }
        if (!path.startsWith("/ride/dev/")) return next();
        files ??= rideFiles().then((list) => new Map(list.map((f) => [f.path, f])));
        void files.then((map) => {
          const file = map.get(path.slice("/ride/dev/".length));
          if (!file) {
            res.statusCode = 404;
            res.end();
            return;
          }
          res.setHeader("content-type", TYPES[path.split(".").pop() ?? ""] ?? "application/octet-stream");
          if (file.text !== undefined) res.end(file.text);
          else createReadStream(file.source!).pipe(res);
        });
      });
    },
  };
}

export default defineConfig({
  base: "/",
  define: { __ZEPHYR_VERSION__: JSON.stringify(appVersion()) },
  plugins: [react(), subresourceIntegrity(), appFallback(), rideFilesInDev()],
  // `npm run dev:backend` serves the API on 8787; the dev server forwards to it so the app stays same-origin
  // (`ZEPHYR_API=http://localhost:8788` goes through scripts/throttle-proxy.mjs instead).
  server: { proxy: { "/api": process.env.ZEPHYR_API ?? "http://localhost:8787" } },
  build: {
    outDir: "dist",
    emptyOutDir: true,
    // Inlined assets would need `data:` in more CSP directives.
    assetsInlineLimit: 0,
    rollupOptions: {
      input: Object.fromEntries(
        PAGES.map((page) => [page.replace(/\/?index\.html$/, "") || "landing", resolve(__dirname, page)]),
      ),
    },
  },
});
