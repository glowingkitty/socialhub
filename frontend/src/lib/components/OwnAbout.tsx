/**
 * Your own About me, edited in place (owner request, 5 Dec 2026; replaces the Edit profile
 * sheet): ways to reach you, a little about you, your home city, your story, names and interests.
 * Accounts switch once at the top between the version for "People you've met" (end-to-end
 * encrypted private profile) and the one for "Everyone" (public profile, checked against the
 * community guidelines); everything below shows and edits only that version, with the
 * explanation once under the switch (owner correction, 5 Dec 2026). Guests have only the
 * private version and no switch. Native: OwnAboutView.swift.
 */
import { useEffect, useMemo, useRef, useState } from "react";
import { cityPoint, type CityOption } from "#lib/places";
import { demo, saveDemo } from "#lib/demo";
import type { HomeAddress, HomeVisibility } from "#lib/types";
import HomeAddressInput from "./HomeAddressInput";
import { CITY_MAX, ownProfileApi, PRIVATE_ABOUT_MAX, PUBLIC_ABOUT_MAX } from "#lib/own-profile";
import { ownPublic, ownShownCity } from "#lib/public-directory";
import { usernameOf } from "#lib/display-name";
import { backend, REAL_BACKEND } from "#lib/backend";
import { homeFromPlace, placeFromHome } from "#lib/backend/contact-map";
import { useStore } from "#lib/store";
import type { CorePlace, PublicProfileFields } from "#lib/backend/types";
import AboutField, { GlobeIcon, LockIcon } from "./AboutField";
import OwnSharedProfile from "./OwnSharedProfile";
import OwnStory from "./OwnStory";
import OwnBirthday from "./OwnBirthday";
import EventVisibility from "./EventVisibility";
import InterestsEditor from "./InterestsEditor";
import InterestChips from "./InterestChips";
import { ownMatchKeys, visibleInterests } from "#lib/interests";
import { privateNameProblem } from "./PrivateNameField";
import { t, useLanguage } from "#lib/i18n";

interface Props {
  /** A signed-up account (public variants); guests and the demo profile without one don't. */
  account: boolean;
  /** The header's name tap: start editing the name here. */
  nameEditor?: (start: () => void) => void;
}

const e6 = (value: number) => Math.round(value * 1e6);

