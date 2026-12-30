// Writes the served catalog (`GET /api/catalog`) as raw deflate for ZephyrKit's tests, which read workouts as the apps
// do but can't run the engine: `npx tsx engine/scripts/write-served-catalog.ts` after a catalog or expansion change.
import { writeFileSync } from "node:fs";
import { deflateRawSync } from "node:zlib";
import { bundledLibrary, servedCatalog } from "../src/index";
import { SERVED_CATALOG_FIXTURE } from "../test/support/servedCatalogFixture";

writeFileSync(SERVED_CATALOG_FIXTURE, deflateRawSync(JSON.stringify(servedCatalog(bundledLibrary())), { level: 9 }));
console.log(`wrote ${SERVED_CATALOG_FIXTURE}`);
