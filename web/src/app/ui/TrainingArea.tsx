// The training area for weather, asked in onboarding and changed in Settings: a place found by name through the backend,
// or this browser's location, kept only to about 10 km, where Today's weather swaps read the forecast.
import { type FormEvent, useState } from "react";
import type { Place, TrainingArea } from "@zephyr/api";
import { Loader2, LocateFixed, MapPin, Search } from "lucide-react";
import { api, failureText } from "../lib/api";
import { field, useProfile } from "../stores/profile";
import { toast } from "../stores/toast";
import { useToday } from "../stores/views";

/** About 11 km: the area a rider trains in, never their door (the backend rounds it again). */
const coarse = (x: number) => Math.round(x * 10) / 10;

const placeLine = (p: Place) => [p.name, p.region, p.country].filter((s, i, all) => s && all.indexOf(s) === i).join(", ");

export function TrainingAreaCard() {
  const profile = useProfile((s) => s.profile);
  const save = useProfile((s) => s.save);
  const area = field<TrainingArea | null>(profile, "trainingArea", null);
  const choose = async (next: TrainingArea) => {
    const ok = await save({ trainingArea: next });
    if (!ok) return false;
    if (useToday.getState().data) void useToday.getState().load({ silent: true });
    toast(next.name ? `Weather swaps now follow ${next.name}.` : "Weather swaps now follow your area.", "success");
    return true;
  };
  return <TrainingAreaPicker area={area} onChoose={choose} emptyLine="Not set: Today shows no weather swaps." />;
}

/** Search or locate, then `onChoose` with the area rounded to about 11 km; true when it was taken. */
export function TrainingAreaPicker({
  area,
  onChoose,
  emptyLine,
}: {
  area: TrainingArea | null;
  onChoose: (area: TrainingArea) => Promise<boolean> | boolean;
  emptyLine: string;
}) {
  const [query, setQuery] = useState("");
  const [places, setPlaces] = useState<Place[] | null>(null);
  const [busy, setBusy] = useState<"search" | "locate" | "save" | null>(null);

  const search = async (e: FormEvent) => {
    e.preventDefault();
    if (query.trim().length < 2) return;
    setBusy("search");
    try {
      setPlaces((await api<{ places: Place[] }>(`/places?q=${encodeURIComponent(query.trim())}`)).places);
    } catch (err) {
      toast(failureText(err), "danger");
    } finally {
      setBusy(null);
    }
  };
  const choose = async (next: TrainingArea) => {
    setBusy("save");
    const ok = await onChoose({ ...next, latitude: coarse(next.latitude), longitude: coarse(next.longitude) });
    setBusy(null);
    if (!ok) return;
    setPlaces(null);
    setQuery("");
  };
  const locate = () => {
    if (!("geolocation" in navigator)) return;
    setBusy("locate");
    navigator.geolocation.getCurrentPosition(
      (pos) => void choose({ latitude: pos.coords.latitude, longitude: pos.coords.longitude }),
      () => {
        setBusy(null);
        toast("Couldn't get your location. Search for a place instead.", "warning");
      },
      { enableHighAccuracy: false, maximumAge: 3_600_000, timeout: 15_000 },
    );
  };

  return (
    <section className="card stack" aria-label="Training area">
      <div className="row wrap">
        <MapPin size={18} className="secondary" aria-hidden="true" />
        <span className="grow">
          Training area
          <div className="secondary small">
            {area ? (area.name ?? `Around ${area.latitude.toFixed(1)}, ${area.longitude.toFixed(1)}`) : emptyLine}
          </div>
        </span>
        {"geolocation" in navigator ? (
          <button type="button" className="button button-secondary button-small" onClick={locate} disabled={busy !== null} aria-busy={busy === "locate"}>
            {busy === "locate" ? <Loader2 size={16} className="spin" aria-hidden="true" /> : <LocateFixed size={16} aria-hidden="true" />}
            Use my location
          </button>
        ) : null}
      </div>
      <form className="row" onSubmit={(e) => void search(e)} role="search">
        <input
          className="input grow"
          type="search"
          placeholder="Town or city"
          aria-label="Search for a town or city"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
        />
        <button type="submit" className="button button-secondary button-small" disabled={busy !== null || query.trim().length < 2} aria-busy={busy === "search"}>
          {busy === "search" ? <Loader2 size={16} className="spin" aria-hidden="true" /> : <Search size={16} aria-hidden="true" />}
          Search
        </button>
      </form>
      {places ? (
        places.length === 0 ? (
          <p className="secondary small">No places by that name.</p>
        ) : (
          <div className="stack" style={{ gap: 4 }} role="group" aria-label="Places">
            {places.map((p) => (
              <button
                key={`${p.name}-${p.latitude}-${p.longitude}`}
                type="button"
                className="choice"
                disabled={busy !== null}
                onClick={() => void choose({ latitude: p.latitude, longitude: p.longitude, name: p.name })}
              >
                <MapPin size={16} aria-hidden="true" />
                <span className="grow">{placeLine(p)}</span>
              </button>
            ))}
          </div>
        )
      ) : null}
      <p className="secondary small">Kept only to about 10 km, never your address.</p>
    </section>
  );
}
