import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { beforeEach, describe, expect, it } from "vitest";
import { Shape } from "../src/app/screens/Shape";
import { usePlan } from "../src/app/stores/plan";
import { useProfile } from "../src/app/stores/profile";
import { useToast } from "../src/app/stores/toast";
import { mockApi } from "./fetch";
import { at, useFixtureCatalog } from "./fixtures";

const empty = { revision: 3, engineVersion: "0.1.0", weeks: [], plan: null, sessions: [], actions: {} };
const HELD = "More VO2max, not much more, until your fitness is higher: newer riders do as well on a more mixed week.";

beforeEach(() => {
  useFixtureCatalog();
  usePlan.setState({ plan: empty, busy: null, lastChanges: [] });
  useProfile.setState({ profile: { fields: {}, profile: {}, onboarded: true } });
  useToast.setState({ toast: null });
});

describe("Shape your training", () => {
  it("offers no strength nudge to a rider opted out of strength", () => {
    mockApi({});
    render(<Shape />);
    expect(screen.getByRole("region", { name: "Strength" })).toBeTruthy();
    cleanup();
    useProfile.setState({ profile: { fields: { strengthPerWeek: { value: 0, updatedAt: 1 } }, profile: {}, onboarded: true } });
    render(<Shape />);
    expect(screen.queryByRole("region", { name: "Strength" })).toBeNull();
    expect(screen.getByRole("region", { name: "VO2max" })).toBeTruthy();
  });

  it("applies as one shape op and shows the backend's changed days and what the plan's rules held back", async () => {
    const calls = mockApi({
      "POST /api/plan/ops": {
        applied: true,
        plan: { ...empty, revision: 4 },
        changed: ["a"],
        messages: [],
        warnings: [],
        days: [{ date: at(12), before: ["Sweet Spot 3×10"], after: ["VO2max 5×4"], sessionID: "s9" }],
        heldBack: [HELD],
      },
      "GET /api/plan": { ...empty, revision: 4 },
    });
    render(<Shape />);
    const vo2 = screen.getByRole("region", { name: "VO2max" });
    fireEvent.click(within(vo2).getByRole("button", { name: "How much: more" }));
    fireEvent.click(within(vo2).getByRole("button", { name: "How much: more" }));
    fireEvent.click(screen.getByRole("button", { name: "Apply" }));
    const card = await screen.findByRole("region", { name: "What changed" });
    expect(calls.find((c) => c.method === "POST")!.body).toMatchObject({ op: { kind: "shape", bias: { nudges: { vo2max: { amount: 2 } } } } });
    expect(within(card).getByText("Sweet Spot 3×10")).toBeTruthy();
    expect(within(card).getByRole("link", { name: /VO2max 5×4/ }).getAttribute("href")).toBe("/app/sessions/s9");
    await waitFor(() => expect(within(card).getByText(HELD)).toBeTruthy());
    expect(within(card).getByText("Held back by the plan's rules")).toBeTruthy();
  });
});
