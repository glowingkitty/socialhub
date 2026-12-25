import type { ReactNode } from "react";
import { t } from "#lib/i18n";
import { genderLabel, genders, isFilterReady, type PeopleFilterProfile, type PeopleFilters } from "#lib/people-filters";
import type { SetupField } from "./PeopleFilterSetup";
import "./PeopleFilterSetup.css";

interface Props {
  filters: PeopleFilters;
  profile?: PeopleFilterProfile;
  languages: string[];
  onChange: (filters: PeopleFilters) => void;
  onSetup: (field: SetupField) => void;
}

export default function PeopleFilterFields({ filters, profile, languages, onChange, onSetup }: Props) {
  function change<K extends keyof PeopleFilters>(key: K, value: PeopleFilters[K]) {
    onChange({ ...filters, [key]: value });
  }

  const ready = (field: Exclude<SetupField, "interests">, title: string, prompt: string, children: ReactNode) => (
    <fieldset className="people-filter-field">
      <legend>{title}</legend>
      {isFilterReady(field, profile) ? <>{children}<button type="button" className="button outline" onClick={() => onSetup(field)}>{t("people.setupEdit")}</button></> :
        <button type="button" className="button outline" onClick={() => onSetup(field)}>{prompt}</button>}
    </fieldset>
  );

  return (
    <>
      {ready("city", t("people.filterDistance"), t("people.setupCity"),
        <select aria-label={t("people.filterDistance")} value={filters.distance} onChange={(event) => change("distance", Number(event.currentTarget.value))}>
          <option value={0}>{t("people.filterAny")}</option>
          {[5, 25, 50, 100, 250, 500].map((distance) => <option key={distance} value={distance}>{t("people.filterKm", { distance })}</option>)}
        </select>)}
      {ready("birthYear", t("people.filterAge"), t("people.setupBirthYear"),
        <div className="people-filter-age">
          <label>{t("people.filterMinAge")}<input type="number" min={0} max={150} value={filters.minAge || ""}
            onChange={(event) => change("minAge", Math.max(0, Math.min(Number(event.currentTarget.value), 150)))} /></label>
          <label>{t("people.filterMaxAge")}<input type="number" min={0} max={150} value={filters.maxAge || ""}
            onChange={(event) => change("maxAge", event.currentTarget.value ? Math.min(150, Math.max(Number(event.currentTarget.value), 0)) : 0)} /></label>
        </div>)}
      {ready("gender", t("people.filterGender"), t("people.setupGender"),
        <select aria-label={t("people.filterGender")} value={filters.gender} onChange={(event) => change("gender", event.currentTarget.value as PeopleFilters["gender"])}>
          <option value="">{t("people.filterAny")}</option>
          {genders.filter((gender) => gender !== "preferNotToSay").map((gender) =>
            <option key={gender} value={gender}>{genderLabel(gender)}</option>)}
        </select>)}
      {ready("languages", t("people.filterLanguages"), t("people.setupLanguages"),
        <select aria-label={t("people.filterLanguages")} value={filters.languages[0] ?? ""} onChange={(event) => change("languages", event.currentTarget.value ? [event.currentTarget.value] : [])}>
          <option value="">{t("people.filterAny")}</option>
          {[...new Set([...languages, ...filters.languages])].map((language) => <option key={language}>{language}</option>)}
        </select>)}
      <label className="people-filter-field">{t("people.filterShared")}
        <select value={filters.shared} onChange={(event) => change("shared", event.currentTarget.value as PeopleFilters["shared"])}>
          <option value="">{t("people.filterAny")}</option>
          <option value="communities">{t("people.filterCommunities")}</option>
          <option value="events">{t("people.filterEvents")}</option>
        </select>
      </label>
      <label className="people-filter-field">{t("people.filterMeeting")}
        <select value={filters.meeting} onChange={(event) => change("meeting", event.currentTarget.value as PeopleFilters["meeting"])}>
          <option value="">{t("people.filterAny")}</option>
          <option value="inPerson">{t("people.filterInPerson")}</option>
          <option value="online">{t("people.filterOnline")}</option>
        </select>
      </label>
    </>
  );
}
