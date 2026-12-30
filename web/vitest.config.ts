import { defineConfig } from "vitest/config";

export default defineConfig({
  define: { __ZEPHYR_VERSION__: JSON.stringify("test") },
  test: { include: ["test/**/*.test.{ts,tsx}"], environment: "jsdom", setupFiles: ["test/setup.ts"] },
});
