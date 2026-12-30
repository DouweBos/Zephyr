import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { zephyrScience } from "../src/landing/evidence";
import { Landing } from "../src/landing/Landing";
import { Science } from "../src/landing/Science";

const hrefs = () => [...document.querySelectorAll("a")].map((a) => a.getAttribute("href"));

describe("landing page", () => {
  it("leads into the web app, sign-in and sample plans", () => {
    render(<Landing />);
    expect(hrefs()).toEqual(expect.arrayContaining(["/app/", "/app/sign-in", "/app/sample-plans", "/science/"]));
    expect(screen.getAllByRole("link", { name: "Open Zephyr for web" }).length).toBeGreaterThan(0);
  });

  it("writes decisions with a named author and a reference on the science page", () => {
    render(<Landing />);
    const science = document.getElementById("science")!;
    expect(science.textContent).toMatch(/based on\sSeiler et al\.\s\[\d+\]/);
    expect(science.querySelector('a[href^="/science/#ref-"]')).not.toBeNull();
  });
});

describe("science page", () => {
  it("lists every reference once, numbered, with every topic", () => {
    render(<Science />);
    expect(document.querySelectorAll("li.reference")).toHaveLength(zephyrScience.references.length);
    expect(document.getElementById(`ref-${zephyrScience.references.length}`)).not.toBeNull();
    for (const t of zephyrScience.topics) expect(document.getElementById(t.id)).not.toBeNull();
  });
});
