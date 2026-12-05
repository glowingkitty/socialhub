/**
 * Your own About me, edited in place (owner request, 5 Dec 2026; replaces the Edit profile
 * sheet): ways to reach you, a little about you, your home city, your names and interests. Each
 * field has a "People you've met" variant (end-to-end encrypted private profile) and, for
 * accounts, a public one ("Everyone", the public text checked against the community
 * guidelines). Guests have only the private variant. Native: OwnAboutView.swift.
 */
import { useEffect, useMemo, useState } from "react";
import { cityPoint, type CityOption } from "#lib/places";
import { demo, saveDemo } from "#lib/demo";
import type { HomeAddress } from "#lib/types";
import HomeAddressInput from "./HomeAddressInput";
import { CITY_MAX, ownProfileApi, PRIVATE_ABOUT_MAX, PUBLIC_ABOUT_MAX } from "#lib/own-profile";
import { ownPublic } from "#lib/public-directory";
import { usernameOf } from "#lib/display-name";
import { REAL_BACKEND } from "#lib/backend";
import { useStore } from "#lib/store";
import type { CorePlace, PublicProfileFields } from "#lib/backend/types";
import AboutField, { GlobeIcon, LockIcon } from "./AboutField";
import OwnSharedProfile from "./OwnSharedProfile";
import OwnStory from "./OwnStory";
import InterestsEditor from "./InterestsEditor";
import InterestChips from "./InterestChips";
import { ownMatchKeys, visibleInterests } from "#lib/interests";
import { privateNameProblem } from "./PrivateNameField";

interface Props {
  /** A signed-up account (public variants); guests and the demo profile without one don't. */
  account: boolean;
  /** The header's name tap: start editing the name here. */
  nameEditor?: (start: () => void) => void;
}

const MET = "People you’ve met";
const EVERYONE = "Everyone";
const e6 = (value: number) => Math.round(value * 1e6);

