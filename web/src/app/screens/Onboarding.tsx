import { useState } from "react";
import type { Onboarding as OnboardingBody, TrainingArea } from "@zephyr/api";
import { ChartNoAxesColumn, CircleCheck, EyeOff, Loader2, ShieldCheck } from "lucide-react";
import { selectProviders, useSession } from "../auth/session";
import { api, failureText } from "../lib/api";
import { field, useProfile } from "../stores/profile";
import { usePlan } from "../stores/plan";
import { useToday } from "../stores/views";
import { navigate, useRoute } from "../lib/router";
import { capture, setTelemetryMode } from "../lib/telemetry";
import { toast } from "../stores/toast";
import { AvailabilityEditor, COMEBACK, EQUIPMENT, FocusPicker, NumberRow, Segmented, ToggleRow } from "../ui/fields";
import { TrainingAreaPicker } from "../ui/TrainingArea";

const STEPS = ["Welcome", "Focus", "Time", "Equipment", "Where you ride", "You", "Your fitness"] as const;
const DEFAULT_AVAILABILITY: Record<string, number> = { "1": 0, "2": 75, "3": 60, "4": 75, "5": 45, "6": 180, "7": 150 };

type Draft = Required<Pick<NonNullable<OnboardingBody["profile"]>, "focus" | "weeklyHours" | "availability" | "equipment" | "hasSmartTrainer" | "strengthPerWeek">> &
  Pick<NonNullable<OnboardingBody["profile"]>, "weightKg" | "sex" | "ftpOverride" | "maxHeartRate" | "restingHeartRate"> & { comebackBreak?: string };

