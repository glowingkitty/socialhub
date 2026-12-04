import { localMeetingInput } from "#lib/meeting-date";
import { useGuestAccount } from "#lib/backend/guest";
import { REAL_BACKEND } from "#lib/backend";
import { useEffect, useLayoutEffect, useRef, useState, type ChangeEvent, type FormEvent, type ReactNode } from "react";
import { useStore } from "#lib/store";
import "./ContactForm.css";
import Icon from "./Icon";
import PlatformIcon from "./PlatformIcon";
import PlacePicker from "./PlacePicker";
import { gatheringPlaces } from "#lib/gathering-geo";
import HomeCitiesInput from "./HomeCitiesInput";
import HomeAddressInput from "./HomeAddressInput";
import { platformInfo, type TypedPlatform } from "#lib/contact-links";
import { addressCity, cityAt, cityPoint, currentPosition, knownCity, locationGranted, placeCity, type CityOption } from "#lib/places";
import { photoUrl, preparePhoto } from "#lib/photo-store";
import { demo, type ContactDraft } from "#lib/demo";
import type { HomeAddress, MeetingPlace } from "#lib/types";

export const formPlatforms: TypedPlatform[] = ["signal", "telegram", "instagram", "whatsapp"];

type DraftUpdate = (update: (draft: ContactDraft) => ContactDraft) => void;
/** Controlled by the page (state survives the scan screen), or self-managed for previews. */
type DraftProps =
  | { draft: ContactDraft; onChange: DraftUpdate; initialDraft?: never }
  | { initialDraft: ContactDraft; draft?: never; onChange?: never };
type Props = DraftProps & {
  editing?: boolean;
  /** Focus the name field on mount (after a scan). */
  focusName?: boolean;
  onAddPlatform: (platform: TypedPlatform) => void;
  onScanSocialHub?: () => void;
  onSave: () => void | Promise<void>;
  /** Kept for callers; the form has no Close button (the page's back button leaves). */
  onCancel?: () => void;
  /** Short message above the fields, e.g. a duplicate warning. */
  notice?: ReactNode;
  /** The save button's text (e.g. "Save and send request" after a SocialHub QR). */
  submitLabel?: string;
  /** After a scan: find where you met from your position right away (when location is granted). */
  autoLocate?: boolean;
};

