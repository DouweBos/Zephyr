// Parity with ZephyrKit's weather verdicts and swaps (Golden/WeatherGoldenTests.swift).
import { describe, it } from "vitest";
import {
  applySwap,
  evaluateSession,
  revertSwap,
  swapOptionId,
  swapOptions,
  weatherIssueTitle,
  type AthleteProfile,
  type EngineContext,
  type HourlyForecast,
  type SwapOption,
  type TrainingWeek,
  type WeatherIssue,
  type WeatherVerdict,
} from "../src/index";
import { expectParity, goldenContext, loadGolden } from "./support/golden";

const issue = (i: WeatherIssue) => ({ ...i, title: weatherIssueTitle(i) });
const verdict = (v: WeatherVerdict) => ({ issues: v.issues.map(issue), hours: v.hours.map((h) => h.date) });
const option = (ctx: EngineContext, o: SwapOption) =>
  o.kind === "move" ? { ...o, verdict: verdict(o.verdict), id: swapOptionId(ctx, o) } : { ...o, id: swapOptionId(ctx, o) };

describe("weather parity", () => {
  it("evaluates sessions, offers swaps, applies and reverts them", () => {
    const file = loadGolden("weather/swaps");
    for (const c of file.cases) {
      const ctx = goldenContext(file);
      const week: TrainingWeek = c.input.week;
      // The goldens predate the strength opt-out, so every case rides opted in; weather.test.ts proves the opt-out.
      const profile: AthleteProfile = { ...c.input.profile, strengthPerWeek: Math.max(1, c.input.profile.strengthPerWeek) };
      const forecast: HourlyForecast[] = c.input.forecast;
      const output = c.output.map((o: { session: string }) => {
        const session = week.sessions.find((s) => s.id === o.session)!;
        const options = swapOptions(ctx, session, week, profile, forecast, c.input.today);
        const applied = options.map((o) => applySwap(ctx, o, session.id, week, "Rain", profile));
        return {
          session: session.id,
          verdict: verdict(evaluateSession(ctx, session, forecast, profile.weather)),
          options: options.map((o) => option(ctx, o)),
          applied,
          reverted: applied.map((w) => JSON.stringify(revertSwap(ctx, session.id, w)) === JSON.stringify(week)),
        };
      });
      expectParity(output, c);
    }
  });
});
