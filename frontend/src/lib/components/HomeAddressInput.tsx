import { t } from "#lib/i18n";
import { useEffect, useRef, useState, type KeyboardEvent } from "react";
import "./HomeAddressInput.css";
import MapPreview from "./MapPreview";
import { searchAddresses, searchCities } from "#lib/places";
import type { GeoPoint, HomeAddress } from "#lib/types";

interface Props {
  value: HomeAddress | null;
  onChange: (address: HomeAddress | null) => void;
  /** Bias suggestions towards the contact's home city, when known. */
  near?: GeoPoint;
  /** Who can see it, e.g. "Visible to close friends only". */
  hint?: string;
  allowCity?: boolean;
}

/**
 * Optional home address with street-level suggestions (Photon houses and streets).
 * The typed text is sent to the public Photon instance only while typing; the chosen
 * address and its coordinates stay in browser storage (never in URLs or logs).
 */
export default function HomeAddressInput({ value, onChange, near, hint, allowCity }: Props) {
  const [query, setQuery] = useState("");
  const [results, setResults] = useState<HomeAddress[]>([]);
  const [status, setStatus] = useState<"idle" | "searching" | "failed">("idle");
  const [editing, setEditing] = useState(false);
  const list = useRef<HTMLUListElement>(null);
  // Keep new suggestions in view above the on-screen keyboard and the Save bar.
  useEffect(() => {
    if (results.length) list.current?.scrollIntoView({ block: "nearest", behavior: "smooth" });
  }, [results]);

  useEffect(() => {
    const text = query.trim();
    if (text.length < 3) {
      setResults([]);
      setStatus("idle");
      return;
    }
    const abort = new AbortController();
    setStatus("searching");
    const timer = setTimeout(() => {
      Promise.all([
        searchAddresses(text, near, abort.signal),
        allowCity ? searchCities(text, abort.signal).catch(() => []) : [],
      ])
        .then(([addresses, cities]) => {
          if (abort.signal.aborted) return;
          const places: HomeAddress[] = cities.map(({ label, latitude, longitude }) => {
            const [city, country] = label.split(", ");
            return { label, city, country, latitude, longitude, source: "search" };
          });
          setResults([...places, ...addresses]);
          setStatus("idle");
        })
        .catch(() => {
          if (abort.signal.aborted) return;
          setResults([]);
          setStatus("failed");
        });
    }, 300);
    return () => {
      clearTimeout(timer);
      abort.abort();
    };
  }, [query, near?.latitude, near?.longitude, allowCity]);

  function choose(address: HomeAddress) {
    onChange(address);
    setQuery("");
    setResults([]);
    setEditing(false);
  }

  function keyDown(event: KeyboardEvent<HTMLInputElement>) {
    if (event.key === "Escape" && value) {
      setEditing(false);
      setQuery("");
      return;
    }
    if (event.key !== "Enter") return;
    event.preventDefault();
    const text = query.trim();
    if (!text) return;
    // Enter picks the first suggestion; without one the typed text is kept (no map point).
    choose(results[0] ?? { label: text, source: "typed" });
  }

  const typed = query.trim();
  const showInput = !value || editing;
  return (
    <div className="home-address" role="group" aria-labelledby="home-address-title">
      <span id="home-address-title" className="home-address-title">
        {t("people.homeAddress")} <small>{t("people.optional")}</small>
      </span>
      {hint ? <p className="home-address-hint">{hint}</p> : null}
      {value && !editing ? (
        <div className="home-address-chosen">
          <MapPreview latitude={value.latitude} longitude={value.longitude} zoom={16} small description={t("people.a11yHomeAddressMap")} />
          <p className="home-address-label">{value.label}</p>
          <div className="home-address-actions">
            <button type="button" onClick={() => setEditing(true)}>
              {t("people.changeAddress")}
            </button>
            <button type="button" onClick={() => onChange(null)}>
              {t("people.removeAddress")}
            </button>
          </div>
        </div>
      ) : null}
      {showInput ? (
        <div className="home-address-controls">
          <input
            aria-label={t("people.homeAddress")}
            placeholder={allowCity ? t("people.addressPlaceholder") : t("people.streetPlaceholder")}
            value={query}
            autoComplete="off"
            enterKeyHint="done"
            autoFocus={editing}
            onKeyDown={keyDown}
            onChange={(event) => setQuery(event.currentTarget.value)}
          />
          {results.length ? (
            <ul ref={list} className="home-address-results" aria-label={t("people.addressSuggestions")}>
              {results.map((address) => (
                <li key={address.label}>
                  <button type="button" onClick={() => choose(address)}>
                    {address.label}
                  </button>
                </li>
              ))}
            </ul>
          ) : status === "searching" ? (
            <p className="home-address-status">{t("people.searching")}</p>
          ) : status === "failed" ? (
            <p className="home-address-status" role="status">
              {t("people.addressSearchUnavailableWeb")}
            </p>
          ) : null}
          {allowCity && typed && !results.length && status !== "searching" ? (
            <button type="button" className="home-address-cancel" onClick={() => choose({ label: typed, source: "typed" })}>{t("people.useTypedAddress")}</button>
          ) : null}
          {editing ? (
            <button type="button" className="home-address-cancel" onClick={() => { setEditing(false); setQuery(""); }}>
              {t("people.keepAddress")}
            </button>
          ) : null}
        </div>
      ) : null}
    </div>
  );
}
