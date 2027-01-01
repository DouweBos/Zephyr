// Parity with ZephyrKit's events, plan side (Golden/EventsGoldenTests.swift).
import { describe, it } from "vitest";
import {
  availability,
  canJoin,
  estimateEventLoad,
  eventDistanceM,
  eventIsHighIntensity,
  type EventLoad,
  eventLoadTSS,
  eventNeedsRecovery,
  eventOffers,
  eventsOn,
  type EventFit,
  fitEvent,
  isSummitFinish,
  leaderWattsPerKg,
  raceCategory,
  raceIntensity,
  warningMessage,
} from "../src/index";
import { bridged, expectParity, goldenContext, loadGolden } from "./support/golden";

const loadFacts = (load: EventLoad | undefined) =>
  load && {
    ...load,
    tss: eventLoadTSS(load),
    needsRecovery: eventNeedsRecovery(load),
    isHighIntensity: eventIsHighIntensity(load),
  };

const fitFacts = (fit: EventFit) => ({
  eventID: fit.event.id,
  load: loadFacts(fit.load),
  verdict: fit.verdict,
  warnings: fit.warnings.map((w) => ({ ...w, message: warningMessage(w) })),
});

describe("events parity", () => {
  it("lays out every day's calendar", () => {
    const file = loadGolden("events/schedule");
    const ctx = goldenContext(file);
    for (const c of file.cases) {
      // The goldens carry the template as the app reads it, served; the engine takes its own by id.
      const planned = c.input.session ? { session: c.input.session, template: ctx.lib.template(c.input.template.id)! } : undefined;
      expectParity(eventsOn(ctx, bridged, c.input.day, planned), c);
    }
  });

  it("estimates what events cost", () => {
    const file = loadGolden("events/loads");
    const ctx = goldenContext(file);
    for (const c of file.cases) {
      if (c.name === "race curve") expectParity(c.input.minutes.map(raceIntensity), c);
      else if (c.name === "categories") expectParity(c.input.riders.map(([ftp, kg]: number[]) => raceCategory(ftp!, kg!)), c);
      else {
        const { event, ftp, kg, time: at } = c.input;
        expectParity(
          {
            load: loadFacts(estimateEventLoad(ctx, bridged, event, ftp, kg)),
            distanceM: eventDistanceM(bridged, event),
            leaderWattsPerKg: leaderWattsPerKg(event),
            availability: availability(event, at),
            canJoin: canJoin(event, at),
            isSummitFinish: isSummitFinish(event),
          },
          c,
        );
      }
    }
  });

  it("fits events to seeded plans and offers them", () => {
    const file = loadGolden("events/offers");
    const ctx = goldenContext(file);
    for (const c of file.cases) {
      const { now, sessions, tomorrow, planned, ftp, kg, limit } = c.input;
      const ride = planned ? { session: planned.session, template: ctx.lib.template(planned.template.id)! } : undefined;
      const events = eventsOn(ctx, bridged, now, ride);
      expectParity(
        {
          fits: events.map((e) => fitFacts(fitEvent(ctx, bridged, e, sessions, tomorrow, ftp, kg))),
          offers: eventOffers(ctx, bridged, events, sessions, tomorrow, now, ftp, kg, limit).map(fitFacts),
        },
        c,
      );
    }
  });
});
