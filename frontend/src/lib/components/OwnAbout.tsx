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
const NOTE_MET = "End-to-end encrypted. Only people you’ve met can read it.";
const NOTE_EVERYONE = "Shown on your public profile. Checked against the community guidelines.";
const NOTE_GUEST = "End-to-end encrypted. Only people you meet can read it.";
const e6 = (value: number) => Math.round(value * 1e6);

export default function OwnAbout({ account, nameEditor }: Props) {
  useStore();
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
  const publicCity = publicFields ? publicFields.city ?? "" : ownPublic.city ?? "";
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
          <div className="audience-switch" role="tablist" aria-label="Who sees this version" data-testid="about-audience" data-component="OwnAbout">
            {(["met", "public"] as const).map((value) => (
              <button key={value} type="button" role="tab" aria-selected={audience === value} data-testid={`about-audience-${value}`}
                onClick={() => setAudience(value)} data-component="OwnAbout">
                {value === "public" ? <GlobeIcon /> : <LockIcon />}{value === "public" ? EVERYONE : MET}
              </button>
            ))}
          </div>
          <p className="own-about-note" data-testid="about-audience-note" data-component="OwnAbout">
            {everyone ? NOTE_EVERYONE : NOTE_MET}
          </p>
        </div>
      ) : (
        <p className="own-about-note" data-testid="about-audience-note" data-component="OwnAbout">{NOTE_GUEST}</p>
      )}

      <OwnSharedProfile api={api} everyone={everyone} />

      <section className="own-about-group sc-profilepage panel stack" aria-label="A little about me" data-component="OwnAbout">
        <h2>A little about me</h2>
        {everyone ? (
          <AboutField key="about-public" label="A little about me, for everyone" hideLabel testId="about-public" multiline maxLength={PUBLIC_ABOUT_MAX}
            value={publicAbout} placeholder="Write something for everyone"
            onSave={(text) => savePublic({ about: text || null })} />
        ) : (
          <AboutField key="about-private" label="A little about me, for people you’ve met" hideLabel testId="about-private" multiline maxLength={PRIVATE_ABOUT_MAX}
            value={me.privateAbout ?? ""} placeholder="Write something about yourself"
            onSave={async (text) => { await api.updateShared((shared) => ({ ...shared, note: text || null })); }} />
        )}
      </section>

      <section className="own-about-group sc-profilepage panel stack" aria-label="Home city" data-component="OwnAbout">
        <h2>Home city</h2>
        {everyone ? (
          <AboutField key="city-public" label="Home city, for everyone" hideLabel testId="city-public" city maxLength={CITY_MAX}
            value={publicCity} placeholder="Add a public city (only the city, never your address)"
            onSave={async (label, picked) => {
              const point = await placeOf(label, picked);
              await savePublic({ city: label || null, city_point: point ? [point.latitude, point.longitude] : null });
            }} />
        ) : (
          <AboutField key="city-private" label="Home city, for people you’ve met" hideLabel testId="city-private" city maxLength={CITY_MAX}
            value={privateCityLabel ?? me.privateHomeCity ?? ""} placeholder="Add your home city"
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

      <section className="own-about-group sc-profilepage panel stack" aria-label="Your name" data-component="OwnAbout">
        <h2>Your name</h2>
        {everyone ? (
          <AboutField key="name-public" label="Your name, for everyone" hideLabel testId="name-public" maxLength={40}
            value={publicName} placeholder="Public display name (else your username)"
            onSave={(name) => savePublic({ name: name || null })} />
        ) : (
          <AboutField key="name-private" label="Your name, for people you’ve met" hideLabel testId="name-private" maxLength={80} editRef={(start) => { startName.current = start; }}
            value={me.privateName ?? (REAL_BACKEND ? "" : me.name)} placeholder="How people you meet know you"
            onSave={async (name) => {
              const problem = privateNameProblem(name, !account);
              if (problem) throw new Error(problem);
              await api.setPrivateName(name);
            }} />
        )}
        {account && usernameOf(me) ? (
          <p className="own-about-username" data-component="OwnAbout">Username @{usernameOf(me)} · in Settings → Account and profile</p>
        ) : null}
      </section>

      {REAL_BACKEND || everyone ? null : <DemoHomeAddress />}

      <div className="own-about-group sc-profilepage panel stack" data-component="OwnAbout">
        {editingInterests ? (
          <InterestsEditor>
            <button type="button" className="button" onClick={() => setEditingInterests(false)}>Done</button>
          </InterestsEditor>
        ) : (
          <>
            <h2>Interests</h2>
            <InterestChips items={visibleInterests(me, everyone ? { own: true, publicView: true, met: false } : { own: true, publicView: false, met: true })} mine={ownMatchKeys(me)} own />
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
 * Your optional home address (docs/specs/people-map.md), with who may see it: close friends
 * only (the default) or everyone you've met. Never public, never in a share link or the QR
 * profile. The demo keeps it in this browser; accounts keep it end-to-end encrypted and send it
 * only to the people allowed.
 */
function DemoHomeAddress() {
  const [draft, setDraft] = useState<HomeAddress | null>(demo.me.homeAddress ? { ...demo.me.homeAddress } : null);
  const [visibility, setVisibility] = useState<HomeVisibility>(demo.me.homeAddressVisibility ?? "close_friends");
  const [saved, setSaved] = useState(false);
  const hint = visibility === "met" ? "Visible to everyone you’ve met" : "Visible to close friends only";
  return (
    <section className="own-about-group sc-profilepage panel stack own-address" aria-label="Home address" data-component="OwnAbout">
      <h2>Home address</h2>
      <HomeAddressInput value={draft} onChange={(address) => { setDraft(address); setSaved(false); }} hint={hint} />
      <fieldset className="own-address-visibility sc-profilepage">
        <legend>Who sees it</legend>
        {([["close_friends", "Close friends only"], ["met", "Everyone I’ve met"]] as const).map(([value, label]) => (
          <label key={value}>
            <input type="radio" name="home-visibility" value={value} checked={visibility === value}
              onChange={() => { setVisibility(value); setSaved(false); }} />
            <span>{label}</span>
          </label>
        ))}
        <p className="own-address-note">Never public and never in your share link. Shown on the map as a house.</p>
      </fieldset>
      <button type="button" className="button" onClick={() => {
        if (draft) {
          demo.me.homeAddress = JSON.parse(JSON.stringify(draft));
          demo.me.homeAddressVisibility = visibility;
        } else {
          delete demo.me.homeAddress;
          delete demo.me.homeAddressVisibility;
        }
        saveDemo();
        setSaved(true);
      }}>Save address</button>
      <p className="own-about-username" role="status">{saved ? "✓ Saved" : ""}</p>
    </section>
  );
}
