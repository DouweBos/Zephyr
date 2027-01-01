import { useMemo, useState } from "react";
import { ChevronRight, HeartPulse, Laptop, Link2, Loader2, LogOut, SlidersHorizontal, Smartphone } from "lucide-react";
import { useSession } from "../auth/session";
import { applyAppearance, type Appearance, storedAppearance } from "../lib/appearance";
import { FOCUS_ORDER, FOCUS_TITLES } from "../lib/format";
import { Link } from "../lib/Link";
import { navigate } from "../lib/router";
import { nudgeSentence } from "../lib/nudges";
import type { TrainingBias } from "../lib/engine";
import { APP_VERSION, setTelemetryMode, telemetryMode } from "../lib/telemetry";
import { Page } from "../shell/states";
import { usePlan } from "../stores/plan";
import { field, useProfile } from "../stores/profile";
import { toast } from "../stores/toast";
import { AvailabilityEditor, COMEBACK, type Equipment, NumberRow, Segmented, StrengthRows, ToggleRow } from "../ui/fields";
import { TrainingAreaCard } from "../ui/TrainingArea";
import { PRIVACY } from "./Onboarding";

interface Weather {
  maxRainChance: number;
  maxWindKph: number;
  minTempC: number;
  maxTempC: number;
}

const TRAINING_KEYS = ["focus", "comebackBreak", "weeklyHours", "availability", "equipment", "hasSmartTrainer", "strengthPerWeek", "weather"];

