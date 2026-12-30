import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { useSession } from "../src/app/auth/session";
import { Onboarding } from "../src/app/screens/Onboarding";
import { useProfile } from "../src/app/stores/profile";
import { mockApi } from "./fetch";

describe("onboarding", () => {
  it("walks the steps from a sample plan's focus and hours, and builds the plan on the backend", async () => {
    window.history.replaceState(null, "", "/app/onboarding?focus=climbing&hours=12");
    useSession.setState({ status: "signedIn", account: { name: "Sam", email: null }, config: { clerkPublishableKey: "", providers: [] } });
    useProfile.setState({ profile: { fields: {}, profile: {}, onboarded: false } });
    const calls = mockApi({
      "POST /api/onboarding": { plan: { revision: 1 }, changed: [] },
      "GET /api/profile": { fields: { onboarded: { value: true, updatedAt: 1 } } },
    });
    render(<Onboarding />);
    fireEvent.click(screen.getByRole("button", { name: "Just count me" }));
    expect(screen.getByRole("radio", { name: /Climbing/ }).getAttribute("aria-checked")).toBe("true");
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect((screen.getByLabelText("Hours a week") as HTMLInputElement).value).toBe("12");
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    fireEvent.click(screen.getByRole("button", { name: "Gym" }));
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    fireEvent.change(screen.getByLabelText("Weight"), { target: { value: "68" } });
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(screen.getByText("Not available yet")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "Build my plan" }));
    await waitFor(() => expect(window.location.pathname).toBe("/app/today"));
    const post = calls.find((c) => c.method === "POST")!;
    expect(post.body).toMatchObject({
      profile: { name: "Sam", focus: "climbing", weeklyHours: 12, equipment: "gym", weightKg: 68 },
      timeZone: expect.any(String),
    });
  });
});
