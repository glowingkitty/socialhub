/**
 * Edit profile → the public display name and public city (docs/specs/message-requests.md).
 * Everyone sees them on your public profile, and People sorts by the distance between cities.
 * Only the city is stored, with its centre rounded to about a kilometre, never an address.
 * Native: PublicProfileFormView.swift.
 */
import { t } from "#lib/i18n";
import { useEffect, useState } from "react";
import { backend } from "#lib/backend";
import { friendlyError } from "#lib/backend/errors";
import { cityPoint, searchCities, type CityOption } from "#lib/places";
import { ownPublic } from "#lib/public-directory";
import { useStore } from "#lib/store";

export default function PublicProfileForm() {
  useStore();
  const api = backend().publicProfile;
  const [name, setName] = useState(ownPublic.name ?? "");
  const [city, setCity] = useState(ownPublic.city ?? "");
  const [picked, setPicked] = useState<CityOption | null>(null);
  const [suggestions, setSuggestions] = useState<CityOption[]>([]);
  const [status, setStatus] = useState("");
  const [saving, setSaving] = useState(false);
  useEffect(() => {
    if (!api) return;
    let active = true;
    api.get().then((fields) => {
      if (!active) return;
      setName(fields.name ?? "");
      setCity(fields.city ?? "");
    }, () => {});
    return () => { active = false; };
  }, [api]);
  useEffect(() => {
    const text = city.trim();
    if (text.length < 2 || picked?.label === text || text === ownPublic.city) {
      setSuggestions([]);
      return;
    }
    const abort = new AbortController();
    const timer = setTimeout(() => {
      searchCities(text, abort.signal).then(setSuggestions).catch(() => !abort.signal.aborted && setSuggestions([]));
    }, 300);
    return () => { clearTimeout(timer); abort.abort(); };
  }, [city, picked]);
  if (!api) return null;

  async function save() {
    setSaving(true);
    setStatus("");
    try {
      const label = city.trim();
      const point = picked?.label === label ? picked : label ? await cityPoint(label).catch(() => null) : null;
      await api!.set({
        name: name.trim() || null,
        city: label || null,
        city_point: point ? [point.latitude, point.longitude] : null,
      });
      setStatus(t("profile.saved"));
    } catch (error) {
      setStatus(friendlyError(error, t("people.publicProfileSaveFailed")));
    } finally {
      setSaving(false);
    }
  }
  return (
    <form className="public-profile-form" data-component="PublicProfileForm" onSubmit={(event) => { event.preventDefault(); void save(); }}>
      <h3>{t("people.publicProfile")}</h3>
      <label>
        {t("people.publicName")}
        <input value={name} maxLength={40} onChange={(event) => setName(event.target.value)} data-testid="public-name" />
      </label>
      <label>
        {t("people.publicCity")}
        <input value={city} maxLength={80} autoComplete="off" list="public-city-options" data-testid="public-city"
          aria-describedby="public-city-help" onChange={(event) => {
            const value = event.target.value;
            setCity(value);
            setPicked(suggestions.find((option) => option.label === value) ?? null);
          }} />
        <datalist id="public-city-options">
          {suggestions.map((option) => <option key={option.label} value={option.label} />)}
        </datalist>
      </label>
      <p id="public-city-help" className="muted">{t("people.publicCityHelp")}</p>
      <button type="submit" className="button" disabled={saving}>{saving ? t("profile.saving") : t("people.savePublicProfile")}</button>
      <p className="muted" role="status">{status}</p>
    </form>
  );
}