export default function OwnAbout({ account, nameEditor }: Props) {
  useStore();
  const api = useMemo(() => ownProfileApi(account), [account]);
  const [privateCityLabel, setPrivateCityLabel] = useState<string | null>(null);
  const [publicFields, setPublicFields] = useState<PublicProfileFields | null>(null);
  const [editingInterests, setEditingInterests] = useState(false);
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
  const publicCity = publicFields ? publicFields.city ?? "" : ownPublic.city ?? "";
  const publicName = publicFields ? publicFields.name ?? "" : ownPublic.name ?? "";

  async function savePublic(change: Partial<PublicProfileFields>) {
    setPublicFields(await api!.updatePublic!(change));
  }
  async function placeOf(label: string, picked?: CityOption) {
    if (!label) return null;
    return picked ?? await cityPoint(label).catch(() => undefined) ?? null;
  }

  return (
    <div className="own-about" data-component="OwnAbout">
      <OwnSharedProfile api={api} />

      <section className="own-about-group sc-profilepage panel stack" aria-label="A little about me" data-component="OwnAbout">
        <h2>A little about me</h2>
        <AboutField label={MET} icon={<LockIcon />} testId="about-private" multiline maxLength={PRIVATE_ABOUT_MAX}
          value={me.privateAbout ?? ""} placeholder="Write something about yourself"
          hint={account ? "End-to-end encrypted. Only people you’ve met can read it." : "End-to-end encrypted. Only people you meet can read it."}
          onSave={async (text) => { await api.updateShared((shared) => ({ ...shared, note: text || null })); }} />
        {api.updatePublic ? (
          <AboutField label={EVERYONE} icon={<GlobeIcon />} testId="about-public" multiline maxLength={PUBLIC_ABOUT_MAX}
            value={publicAbout} placeholder="Write something for everyone"
            hint="Shown on your public profile. Checked against the community guidelines before it’s saved."
            onSave={(text) => savePublic({ about: text || null })} />
        ) : null}
      </section>

      <section className="own-about-group sc-profilepage panel stack" aria-label="Home city" data-component="OwnAbout">
        <h2>Home city</h2>
        <AboutField label={MET} icon={<LockIcon />} testId="city-private" city maxLength={CITY_MAX}
          value={privateCityLabel ?? me.privateHomeCity ?? ""} placeholder="Add your home city"
          onSave={async (label, picked) => {
            const point = await placeOf(label, picked);
            const place: CorePlace | null = label ? { name: label, ...(point ? { lat_e6: e6(point.latitude), lon_e6: e6(point.longitude) } : {}) } as CorePlace : null;
            const saved = await api.updateShared((shared) => ({ ...shared, home_city: place }));
            setPrivateCityLabel(saved.home_city?.name ?? "");
            if (!account && label) me.homeCity = label;
          }} />
        {api.updatePublic ? (
          <AboutField label={EVERYONE} icon={<GlobeIcon />} testId="city-public" city maxLength={CITY_MAX}
            value={publicCity} placeholder="Add a public city"
            hint="Only the city, never your address. People sorts by it."
            onSave={async (label, picked) => {
              const point = await placeOf(label, picked);
              await savePublic({ city: label || null, city_point: point ? [point.latitude, point.longitude] : null });
            }} />
        ) : null}
      </section>

      {/* The About me story: prompt cards, a project and photos in one order (OwnStory.tsx). */}
      <OwnStory api={api} />

      <section className="own-about-group sc-profilepage panel stack" aria-label="Your name" data-component="OwnAbout">
        <h2>Your name</h2>
        <AboutField label={MET} icon={<LockIcon />} testId="name-private" maxLength={80} editRef={nameEditor}
          value={me.privateName ?? (REAL_BACKEND ? "" : me.name)} placeholder="How people you meet know you"
          onSave={async (name) => {
            const problem = privateNameProblem(name, !account);
            if (problem) throw new Error(problem);
            await api.setPrivateName(name);
          }} />
        {api.updatePublic ? (
          <AboutField label={EVERYONE} icon={<GlobeIcon />} testId="name-public" maxLength={40}
            value={publicName} placeholder="Public display name (else your username)"
            onSave={(name) => savePublic({ name: name || null })} />
        ) : null}
        {account && usernameOf(me) ? (
          <p className="own-about-username" data-component="OwnAbout">Username @{usernameOf(me)} · in Settings → Account and profile</p>
        ) : null}
      </section>

      {REAL_BACKEND ? null : <DemoHomeAddress />}

      <div className="own-about-group sc-profilepage panel stack" data-component="OwnAbout">
        {editingInterests ? (
          <InterestsEditor>
            <button type="button" className="button" onClick={() => setEditingInterests(false)}>Done</button>
          </InterestsEditor>
        ) : (
          <>
            <h2>Interests</h2>
            {/* Public first, then private ones with a lock. */}
            <InterestChips items={visibleInterests(me, { own: true, publicView: false, met: true })} mine={ownMatchKeys(me)} own />
            <button type="button" className="button own-about-edit" onClick={() => setEditingInterests(true)}>
              {(me.interests.length || me.privateInterests?.length) ? "Edit interests" : "Add interests"}
            </button>
          </>
        )}
      </div>
    </div>
  );
}

/**
 * The demo profile's optional home address, for close friends only (the fixtures People map).
 * Accounts don't have it on the profile yet.
 */
function DemoHomeAddress() {
  const [draft, setDraft] = useState<HomeAddress | null>(demo.me.homeAddress ? { ...demo.me.homeAddress } : null);
  const [saved, setSaved] = useState(false);
  return (
    <section className="own-about-group sc-profilepage panel stack own-address" aria-label="Home address" data-component="OwnAbout">
      <h2>Home address</h2>
      <HomeAddressInput value={draft} onChange={(address) => { setDraft(address); setSaved(false); }} hint="Visible to close friends only" />
      <button type="button" className="button" onClick={() => {
        if (draft) demo.me.homeAddress = JSON.parse(JSON.stringify(draft));
        else delete demo.me.homeAddress;
        saveDemo();
        setSaved(true);
      }}>Save address</button>
      <p className="own-about-username" role="status">{saved ? "✓ Saved" : ""}</p>
    </section>
  );
}
