import { useEffect, useId, useState } from "react";
import Modal from "#lib/Modal";
import { backend, REAL_BACKEND } from "#lib/backend";
import { friendlyError } from "#lib/backend/errors";
import { demo, saveDemo } from "#lib/demo";
import { addInterest, fold, ownInterests, type OwnInterest } from "#lib/interests";
import { t } from "#lib/i18n";
import { KNOWN_CITIES, knownCity } from "#lib/places";
import { genderLabel, genders, type Gender, type PeopleFilterProfile, type ProfileField } from "#lib/people-filters";
import InterestPicker from "./InterestPicker";
import "./PeopleFilterSetup.css";

export type SetupField = ProfileField | "interests";
type Audience = OwnInterest["visibility"];
const labels = {
  interests: "interests.title", city: "people.filterDistance", birthYear: "people.filterAge",
  gender: "people.filterGender", languages: "people.filterLanguages",
} as const;

interface FieldDraft {
  text: string;
  gender: Gender | "";
}
function draftValue(profile: PeopleFilterProfile | undefined, field: SetupField): FieldDraft {
  const values = {
    interests: "", city: profile?.city ?? "", birthYear: profile?.birthYear?.toString() ?? "",
    languages: profile?.languages?.join(", ") ?? "", gender: profile?.gender?.description ?? "",
  };
  return { text: values[field], gender: profile?.gender?.kind ?? "" };
}

interface Props { field: SetupField; onClose: () => void }