/** One step a page, Back and Continue, then Build my plan: the backend plans it, so the web onboards too. */
export function Onboarding() {
  const route = useRoute();
  const profile = useProfile((s) => s.profile);
  const loadProfile = useProfile((s) => s.load);
  const account = useSession((s) => s.account);
  const fromSample = route.query.get("focus");
  const [step, setStep] = useState(0);
  const [building, setBuilding] = useState(false);
  const [draft, setDraft] = useState<Draft>(() => ({
    focus: (fromSample ?? field(profile, "focus", "allRound")) as Draft["focus"],
    weeklyHours: Number(route.query.get("hours")) || field(profile, "weeklyHours", 8),
    availability: field(profile, "availability", DEFAULT_AVAILABILITY) as Draft["availability"],
    equipment: field(profile, "equipment", "home"),
    hasSmartTrainer: field(profile, "hasSmartTrainer", true),
    strengthPerWeek: field(profile, "strengthPerWeek", 2),
    weightKg: field<number | undefined>(profile, "weightKg", undefined),
    sex: field<Draft["sex"]>(profile, "sex", undefined),
    ftpOverride: field<number | undefined>(profile, "ftpOverride", undefined),
    maxHeartRate: field<number | undefined>(profile, "maxHeartRate", undefined),
    restingHeartRate: field<number | undefined>(profile, "restingHeartRate", undefined),
    comebackBreak: field<string | undefined>(profile, "comebackBreak", undefined),
  }));
  const set = (patch: Partial<Draft>) => setDraft((d) => ({ ...d, ...patch }));
  const [area, setArea] = useState<TrainingArea | null>(() => field<TrainingArea | null>(profile, "trainingArea", null));
  const last = step === STEPS.length - 1;
  const again = field(profile, "onboarded", false);

  const build = async () => {
    setBuilding(true);
    const body: OnboardingBody = {
      profile: Object.fromEntries(Object.entries({ ...draft, name: account?.name }).filter(([, v]) => v !== undefined)) as OnboardingBody["profile"],
      timeZone: Intl.DateTimeFormat().resolvedOptions().timeZone,
      ...(area ? { trainingArea: area } : {}),
    };
    try {
      await api("/onboarding", { method: "POST", body });
      capture("onboarding_completed", { from_sample: fromSample !== null });
      usePlan.getState().reset();
      useToday.getState().reset();
      await loadProfile();
      navigate("/today", { replace: true });
    } catch (err) {
      toast(failureText(err), "danger");
      setBuilding(false);
    }
  };

  return (
    <main className="onboarding">
      <div className="page">
        <div className="progress-bar" role="progressbar" aria-label="Onboarding" aria-valuemin={1} aria-valuemax={STEPS.length} aria-valuenow={step + 1}>
          <span style={{ width: `${((step + 1) / STEPS.length) * 100}%` }} />
        </div>
        <p className="secondary small">
          Step {step + 1} of {STEPS.length}: {STEPS[step]}
        </p>
        {step === 0 ? <Welcome onChoose={() => setStep(1)} /> : null}
        {step === 1 ? (
          <>
            <h1>What do you want to get better at?</h1>
            <FocusPicker value={draft.focus} onChange={(f) => set({ focus: f as Draft["focus"] })} />
            {draft.focus === "comeback" ? (
              <section className="card stack">
                <h2>Time off the bike</h2>
                <Segmented label="Time off the bike" value={draft.comebackBreak ?? "oneToThreeMonths"} options={COMEBACK} onChange={(v) => set({ comebackBreak: v })} />
              </section>
            ) : null}
          </>
        ) : null}
        {step === 2 ? (
          <>
            <h1>How much time do you have?</h1>
            <div className="panel">
              <NumberRow label="Hours a week" value={draft.weeklyHours} unit="h" min={1} max={30} onChange={(v) => set({ weeklyHours: v ?? 1 })} />
            </div>
            <h2 className="section-title">Minutes each day</h2>
            <AvailabilityEditor value={draft.availability as Record<string, number>} onChange={(v) => set({ availability: v })} />
          </>
        ) : null}
        {step === 3 ? (
          <>
            <h1>What do you train with?</h1>
            <div className="panel">
              <ToggleRow label="Smart trainer" detail="Indoor rides in ERG on your Mac or iPhone" checked={draft.hasSmartTrainer} onChange={(v) => set({ hasSmartTrainer: v })} />
              <div className="form-row">
                <span>Strength equipment</span>
                <Segmented label="Strength equipment" value={draft.equipment} options={EQUIPMENT} onChange={(v) => set({ equipment: v })} />
              </div>
              <NumberRow label="Strength sessions a week" value={draft.strengthPerWeek} min={0} max={4} onChange={(v) => set({ strengthPerWeek: v ?? 0 })} />
            </div>
          </>
        ) : null}
        {step === 4 ? (
          <>
            <h1>Where do you ride?</h1>
            <p className="secondary">Zephyr checks the forecast there and offers indoor swaps when the weather turns. Skip it and set it in Settings later.</p>
            <TrainingAreaPicker area={area} onChoose={(next) => (setArea(next), true)} emptyLine="Not set yet." />
          </>
        ) : null}
        {step === 5 ? (
          <>
            <h1>About you</h1>
            <div className="panel">
              <NumberRow label="Weight" value={draft.weightKg} unit="kg" min={30} max={200} placeholder="72" onChange={(v) => set({ weightKg: v })} />
              <div className="form-row">
                <span>Sex (optional)</span>
                <Segmented
                  label="Sex"
                  value={draft.sex ?? ""}
                  options={[
                    { value: "", title: "Skip" },
                    { value: "female", title: "Female" },
                    { value: "male", title: "Male" },
                  ]}
                  onChange={(v) => set({ sex: v === "" ? undefined : (v as Draft["sex"]) })}
                />
              </div>
              <NumberRow label="FTP (optional)" value={draft.ftpOverride} unit="W" min={50} max={600} placeholder="Estimated from your rides" onChange={(v) => set({ ftpOverride: v })} />
              <NumberRow label="Max heart rate" value={draft.maxHeartRate} unit="bpm" min={100} max={230} placeholder="188" onChange={(v) => set({ maxHeartRate: v })} />
              <NumberRow label="Resting heart rate" value={draft.restingHeartRate} unit="bpm" min={25} max={110} placeholder="52" onChange={(v) => set({ restingHeartRate: v })} />
            </div>
          </>
        ) : null}
        {step === 6 ? <Fitness /> : null}
        {step > 0 ? (
          <div className="row spread">
            <button type="button" className="button button-plain" onClick={() => setStep(step - 1)} disabled={building}>
              Back
            </button>
            <div className="row">
              {again ? (
                <button type="button" className="button button-plain" onClick={() => navigate("/settings", { replace: true })} disabled={building}>
                  Cancel
                </button>
              ) : null}
              {last ? (
                <button type="button" className="button button-primary" onClick={() => void build()} disabled={building} aria-busy={building}>
                  {building ? <Loader2 size={16} className="spin" aria-hidden="true" /> : null}
                  Build my plan
                </button>
              ) : (
                <button type="button" className="button button-primary" onClick={() => setStep(step + 1)}>
                  Continue
                </button>
              )}
            </div>
          </div>
        ) : null}
      </div>
    </main>
  );
}