export function Settings() {
  const account = useSession((s) => s.account);
  const signOut = useSession((s) => s.signOut);
  const profile = useProfile((s) => s.profile);
  const save = useProfile((s) => s.save);
  const loadProfile = useProfile((s) => s.load);
  const run = usePlan((s) => s.run);
  const initial = useMemo(
    () => ({
      focus: field(profile, "focus", "allRound"),
      comebackBreak: field<string | undefined>(profile, "comebackBreak", undefined),
      weeklyHours: field(profile, "weeklyHours", 8),
      availability: field<Record<string, number>>(profile, "availability", {}),
      equipment: field<Equipment>(profile, "equipment", "home"),
      hasSmartTrainer: field(profile, "hasSmartTrainer", true),
      strengthPerWeek: field(profile, "strengthPerWeek", 2),
      weightKg: field<number | undefined>(profile, "weightKg", undefined),
      sex: field<string | undefined>(profile, "sex", undefined),
      ftpOverride: field<number | undefined>(profile, "ftpOverride", undefined),
      maxHeartRate: field<number | undefined>(profile, "maxHeartRate", undefined),
      restingHeartRate: field<number | undefined>(profile, "restingHeartRate", undefined),
      weather: field<Weather>(profile, "weather", { maxRainChance: 0.5, maxWindKph: 35, minTempC: 2, maxTempC: 32 }),
    }),
    [profile],
  );
  const [draft, setDraft] = useState(initial);
  const [saving, setSaving] = useState(false);
  const [appearance, setAppearance] = useState<Appearance>(storedAppearance());
  const [sharing, setSharing] = useState(telemetryMode() === "full");
  const set = (patch: Partial<typeof draft>) => setDraft((d) => ({ ...d, ...patch }));
  const changed = Object.entries(draft).filter(([k, v]) => JSON.stringify(v) !== JSON.stringify(initial[k as keyof typeof initial]));
  const nudges = nudgeSentence(field<TrainingBias | null>(profile, "trainingBias", null));

  const onSave = async () => {
    setSaving(true);
    // Training settings go to the planner as the settings op, which re-plans the rest of this week and the weeks after.
    const training = Object.fromEntries(changed.filter(([key]) => TRAINING_KEYS.includes(key)).map(([key, v]) => [key, v ?? null]));
    const fields = Object.fromEntries(changed.filter(([key]) => !TRAINING_KEYS.includes(key)).map(([key, v]) => [key, v ?? null]));
    if (k(fields, "ftpOverride")) fields.ftpSetAt = new Date().toISOString().replace(/\.\d{3}Z$/, "Z");
    const ok = Object.keys(fields).length === 0 || (await save(fields));
    if (ok && Object.keys(training).length > 0) {
      if (await run({ kind: "settings", fields: training })) await loadProfile();
    } else if (ok) toast("Saved.", "success");
    setSaving(false);
  };

  return (
    <Page
      title="Settings"
      actions={
        <button type="button" className="button button-primary button-small" disabled={changed.length === 0 || saving} onClick={() => void onSave()} aria-busy={saving}>
          {saving ? <Loader2 size={16} className="spin" aria-hidden="true" /> : null}
          Save changes
        </button>
      }
    >
      <h2 className="section-title">Account</h2>
      <section className="card row">
        <span className="grow">
          <strong>{account?.name}</strong>
          {account?.email ? <div className="secondary small">{account.email}</div> : null}
        </span>
        <button type="button" className="button button-secondary button-small" onClick={() => void signOut().then(() => navigate("/sample-plans"))}>
          <LogOut size={16} aria-hidden="true" /> Sign out
        </button>
      </section>

      <h2 className="section-title">Training</h2>
      <div className="panel">
        <div className="form-row">
          <label htmlFor="focus">Focus</label>
          <select id="focus" className="input" value={draft.focus} onChange={(e) => set({ focus: e.target.value })}>
            {FOCUS_ORDER.map((f) => (
              <option key={f} value={f}>
                {FOCUS_TITLES[f]}
              </option>
            ))}
          </select>
        </div>
        {draft.focus === "comeback" ? (
          <div className="form-row">
            <span>Time off the bike</span>
            <Segmented label="Time off the bike" value={draft.comebackBreak ?? "oneToThreeMonths"} options={COMEBACK} onChange={(v) => set({ comebackBreak: v })} />
          </div>
        ) : null}
        <NumberRow label="Hours a week" value={draft.weeklyHours} unit="h" min={1} max={30} onChange={(v) => set({ weeklyHours: v ?? 1 })} />
        <ToggleRow label="Smart trainer" checked={draft.hasSmartTrainer} onChange={(v) => set({ hasSmartTrainer: v })} />
      </div>

      <h2 className="section-title">Strength</h2>
      <div className="panel">
        <StrengthRows perWeek={draft.strengthPerWeek} equipment={draft.equipment} onChange={set} />
      </div>
      <Link to="/plan/shape" className="card card-link row">
        <SlidersHorizontal size={18} className="secondary" aria-hidden="true" />
        <span className="grow">
          Shape your training
          <div className="secondary small">{nudges ?? "More or less of each kind of training."}</div>
        </span>
        <ChevronRight size={18} className="secondary" aria-hidden="true" />
      </Link>

      <h2 className="section-title">Available time</h2>
      <AvailabilityEditor value={draft.availability} onChange={(v) => set({ availability: v })} />

      <h2 className="section-title">You</h2>
      <div className="panel">
        <NumberRow label="Weight" value={draft.weightKg} unit="kg" min={30} max={200} onChange={(v) => set({ weightKg: v })} />
        <div className="form-row">
          <span>Sex</span>
          <Segmented label="Sex" value={draft.sex ?? ""} options={[{ value: "", title: "Not set" }, { value: "female", title: "Female" }, { value: "male", title: "Male" }]} onChange={(v) => set({ sex: v || undefined })} />
        </div>
        <NumberRow label="FTP" value={draft.ftpOverride} unit="W" min={50} max={600} placeholder="Auto" onChange={(v) => set({ ftpOverride: v })} />
        <NumberRow label="Max heart rate" value={draft.maxHeartRate} unit="bpm" min={100} max={230} onChange={(v) => set({ maxHeartRate: v })} />
        <NumberRow label="Resting heart rate" value={draft.restingHeartRate} unit="bpm" min={25} max={110} onChange={(v) => set({ restingHeartRate: v })} />
      </div>

      <h2 className="section-title">Weather swaps</h2>
      <TrainingAreaCard />
      <div className="panel">
        <NumberRow label="Most rain chance" value={Math.round(draft.weather.maxRainChance * 100)} unit="%" min={0} max={100} step={5} onChange={(v) => set({ weather: { ...draft.weather, maxRainChance: (v ?? 50) / 100 } })} />
        <NumberRow label="Most wind" value={draft.weather.maxWindKph} unit="km/h" min={5} max={100} onChange={(v) => set({ weather: { ...draft.weather, maxWindKph: v ?? 35 } })} />
        <NumberRow label="Coldest" value={draft.weather.minTempC} unit="°C" min={-20} max={20} onChange={(v) => set({ weather: { ...draft.weather, minTempC: v ?? 2 } })} />
        <NumberRow label="Hottest" value={draft.weather.maxTempC} unit="°C" min={15} max={45} onChange={(v) => set({ weather: { ...draft.weather, maxTempC: v ?? 32 } })} />
      </div>
      <p className="secondary small">Outdoor rides outside these get a swap card on Today.</p>

      <h2 className="section-title">Services</h2>
      <Link to="/connections" className="card card-link row">
        <Link2 size={18} className="secondary" aria-hidden="true" />
        <span className="grow">Connections</span>
        <ChevronRight size={18} className="secondary" aria-hidden="true" />
      </Link>
      <section className="card row">
        <HeartPulse size={18} className="secondary" aria-hidden="true" />
        <span className="secondary small">Readiness uses Health from your iPhone. Turn it on in Zephyr on your iPhone.</span>
      </section>

      <h2 className="section-title">Appearance</h2>
      <Segmented
        label="Appearance"
        value={appearance}
        options={[{ value: "system", title: "System" }, { value: "light", title: "Light" }, { value: "dark", title: "Dark" }]}
        onChange={(v) => {
          applyAppearance(v);
          setAppearance(v);
        }}
      />

      <h2 className="section-title">Privacy</h2>
      <div className="panel">
        <ToggleRow
          label="Anonymous usage & crash reports"
          detail={sharing ? PRIVACY.full.join(" ") : PRIVACY.presence[0]}
          checked={sharing}
          onChange={(v) => {
            setTelemetryMode(v ? "full" : "presence");
            setSharing(v);
          }}
        />
      </div>
      <p className="secondary small">{PRIVACY.never.join(" ")}</p>

      <section className="card stack">
        <h2>Ride with Zephyr for Mac or the iPhone app</h2>
        <ul className="devices">
          <li>
            <Laptop size={18} aria-hidden="true" /> <a href="/">Zephyr for Mac</a>
          </li>
          <li>
            <Smartphone size={18} aria-hidden="true" /> <a href="/">Zephyr for iPhone</a>
          </li>
        </ul>
      </section>
      <div className="row spread wrap">
        <button type="button" className="button button-plain" onClick={() => navigate("/onboarding")}>
          Show onboarding again
        </button>
        <span className="secondary small mono">Zephyr for web {APP_VERSION}</span>
      </div>
    </Page>
  );
}

const k = (o: Record<string, unknown>, key: string) => key in o;
