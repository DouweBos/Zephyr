import { describe, expect, it } from "vitest";
import { open, seal } from "../src/crypto";
import { TEST_TOKEN_KEY } from "./helpers";

describe("token sealing", () => {
  it("round-trips and never stores the plaintext", async () => {
    const sealed = await seal(TEST_TOKEN_KEY, '{"accessToken":"secret-at"}', "tokens:strava:u");
    expect(sealed).toMatch(/^v1:/);
    expect(sealed).not.toContain("secret-at");
    expect(await open(TEST_TOKEN_KEY, sealed, "tokens:strava:u")).toBe('{"accessToken":"secret-at"}');
  });

  it("uses a fresh IV per write", async () => {
    const a = await seal(TEST_TOKEN_KEY, "same", "k");
    const b = await seal(TEST_TOKEN_KEY, "same", "k");
    expect(a).not.toBe(b);
  });

  it("refuses a value moved to another key, a wrong key or a missing key", async () => {
    const sealed = await seal(TEST_TOKEN_KEY, "x", "tokens:strava:alice");
    await expect(open(TEST_TOKEN_KEY, sealed, "tokens:strava:bob")).rejects.toThrow();
    const other = btoa(String.fromCharCode(...new Uint8Array(32).fill(7)));
    await expect(open(other, sealed, "tokens:strava:alice")).rejects.toThrow();
    await expect(seal(undefined, "x", "k")).rejects.toThrow(/TOKEN_ENCRYPTION_KEY/);
    await expect(seal(btoa("short"), "x", "k")).rejects.toThrow(/32 bytes/);
  });
});