function Welcome({ onChoose }: { onChoose: () => void }) {
  const choose = (mode: "presence" | "full") => {
    setTelemetryMode(mode);
    onChoose();
  };
  return (
    <>
      <h1>Welcome to Zephyr</h1>
      <p className="secondary">
        A training plan that keeps going: no race date needed. Zephyr plans your weeks, adds strength work and moves sessions round the weather. Ride them with Zephyr
        for Mac or the iPhone app.
      </p>
      <h2>Help improve Zephyr</h2>
      <p className="secondary">Pick how much you want to share. You can change this any time in Settings, under Privacy.</p>
      <PrivacyCard icon={<ChartNoAxesColumn size={20} aria-hidden="true" />} title="Just count me" lines={PRIVACY.presence} />
      <PrivacyCard icon={<ShieldCheck size={20} aria-hidden="true" />} title="Share anonymous data" lines={PRIVACY.full} />
      <PrivacyCard icon={<EyeOff size={20} aria-hidden="true" />} title="What we never collect" lines={PRIVACY.never} />
      <div className="row wrap">
        <button type="button" className="button button-secondary" onClick={() => choose("presence")}>
          Just count me
        </button>
        <button type="button" className="button button-primary" onClick={() => choose("full")}>
          Share anonymous data
        </button>
      </div>
    </>
  );
}

/** The apps' words, with a visit in place of a launch. */
export const PRIVACY = {
  presence: ["One event per visit: a random install id and the app version, nothing else.", "This is the minimum; Zephyr always sends this heartbeat."],
  full: ["App version and browser.", "Which screens you open and which actions you take.", "Crashes and errors, with file paths stripped out."],
  never: ["Your name, email or anything that identifies you or your devices.", "Your rides, power, heart rate, location, Health data, files or plan."],
};

function PrivacyCard({ icon, title, lines }: { icon: React.ReactNode; title: string; lines: string[] }) {
  return (
    <section className="card stack">
      <div className="card-title">
        {icon}
        <strong>{title}</strong>
      </div>
      {lines.map((l) => (
        <p key={l} className="secondary small">
          {l}
        </p>
      ))}
    </section>
  );
}

/** Strava isn't registered yet, so its card says it's coming rather than offering a Connect that fails. */
function Fitness() {
  const providers = useSession(selectProviders);
  const strava = providers.find((p) => p.id === "strava");
  return (
    <>
      <h1>Start from your real fitness</h1>
      <section className="card stack">
        <div className="row">
          <span className="grow">
            <strong>Strava</strong>
            <p className="secondary small">Imports your rides and their power.</p>
          </span>
          {strava?.configured ? (
            <span className="secondary small">Connect it in Connections after you build your plan.</span>
          ) : (
            <span className="secondary small">Not available yet</span>
          )}
        </div>
      </section>
      <p className="secondary small row">
        <CircleCheck size={16} aria-hidden="true" /> Optional: you can connect services later, and Health readings come from Zephyr on your iPhone.
      </p>
    </>
  );
}
