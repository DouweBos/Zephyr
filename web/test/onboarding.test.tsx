import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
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
      "GET /api/places": { places: [{ name: "Utrecht", region: "Utrecht", country: "Netherlands", latitude: 52.09, longitude: 5.12 }] },
    });
    render(<Onboarding />);
    fireEvent.click(screen.getByRole("button", { name: "Just count me" }));
    expect(screen.getByRole("radio", { name: /Climbing/ }).getAttribute("aria-checked")).toBe("true");
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect((screen.getByLabelText("Hours a week") as HTMLInputElement).value).toBe("12");
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    fireEvent.click(screen.getByRole("button", { name: "Gym" }));
    // Strength is a clear choice: off hides how many and where, on again brings them back.
    const strength = screen.getByRole("switch", { name: /Strength training/ });
    fireEvent.click(strength);
    expect(screen.queryByRole("group", { name: "Where" })).toBeNull();
    fireEvent.click(strength);
    fireEvent.click(within(screen.getByRole("group", { name: "Sessions a week" })).getByRole("button", { name: "1" }));
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    // Where they ride, found by name through the backend and kept only to about 11 km.
    expect(screen.getByRole("heading", { name: "Where do you ride?" })).toBeTruthy();
    fireEvent.change(screen.getByLabelText("Search for a town or city"), { target: { value: "Utrecht" } });
    fireEvent.click(screen.getByRole("button", { name: "Search" }));
    fireEvent.click(await screen.findByRole("button", { name: /Utrecht, Netherlands/ }));
    await waitFor(() => expect(screen.getByRole("region", { name: "Training area" }).textContent).toContain("Utrecht"));
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    fireEvent.change(screen.getByLabelText("Weight"), { target: { value: "68" } });
    fireEvent.click(screen.getByRole("button", { name: "Continue" }));
    expect(screen.getByText("Not available yet")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "Build my plan" }));
    await waitFor(() => expect(window.location.pathname).toBe("/app/today"));
    const post = calls.find((c) => c.method === "POST")!;
    expect(post.body).toMatchObject({
      profile: { name: "Sam", focus: "climbing", weeklyHours: 12, equipment: "gym", strengthPerWeek: 1, weightKg: 68 },
      timeZone: expect.any(String),
      trainingArea: { latitude: 52.1, longitude: 5.1, name: "Utrecht" },
    });
  });
});
