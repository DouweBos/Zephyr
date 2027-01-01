// Form controls shared by onboarding and Settings, each labelled for screen readers.
import { useId, useState } from "react";
import { FOCUS_ORDER, FOCUS_SUMMARIES, FOCUS_TITLES, minutes } from "../lib/format";
import { FOCUS_ICONS } from "./icons";

export function Segmented<T extends string | number>({
  label,
  value,
  options,
  onChange,
}: {
  label: string;
  value: T;
  options: { value: T; title: string }[];
  onChange: (v: T) => void;
}) {
  return (
    <div className="segmented" role="group" aria-label={label}>
      {options.map((o) => (
        <button key={String(o.value)} type="button" aria-pressed={o.value === value} onClick={() => onChange(o.value)}>
          {o.title}
        </button>
      ))}
    </div>
  );
}

export function NumberRow({
  label,
  value,
  unit,
  min,
  max,
  step = 1,
  onChange,
  placeholder,
}: {
  label: string;
  value: number | undefined;
  unit?: string;
  min: number;
  max: number;
  step?: number;
  onChange: (v: number | undefined) => void;
  placeholder?: string;
}) {
  const id = useId();
  return (
    <div className="form-row">
      <label htmlFor={id}>{label}</label>
      <span className="row">
        <input
          id={id}
          className="input mono"
          type="number"
          inputMode="decimal"
          min={min}
          max={max}
          step={step}
          placeholder={placeholder}
          value={value ?? ""}
          onChange={(e) => {
            const v = e.target.value === "" ? undefined : Number(e.target.value);
            onChange(v === undefined || Number.isNaN(v) ? undefined : v);
          }}
        />
        {unit ? <span className="secondary small">{unit}</span> : null}
      </span>
    </div>
  );
}

export function ToggleRow({ label, detail, checked, onChange }: { label: string; detail?: string; checked: boolean; onChange: (v: boolean) => void }) {
  const id = useId();
  return (
    <div className="form-row">
      <label htmlFor={id} className="grow">
        {label}
        {detail ? <div className="secondary small">{detail}</div> : null}
      </label>
      <input id={id} className="switch" type="checkbox" role="switch" checked={checked} onChange={(e) => onChange(e.target.checked)} />
    </div>
  );
}

export function FocusPicker({ value, onChange }: { value: string; onChange: (f: string) => void }) {
  return (
    <div className="stack" role="radiogroup" aria-label="Focus">
      {FOCUS_ORDER.map((f) => {
        const Icon = FOCUS_ICONS[f]!;
        return (
          <button key={f} type="button" role="radio" aria-checked={value === f} className="choice" onClick={() => onChange(f)}>
            <Icon size={22} aria-hidden="true" />
            <span className="grow">
              <strong>{FOCUS_TITLES[f]}</strong>
              <div className="secondary small">{FOCUS_SUMMARIES[f]}</div>
            </span>
          </button>
        );
      })}
    </div>
  );
}

const WEEKDAYS = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"];
const MINUTE_CHOICES = [0, 30, 45, 60, 75, 90, 120, 150, 180, 240, 300];

/** Minutes available per weekday, keys "1" (Monday) to "7" (Sunday) as the engine stores them. */
export function AvailabilityEditor({ value, onChange }: { value: Record<string, number>; onChange: (v: Record<string, number>) => void }) {
  return (
    <div className="panel">
      {WEEKDAYS.map((day, i) => {
        const key = String(i + 1);
        const current = value[key] ?? 0;
        const choices = MINUTE_CHOICES.includes(current) ? MINUTE_CHOICES : [...MINUTE_CHOICES, current].sort((a, b) => a - b);
        return (
          <div className="form-row" key={key}>
            <label htmlFor={`avail-${key}`}>{day}</label>
            <select id={`avail-${key}`} className="input" value={current} onChange={(e) => onChange({ ...value, [key]: Number(e.target.value) })}>
              {choices.map((m) => (
                <option key={m} value={m}>
                  {m === 0 ? "Rest" : minutes(m)}
                </option>
              ))}
            </select>
          </div>
        );
      })}
    </div>
  );
}

export const EQUIPMENT = [
  { value: "gym" as const, title: "Gym" },
  { value: "home" as const, title: "Home" },
  { value: "none" as const, title: "Bodyweight" },
];

export type Equipment = (typeof EQUIPMENT)[number]["value"];

export const EQUIPMENT_TITLES: Record<Equipment, string> = { gym: "Gym", home: "Home", none: "Bodyweight" };
const EQUIPMENT_DETAILS: Record<Equipment, string> = {
  gym: "Barbell, machines and cables.",
  home: "Dumbbells or a kettlebell.",
  none: "No equipment: bodyweight and tempo.",
};

/** The most strength sessions a week the planner fits. */
export const MAX_STRENGTH_PER_WEEK = 2;

/** What the strength choice means, under its rows. */
export function strengthExplanation(perWeek: number, equipment: Equipment): string {
  if (perWeek <= 0) return "Off: Zephyr plans and offers rides only. The library still has every strength session to do by hand.";
  return `On easy days, with sets, reps and rest for where you train: up to two a week in base, one in build and recovery, since one a week keeps the strength while the riding is hardest. ${EQUIPMENT_TITLES[equipment]}: ${EQUIPMENT_DETAILS[equipment]}`;
}

/** Strength training as a clear choice: on or off (0 a week), then how many a week and where. */
export function StrengthRows({
  perWeek,
  equipment,
  onChange,
}: {
  perWeek: number;
  equipment: Equipment;
  onChange: (patch: { strengthPerWeek?: number; equipment?: Equipment }) => void;
}) {
  // Turned back on, strength comes back at the count it had.
  const [last, setLast] = useState(perWeek > 0 ? perWeek : MAX_STRENGTH_PER_WEEK);
  const on = perWeek > 0;
  const counts = Array.from({ length: MAX_STRENGTH_PER_WEEK }, (_, i) => ({ value: i + 1, title: String(i + 1) }));
  return (
    <>
      <ToggleRow
        label="Strength training"
        detail={strengthExplanation(perWeek, equipment)}
        checked={on}
        onChange={(next) => {
          if (!next) setLast(perWeek);
          onChange({ strengthPerWeek: next ? Math.min(Math.max(last, 1), MAX_STRENGTH_PER_WEEK) : 0 });
        }}
      />
      {on ? (
        <>
          <div className="form-row">
            <span>Sessions a week</span>
            <Segmented label="Sessions a week" value={Math.min(perWeek, MAX_STRENGTH_PER_WEEK)} options={counts} onChange={(v) => onChange({ strengthPerWeek: v })} />
          </div>
          <div className="form-row">
            <span>Where</span>
            <Segmented label="Where" value={equipment} options={EQUIPMENT} onChange={(v) => onChange({ equipment: v })} />
          </div>
        </>
      ) : null}
    </>
  );
}

export const COMEBACK = [
  { value: "underAMonth" as const, title: "Under a month" },
  { value: "oneToThreeMonths" as const, title: "1 to 3 months" },
  { value: "overThreeMonths" as const, title: "Over 3 months" },
];