export default function PeopleFilterSetup({ field, onClose }: Props) {
  const citiesId = useId();
  const [audience, setAudience] = useState<Audience>(field === "birthYear" ? "private" : "public");
  const [interests, setInterests] = useState(() => ownInterests(demo.me));
  const storedDrafts = () => ({
    public: draftValue(demo.me.filterProfile, field),
    private: draftValue(demo.me.privateFilterProfile, field),
  });
  const [drafts, setDrafts] = useState(storedDrafts);
  const [edited, setEdited] = useState<Audience[]>([]);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  // Saving replaces the stored details, so nothing can be typed or saved before they are here.
  const [ready, setReady] = useState(() => !backend().filterDetails);
  const locked = busy || !ready;
  useEffect(() => {
    let open = true;
    void backend().filterDetails?.load().then(() => {
      if (!open) return;
      setInterests(ownInterests(demo.me));
      setDrafts(storedDrafts());
      setReady(true);
    }, (problem) => { if (open) setError(friendlyError(problem, t("common.errorGeneric"))); });
    return () => { open = false; };
  }, [field]);
  const draft = drafts[audience];
  const interestsBackend = backend().interests;
  const canEditPublic = !REAL_BACKEND || !!interestsBackend?.publicAllowed();
  const readOnly = audience === "public" && !canEditPublic;
  const year = new Date().getUTCFullYear();

  function edit(value: FieldDraft) {
    setDrafts({ ...drafts, [audience]: value });
    if (!edited.includes(audience)) setEdited([...edited, audience]);
    setError("");
  }

  function copy() {
    if (field === "interests") {
      const publicInterests = interests.filter((tag) => tag.visibility === "public");
      let privateInterests = interests.filter((tag) => tag.visibility === "private");
      for (const tag of publicInterests) {
        const next = addInterest(privateInterests, tag.key, "private");
        if (next.problem) { setError(next.problem); return; }
        privateInterests = next.list;
      }
      setInterests([...publicInterests, ...privateInterests]);
    } else if (field === "languages") {
      edit({ ...draft, text: [draft.text, drafts.public.text].filter(Boolean).join(", ") });
    } else {
      edit({ ...drafts.public });
    }
  }

  function profilePatch(value: FieldDraft): PeopleFilterProfile {
    const input = value.text.trim();
    switch (field) {
      case "city":
        if (input && !knownCity(input)) throw new Error(t("people.setupUnknownCity"));
        return { city: input || undefined };
      case "birthYear": {
        const birthYear = Number(input);
        if (input && (!Number.isInteger(birthYear) || birthYear < 1900 || birthYear > year)) throw new Error(t("people.setupInvalid"));
        return { birthYear: input ? birthYear : undefined };
      }
      case "languages": {
        const languages = new Map<string, string>();
        for (const token of input.split(",")) {
          const label = token.trim();
          if (label && !languages.has(fold(label))) languages.set(fold(label), label);
        }
        if (languages.size > 20 || [...languages.values()].some((label) => label.length > 40)) throw new Error(t("people.setupInvalid"));
        return { languages: languages.size ? [...languages.values()] : undefined };
      }
      case "gender":
        if (value.gender === "selfDescribe" && (!input || input.length > 80)) throw new Error(t("people.setupInvalid"));
        return { gender: value.gender ? { kind: value.gender, description: value.gender === "selfDescribe" ? input : undefined } : undefined };
      case "interests": return {};
    }
  }

  async function save() {
    setBusy(true);
    setError("");
    try {
      if (field === "interests") {
        await interestsBackend?.save(interests);
      } else {
        const changes = edited.map((scope) => ({ scope, patch: profilePatch(drafts[scope]) }));
        for (const { scope, patch } of changes) {
          const key = scope === "public" ? "filterProfile" : "privateFilterProfile";
          if (REAL_BACKEND) {
            if (scope === "public") {
              const data = backend().publicProfile!;
              // Only what was saved as a filter field before: never a copy of the public city.
              const { city, filter_profile } = await data.get();
              const kept = { ...filter_profile };
              if (kept.city === city) delete kept.city;
              await data.set({ filter_profile: { ...kept, ...patch } });
            } else {
              await backend().sharedProfile!.setFilterProfile(field, patch[field] ?? null);
            }
          } else {
            const value = { ...demo.me[key], ...patch };
            if (patch[field] === undefined) delete value[field];
            demo.me[key] = value;
            saveDemo();
          }
        }
      }
      onClose();
    } catch (problem) {
      setError(friendlyError(problem, t("people.setupInvalid")));
    } finally {
      setBusy(false);
    }
  }

  const inputLabel = field === "city" ? t("people.setupCityLabel") : field === "birthYear" ? t("people.setupBirthYearLabel") : t("people.setupLanguagesLabel");
  return (
    <Modal animateOpening={false} aria-label={t(labels[field])} className="people-filter-setup" onClose={() => { if (!busy) onClose(); }}>
      <header className="filter-panel-header">
        <h2>{t(labels[field])}</h2>
        <button type="button" disabled={busy} aria-label={t("shell.closeFilters")} onClick={onClose}>×</button>
      </header>
      <div className="people-filter-setup-body">
        {field !== "birthYear" ? <>
          <div className="people-setup-tabs" role="group" aria-label={t("people.setupTitle")}>
            {(["public", "private"] as const).map((scope) => (
              <button key={scope} type="button" className="button outline" aria-pressed={scope === audience} disabled={busy}
                onClick={() => { setAudience(scope); if (ready) setError(""); }}>
                {t(scope === "public" ? "people.setupPublic" : "people.setupPrivate")}
              </button>
            ))}
          </div>
          <p className="filter-hint">{t(audience === "public" ? "people.setupPublicHint" : "people.setupPrivateHint")}</p>
          {audience === "private" ? <button type="button" disabled={locked} className="button outline" onClick={copy}>{t("people.setupCopy")}</button> : null}
        </> : <p className="filter-hint">{t("people.setupOnlyFiltering")}</p>}
        {readOnly ? <p>{t("people.setupPublicAccount")}</p> : field === "interests" ? (
          <fieldset className="people-setup-interests" disabled={locked}>
            <InterestPicker key={audience} value={interests.filter((item) => item.visibility === audience)}
              onChange={(next) => setInterests([...interests.filter((item) => item.visibility !== audience), ...next])}
              audience={audience} checkTag={audience === "public" ? interestsBackend?.check : undefined} />
          </fieldset>
        ) : field === "gender" ? (
          <>
            <label>{t("people.filterGender")}
              <select value={draft.gender} disabled={locked} onChange={(event) => edit({ ...draft, gender: event.currentTarget.value as Gender | "" })}>
                <option value="">{t("people.filterAny")}</option>
                {genders.map((kind) => <option key={kind} value={kind}>{genderLabel(kind)}</option>)}
              </select>
            </label>
            {draft.gender === "selfDescribe" ? <label>{t("people.setupGenderDescription")}
              <input value={draft.text} maxLength={80} disabled={locked} onChange={(event) => edit({ ...draft, text: event.currentTarget.value })} />
            </label> : null}
          </>
        ) : (
          <label>{inputLabel}
            {field === "city" ? <span className="filter-hint">{t("people.setupApproximate")}</span> : null}
            <input value={draft.text} disabled={locked} type={field === "birthYear" ? "number" : "text"} min={field === "birthYear" ? 1900 : undefined}
              max={field === "birthYear" ? year : undefined} list={field === "city" ? citiesId : undefined}
              onChange={(event) => edit({ ...draft, text: event.currentTarget.value })} />
            {field === "city" ? <datalist id={citiesId}>{Object.keys(KNOWN_CITIES).map((city) =>
              <option key={city} value={city[0].toUpperCase() + city.slice(1)} />)}</datalist> : null}
          </label>
        )}
        {error ? <p role="alert">{error}</p> : ready ? null : <p role="status" className="filter-hint">{t("common.loading")}</p>}
      </div>
      <footer className="filter-panel-footer">
        <button className="button primary" disabled={locked} onClick={() => void save()}>{t("people.setupSave")}</button>
      </footer>
    </Modal>
  );
}
