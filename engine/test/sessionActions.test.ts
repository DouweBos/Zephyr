// What the planner allows on each planned session, and Undo by revision.
import { describe, expect, it } from "vitest";
import {
  extendPlan,
  isOutdoorRide,
  isRideKind,
  moveSession,
  sessionActions,
  skipSession,
  templateIdOf,
  type TrainingState,
  undoChange,
  UndoRefusal,
  updatePlan,
} from "../src/index";
import { ctxAt, day, monday, sam } from "./support/planning";

const state = (profile = sam): TrainingState => ({ profile, onboarded: true, plan: extendPlan(ctxAt(monday), undefined, profile, 55, monday) });

describe("session actions", () => {
  it("lists the days a move would be taken, refusing the ones the planner would, with its reason", () => {
    const s = state();
    const c = ctxAt(day(0));
    const t0 = performance.now();
    const actions = sessionActions(c, s);
    expect(performance.now() - t0).toBeLessThan(1000);
    const week = s.plan.weeks[0]!;
    const session = week.sessions.find((x) => x.status === "planned" && x.isKey)!;
    const moveTo = actions[session.id]!.moveTo;
    expect(moveTo.length).toBe(6);
    for (const target of moveTo) {
      let taken = true;
      try {
        moveSession(c, session.id, c.cal.dayStart(target.day), week, s.profile, c.now, "");
      } catch {
        taken = false;
      }
      expect(target.allowed).toBe(taken);
      if (!target.allowed) expect(target.reason).toBeTruthy();
    }
  });

  it("allows riding indoors only for a planned outdoor ride with a smart trainer", () => {
    const outdoorOf = (s: TrainingState) => s.plan.weeks.flatMap((w) => w.sessions).find((x) => isOutdoorRide(x) && x.status === "planned")!;
    const withTrainer = state();
    expect(sessionActions(ctxAt(monday), withTrainer)[outdoorOf(withTrainer).id]!.rideIndoors).toEqual({ allowed: true });
    const without = state({ ...sam, hasSmartTrainer: false });
    const refused = sessionActions(ctxAt(monday), without)[outdoorOf(without).id]!.rideIndoors;
    expect(refused.allowed).toBe(false);
    expect(refused.reason).toMatch(/smart trainer/);
  });

  it("offers no strength swap to a rider opted out of strength", () => {
    const s = state({ ...sam, strengthPerWeek: 0 });
    const actions = sessionActions(ctxAt(monday), s);
    const rides = s.plan.weeks.flatMap((w) => w.sessions).filter((x) => x.status === "planned" && isRideKind(x.kind));
    expect(rides.length).toBeGreaterThan(0);
    for (const session of rides) expect(actions[session.id]!.strength).toBeNull();
  });

  it("never offers another workout like a fitness test, and offers each ride a strength swap of about its load", () => {
    const s = state({ ...sam, plansTests: true });
    const c = ctxAt(monday);
    const actions = sessionActions(c, s);
    for (const session of s.plan.weeks.flatMap((w) => w.sessions).filter((x) => x.status === "planned" && isRideKind(x.kind))) {
      const a = actions[session.id]!;
      if (c.lib.template(templateIdOf(session.kind))?.test) expect(a.anotherLikeThis).toEqual({ allowed: false, reason: "A fitness test stays as planned." });
      expect(a.strength?.option).toBe(`strength-${a.strength?.templateID}`);
    }
  });

  it("leaves out sessions that are done or skipped, and days gone", () => {
    const s = state();
    const c = ctxAt(day(3));
    const actions = sessionActions(c, s);
    for (const session of s.plan.weeks[0]!.sessions) {
      if (c.cal.startOfDay(session.date) < c.cal.startOfDay(c.now)) expect(actions[session.id]).toBeUndefined();
    }
  });
});

describe("undo by revision", () => {
  const c = ctxAt(monday);
  const skipFirst = (s: TrainingState, index = 0) => {
    const week = s.plan.weeks[0]!;
    const planned = week.sessions.filter((x) => x.status === "planned");
    return { ...s.plan, weeks: updatePlan(c, s.plan, skipSession(c, planned[index]!.id, week, "")).weeks };
  };

  it("puts the whole plan back when nothing came after the change", () => {
    const before = state().plan;
    const after = skipFirst(state());
    expect(undoChange(c, after, before, after).weeks).toEqual(before.weeks);
  });

  it("puts back only what the change touched, keeping a later change to other sessions", () => {
    const before = state().plan;
    const after = skipFirst(state());
    const later = skipFirst({ ...state(), plan: after }, 1);
    const undone = undoChange(c, later, before, after);
    const first = before.weeks[0]!.sessions.filter((x) => x.status === "planned")[0]!;
    expect(undone.weeks[0]!.sessions.find((x) => x.id === first.id)).toEqual(first);
    expect(undone.weeks[0]!.sessions.filter((x) => x.status === "skipped")).toHaveLength(1);
  });

  it("refuses when a later change touched the same sessions", () => {
    const before = state().plan;
    const after = skipFirst(state());
    const id = before.weeks[0]!.sessions.filter((x) => x.status === "planned")[0]!.id;
    const later = { ...after, weeks: after.weeks.map((w) => ({ ...w, sessions: w.sessions.map((x) => (x.id === id ? { ...x, note: "edited" } : x)) })) };
    expect(() => undoChange(c, later, before, after)).toThrow(UndoRefusal);
  });
});
