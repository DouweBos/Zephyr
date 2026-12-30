import { fileURLToPath } from "node:url";

/** ZephyrKit's tests read the served catalog from here (`engine/scripts/write-served-catalog.ts` writes it). */
export const SERVED_CATALOG_FIXTURE = fileURLToPath(
  new URL("../../../Packages/ZephyrKit/Tests/Fixtures/served-catalog.deflate", import.meta.url),
);