export default function OwnAbout({ account, nameEditor }: Props) {
  useStore();
  useLanguage();
  const api = useMemo(() => ownProfileApi(account), [account]);
  const [privateCityLabel, setPrivateCityLabel] = useState<string | null>(null);
  const [publicFields, setPublicFields] = useState<PublicProfileFields | null>(null);
  const [editingInterests, setEditingInterests] = useState(false);
  /** Which version you see and edit: the one for people you've met, or the public one. */
  const [audience, setAudience] = useState<"met" | "public">("met");
  // The header's name tap edits the name people you've met see: switch to that version first.
  const startName = useRef<(() => void) | null>(null);
  const [namePending, setNamePending] = useState(false);
  useEffect(() => {
    nameEditor?.(() => { setAudience("met"); setNamePending(true); });
  });
  useEffect(() => {
    if (namePending && audience === "met" && startName.current) {
      setNamePending(false);
      startName.current();
    }
  }, [namePending, audience]);
  useEffect(() => {
    let live = true;
    void api?.shared().then((shared) => {
      if (!live) return;
      setPrivateCityLabel(shared.home_city?.name ?? "");
      demo.me.privateAbout = shared.note?.trim() || undefined;
    }, () => live && setPrivateCityLabel(""));
    void api?.publicFields?.().then((fields) => live && setPublicFields(fields), () => {});
    return () => { live = false; };
  }, [api]);
  if (!api) return null;
  const me = demo.me;
  const publicAbout = publicFields ? publicFields.about ?? "" : ownPublic.about ?? me.publicAbout ?? "";
  // Without a public city, one saved for the People filters is shown to everyone: it is edited here too.
  const publicCity = publicFields ? publicFields.city || publicFields.filter_profile?.city || "" : ownShownCity();
  const publicName = publicFields ? publicFields.name ?? "" : ownPublic.name ?? "";

  async function savePublic(change: Partial<PublicProfileFields>) {
    setPublicFields(await api!.updatePublic!(change));
  }
  async function placeOf(label: string, picked?: CityOption) {
    if (!label) return null;
    return picked ?? await cityPoint(label).catch(() => undefined) ?? null;
  }

  const everyone = audience === "public" && !!api.updatePublic;
  return (
    <div className="own-about" data-component="OwnAbout">
      {api.updatePublic ? (
        <div className="own-about-audience" data-component="OwnAbout">
          <div className="audience-switch" role="tablist" aria-label={t("story.a11yAudienceSwitch")} data-testid="about-audience" data-component="OwnAbout">
            {(["met", "public"] as const).map((value) => (
              <button key={value} type="button" role="tab" aria-selected={audience === value} data-testid={`about-audience-${value}`}
                onClick={() => setAudience(value)} data-component="OwnAbout">
                {value === "public" ? <GlobeIcon /> : <LockIcon />}{value === "public" ? t("story.audienceEveryone") : t("story.audienceMet")}
              </button>
            ))}
          </div>
          <p className="own-about-note" data-testid="about-audience-note" data-component="OwnAbout">
            {everyone ? t("story.audienceNotePublic") : t("story.audienceNoteMet")}
          </p>
        </div>
      ) : (
        <p className="own-about-note" data-testid="about-audience-note" data-component="OwnAbout">{t("story.audienceNoteGuest")}</p>
      )}

      <OwnSharedProfile api={api} everyone={everyone} />

      <section className="own-about-group sc-profilepage panel stack" aria-label={t("story.aboutHeading")} data-component="OwnAbout">
        <h2>{t("story.aboutHeading")}</h2>
        {everyone ? (
          <AboutField key="about-public" label={t("story.aboutPublicLabel")} hideLabel testId="about-public" multiline maxLength={PUBLIC_ABOUT_MAX}
            value={publicAbout} placeholder={t("story.aboutPublicPlaceholder")}
            onSave={(text) => savePublic({ about: text || null })} />
        ) : (
          <AboutField key="about-private" label={t("story.aboutPrivateLabel")} hideLabel testId="about-private" multiline maxLength={PRIVATE_ABOUT_MAX}
            value={me.privateAbout ?? ""} placeholder={t("story.aboutPrivatePlaceholder")}
            onSave={async (text) => { await api.updateShared((shared) => ({ ...shared, note: text || null })); }} />
        )}
      </section>

      <section className="own-about-group sc-profilepage panel stack" aria-label={t("story.cityHeading")} data-component="OwnAbout">
        <h2>{t("story.cityHeading")}</h2>
        {everyone ? (
          <AboutField key="city-public" label={t("story.cityPublicLabel")} hideLabel testId="city-public" city maxLength={CITY_MAX}
            value={publicCity} placeholder={t("story.cityPublicPlaceholder")}
            onSave={async (label, picked) => {
              const point = await placeOf(label, picked);
              await savePublic({ city: label || null, city_point: point ? [point.latitude, point.longitude] : null });
            }} />
        ) : (
          <AboutField key="city-private" label={t("story.cityPrivateLabel")} hideLabel testId="city-private" city maxLength={CITY_MAX}
            value={privateCityLabel ?? me.privateHomeCity ?? ""} placeholder={t("story.cityPrivatePlaceholder")}
            onSave={async (label, picked) => {
              const point = await placeOf(label, picked);
              const place: CorePlace | null = label ? { name: label, ...(point ? { lat_e6: e6(point.latitude), lon_e6: e6(point.longitude) } : {}) } as CorePlace : null;
              const saved = await api.updateShared((shared) => ({ ...shared, home_city: place }));
              setPrivateCityLabel(saved.home_city?.name ?? "");
              if (!account && label) me.homeCity = label;
            }} />
        )}
      </section>

      <OwnStory api={api} everyone={everyone} />

      <section className="own-about-group sc-profilepage panel stack" aria-label={t("story.nameHeading")} data-about-name data-component="OwnAbout">
        <h2>{t("story.nameHeading")}</h2>
        {everyone ? (
          <AboutField key="name-public" label={t("story.namePublicLabel")} hideLabel testId="name-public" maxLength={40}
            value={publicName} placeholder={t("story.namePublicPlaceholder")}
            onSave={(name) => savePublic({ name: name || null })} />
        ) : (
          <AboutField key="name-private" label={t("story.namePrivateLabel")} hideLabel testId="name-private" maxLength={80} editRef={(start) => { startName.current = start; }}
            value={me.privateName ?? (REAL_BACKEND ? "" : me.name)} placeholder={t("story.namePrivatePlaceholder")}
            onSave={async (name) => {
              const problem = privateNameProblem(name, !account);
              if (problem) throw new Error(problem);
              await api.setPrivateName(name);
            }} />
        )}
        {account && usernameOf(me) ? (
          <p className="own-about-username" data-component="OwnAbout">{t("story.usernameLine", { username: usernameOf(me) })}</p>
        ) : null}
      </section>

      {everyone || (REAL_BACKEND && !(account && backend().homeAddress)) ? null : <HomeAddressSection />}
      {everyone || (REAL_BACKEND && !account) ? null : <OwnBirthday />}
      {everyone || (REAL_BACKEND && !account) ? null : <EventVisibility />}

      <div className="own-about-group sc-profilepage panel stack" data-component="OwnAbout">
        {editingInterests ? (
          <InterestsEditor>
            <button type="button" className="button" onClick={() => setEditingInterests(false)}>{t("common.done")}</button>
          </InterestsEditor>
        ) : (
          <>
            <h2>{t("interests.title")}</h2>
            <InterestChips items={visibleInterests(me, everyone ? { own: true, publicView: true, met: false } : { own: true, publicView: false, met: true })} mine={ownMatchKeys(me)} own />
            <button type="button" className="button own-about-edit" onClick={() => setEditingInterests(true)}>
              {(me.interests.length || me.privateInterests?.length) ? t("story.editInterests") : t("story.addInterests")}
            </button>
          </>
        )}
      </div>
    </div>
  );
}