/** Contact form: photo, linked platforms, name, where you met, home cities, home address, phone. */
export default function ContactForm(props: Props) {
  const guest = useGuestAccount();
  const { editing = false, focusName = false, onAddPlatform, onSave, onCancel, notice } = props;
  useStore();
  const [ownDraft, setOwnDraft] = useState<ContactDraft | undefined>(props.initialDraft);
  const draft = props.draft ?? ownDraft!;
  const onChange: DraftUpdate = props.onChange ?? ((update) => setOwnDraft((current) => update(current!)));
  const [error, setError] = useState("");
  const [saving, setSaving] = useState(false);
  const [preparingPhoto, setPreparingPhoto] = useState(false);
  const [openPlatform, setOpenPlatform] = useState<string | null>(null);
  const [newPhotoUrl, setNewPhotoUrl] = useState<string>();
  const nameRef = useRef<HTMLInputElement>(null);
  // Without your position the place map opens at the contact's home city, else the last
  // place you saved for someone, else your own city.
  const lastPlace = demo.contacts.find((contact) => typeof contact.meetingPlace?.latitude === "number")?.meetingPlace;
  const placeFallback =
    (draft.homeCities[0] ? (draft.homeCityPoints?.[draft.homeCities[0]] ?? knownCity(draft.homeCities[0])) : undefined) ??
    (lastPlace ? { latitude: lastPlace.latitude!, longitude: lastPlace.longitude! } : undefined) ??
    knownCity(demo.me.currentCity ?? demo.me.homeCity ?? demo.me.location);
  // Events and spaces you might be at right now: preferred as "where you met" when close by.
  const gatherings = gatheringPlaces([...demo.events, ...demo.spaces]);
  const shownPhoto = newPhotoUrl ?? (draft.photo ? undefined : photoUrl(draft.photoId));

  useEffect(() => {
    if (!draft.photo) {
      setNewPhotoUrl(undefined);
      return;
    }
    const url = URL.createObjectURL(draft.photo);
    setNewPhotoUrl(url);
    return () => URL.revokeObjectURL(url);
  }, [draft.photo]);

  // The form opens at the top (the photo circle in view). The name field gets focus
  // without scrolling, and while the on-screen keyboard opens the page stays put as long
  // as the field is still visible above it (no scrollIntoView, no keyboard push).
  useLayoutEffect(() => {
    const field = nameRef.current;
    if (!field) return;
    const scrollers: Element[] = [];
    for (let node = field.parentElement; node; node = node.parentElement) {
      const overflow = getComputedStyle(node).overflowY;
      if (overflow === "auto" || overflow === "scroll") scrollers.push(node);
    }
    const toTop = () => {
      for (const scroller of scrollers) scroller.scrollTop = 0;
      if (window.scrollY) window.scrollTo(0, 0);
    };
    toTop();
    if (!focusName) return;
    field.focus({ preventScroll: true });
    const viewport = window.visualViewport;
    if (!viewport) return;
    const keep = () => {
      if (field.getBoundingClientRect().bottom <= viewport.height + viewport.offsetTop) toTop();
    };
    viewport.addEventListener("resize", keep);
    viewport.addEventListener("scroll", keep);
    const stop = window.setTimeout(() => {
      viewport.removeEventListener("resize", keep);
      viewport.removeEventListener("scroll", keep);
    }, 1000);
    return () => {
      clearTimeout(stop);
      viewport.removeEventListener("resize", keep);
      viewport.removeEventListener("scroll", keep);
    };
  }, [focusName]);

  /** Prefill a removable home city unless the user already edited cities. */
  function prefillCity(city: string | undefined) {
    if (!city) return;
    onChange((current) =>
      current.homeCitiesTouched || current.homeCities.length ? current : { ...current, homeCities: [city] },
    );
  }

  // No location lookup when the form opens (privacy: data-inventory F22). The home city is
  // prefilled only from a place the person chooses ("Add where you met").

  /** A chosen place without a city gets one from reverse lookup; it can also prefill the home city. */
  function changePlace(place: MeetingPlace | null) {
    onChange((current) => ({ ...current, meetingPlace: place ? { ...place, date: current.meetingPlace?.date } : null }));
    if (!place) return;
    if (place.city && place.country) {
      prefillCity(placeCity(place));
      return;
    }
    if (place.latitude === undefined || place.longitude === undefined) {
      prefillCity(placeCity(place));
      return;
    }
    cityAt(place.latitude, place.longitude)
      .then((label) => {
        if (!label) return;
        const [city, country] = label.split(", ");
        onChange((current) =>
          current.meetingPlace?.name === place.name && current.meetingPlace.latitude === place.latitude && current.meetingPlace.longitude === place.longitude
            ? { ...current, meetingPlace: { ...current.meetingPlace, city: current.meetingPlace.city ?? city, country: current.meetingPlace.country ?? country } }
            : current,
        );
        prefillCity(label);
      })
      .catch(() => undefined);
  }

  /**
   * Home cities need a centre for the People map. Picked suggestions carry one; prefilled
   * or typed cities are looked up once (fixture table, else Photon city search).
   */
  const lookedUp = useRef(new Set<string>());
  useEffect(() => {
    const points = draft.homeCityPoints ?? {};
    for (const city of draft.homeCities) {
      if (points[city] || knownCity(city) || lookedUp.current.has(city)) continue;
      lookedUp.current.add(city);
      cityPoint(city)
        .then((point) => point && onChange((current) => (current.homeCities.includes(city) ? { ...current, homeCityPoints: { ...(current.homeCityPoints ?? {}), [city]: point } } : current)))
        .catch(() => undefined);
    }
  }, [draft.homeCities.join("|")]);

  function changeCities(homeCities: string[], added?: CityOption) {
    onChange((current) => ({
      ...current,
      homeCities,
      homeCitiesTouched: true,
      homeCityPoints: added ? { ...(current.homeCityPoints ?? {}), [added.label]: { latitude: added.latitude, longitude: added.longitude } } : current.homeCityPoints ?? {},
    }));
  }

  /** A chosen address can prefill the home city (same rule as the meeting place). */
  function changeAddress(homeAddress: HomeAddress | null) {
    onChange((current) => ({ ...current, homeAddress }));
    if (homeAddress?.source === "search") prefillCity(addressCity(homeAddress));
  }

  async function choosePhoto(event: ChangeEvent<HTMLInputElement>) {
    const input = event.currentTarget;
    const file = input.files?.[0];
    input.value = "";
    if (!file) return;
    if (!file.type.startsWith("image/")) {
      setError("Please choose an image file.");
      return;
    }
    setPreparingPhoto(true);
    try {
      const photo = await preparePhoto(file);
      setError("");
      onChange((current) => ({ ...current, photo }));
    } catch {
      setError("That photo couldn't be read. Try another one.");
    } finally {
      setPreparingPhoto(false);
    }
  }

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (saving || preparingPhoto) return;
    if (!draft.name.trim() && !draft.accounts.length && !draft.phone.trim()) {
      setError("Please enter a name for your contact.");
      return;
    }
    setError("");
    setSaving(true);
    try {
      await onSave();
    } catch {
      setError("This browser couldn't save the contact. Try again.");
    } finally {
      setSaving(false);
    }
  }

  // The profile link and the SocialHub peer link are bookkeeping, not accounts to show.
  const otherAccounts = draft.accounts.filter((account) => !formPlatforms.includes(account.platform as TypedPlatform) &&
    account.kind !== "socialhub-profile" && account.kind !== "socialhub-peer");

  return (
    <section aria-labelledby="contact-form-title" className="contact-form" data-component="ContactForm">
      <div aria-hidden="true" className="top-circle" data-component="ContactForm"></div>
      <h1 id="contact-form-title" className="sr-only" data-component="ContactForm">
        {editing ? "Edit contact" : "Enter a contact"}
      </h1>
      <form onSubmit={submit} noValidate data-component="ContactForm">
        <div className="photo-picker" data-component="ContactForm">
          {/* The only photo entry point: phones offer the camera or the library from this one picker. */}
          <label className="photo-circle" data-component="ContactForm">
            <input type="file" accept="image/*" onChange={choosePhoto} disabled={preparingPhoto || saving} aria-label="Take or choose a photo of you two" className="sr-only" data-component="ContactForm" />
            {shownPhoto ? (
              <img src={shownPhoto} alt="Contact photo" className="selected-photo" data-component="ContactForm" />
            ) : (
              <>
                <span className="camera" data-component="ContactForm">
                  <Icon name="camera"></Icon>
                </span>
                <span className="photo-text" data-component="ContactForm">
                  Capture a photo
                  <br />
                  of you two
                </span>
              </>
            )}
          </label>
          {shownPhoto ? (
            <button type="button" className="photo-remove" aria-label="Remove photo" disabled={preparingPhoto || saving} data-component="ContactForm" onClick={() => onChange((current) => ({ ...current, photo: undefined, photoId: undefined }))}>
              ×
            </button>
          ) : null}
        </div>
        <div className="scroll-fields" data-component="ContactForm">
          <div className="fields" data-component="ContactForm">
            {notice ? (
              <div className="form-notice" role="status" data-component="ContactForm">
                {notice}
              </div>
            ) : null}
            <div className="platforms" role="group" aria-label="Linked accounts" data-component="ContactForm">
              {formPlatforms.map((platform) => {
                const linked = draft.accounts.filter((account) => account.platform === platform);
                const name = platformInfo[platform].name;
                return linked.length ? (
                  <button
                    key={platform}
                    type="button"
                    className="platform linked"
                    aria-label={`${name} linked: ${linked.map((account) => account.label).join(", ")}`}
                    aria-expanded={openPlatform === platform}
                    onClick={() => setOpenPlatform(openPlatform === platform ? null : platform)}
                    data-component="ContactForm"
                  >
                    <PlatformIcon platform={platform} />
                  </button>
                ) : (
                  <button key={platform} type="button" className="platform unlinked" aria-label={`Add ${name}`} onClick={() => onAddPlatform(platform)} data-component="ContactForm">
                    <PlatformIcon platform={platform} />
                    <span className="plus-badge" aria-hidden="true">
                      +
                    </span>
                  </button>
                );
              })}
              {otherAccounts.map((account) => (
                <button
                  key={account.id}
                  type="button"
                  className="platform linked"
                  aria-label={`${platformInfo[account.platform].name} linked: ${account.label}`}
                  aria-expanded={openPlatform === account.id}
                  onClick={() => setOpenPlatform(openPlatform === account.id ? null : account.id)}
                  data-component="ContactForm"
                >
                  <PlatformIcon platform={account.platform} />
                </button>
              ))}
            </div>
            {openPlatform ? (
              <ul className="platform-details" aria-label="Linked account details" data-component="ContactForm">
                {draft.accounts
                  .filter((account) => account.platform === openPlatform || account.id === openPlatform)
                  .map((account) => (
                    <li key={account.id}>
                      <span>
                        <strong>{platformInfo[account.platform].name}</strong> {account.label}
                        {account.note ? <small>{account.note}</small> : null}
                      </span>
                      <button
                        type="button"
                        onClick={() => {
                          onChange((current) => ({ ...current, accounts: current.accounts.filter((item) => item.id !== account.id) }));
                          setOpenPlatform(null);
                        }}
                      >
                        Remove
                      </button>
                    </li>
                  ))}
              </ul>
            ) : null}
            <label data-component="ContactForm">
              <span className="sr-only">Name</span>
              <input
                ref={nameRef}
                autoComplete="off"
                autoCapitalize="words"
                enterKeyHint="next"
                placeholder={draft.accounts.find((account) => account.handle)?.label ? `Name (${draft.accounts.find((account) => account.handle)!.label})` : "Name"}
                aria-invalid={!!error && !draft.name.trim()}
                value={draft.name}
                onChange={(event) => {
                  const name = event.currentTarget.value;
                  onChange((current) => ({ ...current, name }));
                  setError("");
                }}
                data-component="ContactForm"
              />
            </label>
            <PlacePicker
              previousPlaces={demo.contacts.flatMap(({ meetingPlace }) => meetingPlace ? [meetingPlace] : [])}
              value={draft.meetingPlace}
              onChange={changePlace}
              autoLocate={props.autoLocate}
              gatherings={gatherings}
              fallback={placeFallback}
              onLocated={(here) => cityAt(here.latitude, here.longitude).then(prefillCity).catch(() => undefined)}
            />
            {draft.meetingPlace ? <label>
              <span>When you met</span>
              <input type="datetime-local" value={localMeetingInput(draft.meetingPlace.date)} onChange={(event) => {
                const value = event.currentTarget.value;
                onChange((current) => current.meetingPlace
                  ? { ...current, meetingPlace: { ...current.meetingPlace, date: value ? new Date(value).toISOString() : undefined } }
                  : current);
              }} />
            </label> : null}
            <HomeCitiesInput value={draft.homeCities} onChange={changeCities} />
            <HomeAddressInput
              value={draft.homeAddress ?? null}
              onChange={changeAddress}
              near={draft.homeCities[0] ? (draft.homeCityPoints?.[draft.homeCities[0]] ?? knownCity(draft.homeCities[0])) : undefined}
            />
            <label className="phone-field" data-component="ContactForm">
              <span className="sr-only">Phone number</span>
              <input
                type="tel"
                autoComplete="off"
                placeholder="Phone number"
                value={draft.phone}
                onChange={(event) => {
                  const phone = event.currentTarget.value;
                  onChange((current) => ({ ...current, phone }));
                }}
                data-component="ContactForm"
              />
            </label>
            {REAL_BACKEND ? (
              <>
                <label className="phone-field" data-component="ContactForm">
                  <span className="sr-only">Email</span>
                  <input type="email" placeholder="Email" value={draft.email ?? ""} onChange={(e) => {
                    const email = e.currentTarget.value;
                    onChange((current) => ({ ...current, email }));
                  }} />
                </label>
                <label className="phone-field" data-component="ContactForm">
                  <span className="sr-only">Notes</span>
                  <input placeholder="Notes" value={draft.notes ?? ""} onChange={(e) => {
                    const notes = e.currentTarget.value;
                    onChange((current) => ({ ...current, notes }));
                  }} />
                </label>
              </>
            ) : null}
            {props.onScanSocialHub && !draft.accounts.some(({ kind }) => kind === "socialhub-peer") ? (
              <button type="button" className="button outline" onClick={props.onScanSocialHub}>Scan SocialHub QR</button>
            ) : null}
            <p className="form-note" data-component="ContactForm">
              {REAL_BACKEND && !guest ? "Saved to your account with end-to-end encryption." : "Saved only in this browser."} Place and address search send what you type to OpenStreetMap services.
            </p>
          </div>
        </div>
        {error ? (
          <p role="alert" className="form-error" data-component="ContactForm">
            {error}
          </p>
        ) : null}
        <div className="save-area" data-component="ContactForm">
          <button type="submit" aria-label={props.submitLabel ?? "Save contact"} disabled={preparingPhoto || saving} className="save" data-component="ContactForm">
            {saving ? "Saving…" : props.submitLabel ?? "Save"}
          </button>
        </div>
      </form>
    </section>
  );
}
