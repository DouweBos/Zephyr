import { defineConfig } from "vitest/config";

export default defineConfig({
  // Golden suites replay thousands of cases; under a loaded machine they pass 5 s, the default.
  test: { include: ["test/**/*.test.ts"], environment: "node", testTimeout: 60_000 },
});
