import { fireEvent, render, screen, within } from "@testing-library/react";
import { beforeEach, describe, expect, it } from "vitest";
import { challengesAt } from "../src/app/lib/engine";
import { RideChallenges } from "../src/app/ride/RideChallenges";
import { useChallenges } from "../src/app/ride/challenges";
import { mockApi } from "./fetch";

const NOW = Date.parse("2026-12-31T13:00:00Z");
const week = () => challengesAt(NOW / 1000);
const withRider = (joined: boolean) =>
  week().map((c, k) => ({ ...c, rider: k === 0 ? { value: 312.4, joined } : { value: 0, joined: false } }));

beforeEach(() => useChallenges.setState({ challenges: null, offline: false, joining: null, error: null }));

describe("community challenges on the web", () => {
  it("show the rider's progress, the riders and days left, and join through the server", async () => {
    const calls = mockApi({
      "GET /api/challenges": { at: NOW / 1000, challenges: withRider(false) },
      "POST /api/challenges/year-end-2026/join": { at: NOW / 1000, challenges: withRider(true).map((c, k) => (k === 0 ? { ...c, participants: c.participants + 1 } : c)) },
    });
    render(<RideChallenges />);
    const card = await screen.findByRole("article", { name: "Year's end: Year's End 500" });
    expect(within(card).getByText("312 of 500 km")).toBeTruthy();
    expect(within(card).getByRole("progressbar").getAttribute("aria-valuenow")).toBe("62");
    expect(within(card).getByText(/riders · /)).toBeTruthy();
    fireEvent.click(within(card).getByRole("button", { name: "Join Year's End 500" }));
    expect(await within(card).findByText("Joined")).toBeTruthy();
    expect(calls.map((c) => `${c.method} ${c.path}`)).toEqual(["GET /api/challenges", "POST /api/challenges/year-end-2026/join"]);
    const route = screen.getByRole("article", { name: /^Route of the Week: / });
    expect(within(route).getByRole("link", { name: /^Ride / }).getAttribute("href")).toMatch(/^\/app\/ride\//);
  });

  it("fall back to the seeded week without the server, with no progress or joining", async () => {
    mockApi({ "GET /api/challenges": new Response("", { status: 503 }) });
    render(<RideChallenges />);
    expect((await screen.findAllByText("Your progress shows once Zephyr can reach its server.")).length).toBe(3);
    expect(screen.queryByRole("button", { name: /^Join/ })).toBeNull();
    expect(useChallenges.getState().offline).toBe(true);
  });
});
