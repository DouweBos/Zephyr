// ZephyrKit's import fixtures, read by the TypeScript tests from the same files.
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const folder = new URL("../../../Packages/ZephyrKit/Tests/Fixtures/WorkoutImport/", import.meta.url);

export function fixtureBytes(name: string): Uint8Array {
  return new Uint8Array(readFileSync(fileURLToPath(new URL(name, folder))));
}