/**
 * Your optional home address (docs/specs/people-map.md), with who may see it: close friends
 * only (the default) or everyone you've met. Never public, never in a share link or the QR
 * profile. The demo keeps it in this browser; accounts keep it in its own end-to-end encrypted
 * record (core `home_address_set`), and the core sends it only to the connections allowed.
 */
function HomeAddressSection() {
  const [draft, setDraft] = useState<HomeAddress | null>(demo.me.homeAddress ? { ...demo.me.homeAddress } : null);
  const [visibility, setVisibility] = useState<HomeVisibility>(demo.me.homeAddressVisibility ?? "close_friends");
  const [status, setStatus] = useState<"" | "saved" | "failed">("");
  const [busy, setBusy] = useState(false);
  useLanguage();
  // Accounts: the record may have changed on another own device.
  useEffect(() => {
    let live = true;
    void (REAL_BACKEND ? backend().homeAddress?.get() : undefined)?.then((view) => {
      if (!live) return;
      setDraft(view.address ? homeFromPlace(view.address) : null);
      setVisibility(view.visibility);
    }, () => {});
    return () => { live = false; };
  }, []);
  async function save() {
    setBusy(true);
    try {
      if (REAL_BACKEND) {
        await backend().homeAddress!.set(draft ? placeFromHome(draft) : null, visibility);
      } else if (draft) {
        demo.me.homeAddress = JSON.parse(JSON.stringify(draft));
        demo.me.homeAddressVisibility = visibility;
      } else {
        delete demo.me.homeAddress;
        delete demo.me.homeAddressVisibility;
      }
      saveDemo();
      setStatus("saved");
    } catch {
      setStatus("failed");
    } finally {
      setBusy(false);
    }
  }
  const hint = visibility === "met" ? t("story.addressHintMet") : t("story.addressHintClose");
  return (
    <section className="own-about-group sc-profilepage panel stack own-address" aria-label={t("story.addressHeading")} data-component="OwnAbout">
      <h2>{t("story.addressHeading")}</h2>
      <HomeAddressInput value={draft} onChange={(address) => { setDraft(address); setStatus(""); }} hint={hint} />
      <fieldset className="own-address-visibility sc-profilepage">
        <legend>{t("story.addressWhoSees")}</legend>
        {([["close_friends", t("story.addressCloseFriends")], ["met", t("story.addressEveryoneMet")]] as const).map(([value, label]) => (
          <label key={value}>
            <input type="radio" name="home-visibility" value={value} checked={visibility === value}
              onChange={() => { setVisibility(value); setStatus(""); }} />
            <span>{label}</span>
          </label>
        ))}
        <p className="own-address-note">{t("story.addressNote")}</p>
      </fieldset>
      <button type="button" className="button" disabled={busy} onClick={() => void save()}>{t("story.addressSave")}</button>
      <p className="own-about-username" role="status">{status === "saved" ? t("story.savedCheck") : status === "failed" ? t("story.saveFailed") : ""}</p>
    </section>
  );
}
