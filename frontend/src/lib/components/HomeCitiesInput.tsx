import { t } from "#lib/i18n";
import { useEffect, useState, type KeyboardEvent } from "react";
import "./HomeCitiesInput.css";
import { searchCities, type CityOption } from "#lib/places";

interface Props {
  value: string[];
  /** `added` carries the coordinates when a suggestion was picked (for the People map). */
  onChange: (cities: string[], added?: CityOption) => void;
}

/** Home cities as removable chips with "City, Country" suggestions (Photon); free text is allowed. */
export default function HomeCitiesInput({ value, onChange }: Props) {
  const [query, setQuery] = useState("");
  const [suggestions, setSuggestions] = useState<CityOption[]>([]);

  useEffect(() => {
    const text = query.trim();
    if (text.length < 2) {
      setSuggestions([]);
      return;
    }
    const abort = new AbortController();
    const timer = setTimeout(() => {
      searchCities(text, abort.signal)
        .then((cities) => setSuggestions(cities.filter((city) => !value.includes(city.label))))
        .catch(() => !abort.signal.aborted && setSuggestions([]));
    }, 300);
    return () => {
      clearTimeout(timer);
      abort.abort();
    };
  }, [query, value]);

  function add(city: string | CityOption) {
    const clean = (typeof city === "string" ? city : city.label).trim();
    if (clean && !value.some((item) => item.toLocaleLowerCase() === clean.toLocaleLowerCase()))
      onChange([...value, clean], typeof city === "string" ? undefined : city);
    setQuery("");
    setSuggestions([]);
  }

  function keyDown(event: KeyboardEvent<HTMLInputElement>) {
    if (event.key === "Enter") {
      event.preventDefault();
      if (query.trim()) add(suggestions[0] ?? query);
    } else if (event.key === "Backspace" && !query && value.length) {
      onChange(value.slice(0, -1));
    }
  }

  return (
    <div className="home-cities">
      {value.length ? (
        <ul className="home-cities-chips" aria-label={t("people.homeCities")}>
          {value.map((city) => (
            <li key={city}>
              <span>{city}</span>
              <button type="button" aria-label={t("people.removeCity", { city })} onClick={() => onChange(value.filter((item) => item !== city))}>
                ×
              </button>
            </li>
          ))}
        </ul>
      ) : null}
      <label>
        <span className="sr-only">{value.length ? t("people.addAnotherHomeCity") : t("people.homeCities")}</span>
        <input
          placeholder={value.length ? t("people.addAnotherHomeCity") : t("people.homeCities")}
          value={query}
          autoComplete="off"
          enterKeyHint="done"
          onKeyDown={keyDown}
          onChange={(event) => setQuery(event.currentTarget.value)}
        />
      </label>
      {suggestions.length ? (
        <ul className="home-cities-suggestions" aria-label={t("people.citySuggestions")}>
          {suggestions.map((city) => (
            <li key={city.label}>
              <button type="button" onClick={() => add(city)}>
                {city.label}
              </button>
            </li>
          ))}
        </ul>
      ) : null}
    </div>
  );
}
