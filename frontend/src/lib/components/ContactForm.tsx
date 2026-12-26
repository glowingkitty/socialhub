import MeetingDateInput from "./MeetingDateInput";
import ContactImageCrop from "./ContactImageCrop";
import ImageUpload, { ImageFileInput, UploadIcon } from "./ImageUpload";
import PrivateMessengers from "./PrivateMessengers";
import SectionHeader from "./SectionHeader";
import type { ProfileGlyph } from "./ProfileGlyphs";
import { displayProfileBackground } from "#lib/profile-backgrounds";
import BirthdayInput from "./BirthdayInput";
import { useGuestAccount } from "#lib/backend/guest";
import { REAL_BACKEND } from "#lib/backend";
import { Fragment, useEffect, useLayoutEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useStore } from "#lib/store";
import "./ContactForm.css";
import PlatformIcon, { linkText, platformName } from "./PlatformIcon";
import { t } from "#lib/i18n";
import PlacePicker from "./PlacePicker";
import MetCard from "./MetCard";
import MetPicture from "./MetPicture";
import MetSheet from "./MetSheet";
import PlaceSheet from "./PlaceSheet";
import Lucide from "./Lucide";
import { nearestOf, nearPlaces } from "#lib/near-places";
import { REFINED } from "#lib/refined";
import { linkMeetingPlace } from "#lib/met-default";
import { resolveMetDefault } from "#lib/met-context";
import HomeAddressInput from "./HomeAddressInput";
import { platformInfo, type TypedPlatform } from "#lib/contact-links";
import { addressCity, cityAt, cityPoint, currentPosition, knownCity, locationGranted } from "#lib/places";
import { photoUrl } from "#lib/photo-store";
import { demo, type ContactDraft } from "#lib/demo";
import type { HomeAddress, MeetingPlace, SavedContact } from "#lib/types";

export const formPlatforms: TypedPlatform[] = ["signal", "telegram", "instagram", "whatsapp"];

type DraftUpdate = (update: (draft: ContactDraft) => ContactDraft) => void;
/** Controlled by the page (state survives the scan screen), or self-managed for previews. */
type DraftProps =
  | { draft: ContactDraft; onChange: DraftUpdate; initialDraft?: never }
  | { initialDraft: ContactDraft; draft?: never; onChange?: never };
type Props = DraftProps & {
  editing?: boolean;
  /** The contact being edited (its profile background shows at the top). */
  contactId?: string;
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
  /** The `m` field of the scanned connection code: the event or space the other person is at. */
  metCode?: string | null;
};

/** One titled group of the Edit contact form (shared SectionHeader, icon required). */
function Section({ id, glyph, title, children }: { id: string; glyph: ProfileGlyph; title: string; children: ReactNode }) {
  return (
    <section className="form-section" data-component="ContactForm">
      <SectionHeader id={id} glyph={glyph}>{title}</SectionHeader>
      {children}
    </section>
  );
}

/** Contact form: photo, linked platforms, name, where you met, home cities, home address, phone. */
export default function ContactForm(props: Props) {
  const guest = useGuestAccount();
  const { editing = false, contactId, focusName = false, onAddPlatform, onSave, onCancel, notice } = props;
  useStore();
  const [ownDraft, setOwnDraft] = useState<ContactDraft | undefined>(props.initialDraft);
  const draft = props.draft ?? ownDraft!;
  const onChange: DraftUpdate = props.onChange ?? ((update) => setOwnDraft((current) => update(current!)));
  const [error, setError] = useState("");
  /** Refined: the sheet about where you met is open: the places around you, or the chosen one with its date. */
  const [placing, setPlacing] = useState(false);
  const [saving, setSaving] = useState(false);
  const [photoFile, setPhotoFile] = useState<File>();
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
  // SocialHub's own events and spaces: listed first in the place picker (docs/specs/met-default.md).
  const socialhub = { events: demo.events, spaces: demo.spaces };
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

  // A new contact starts with where you most likely are: checked in, a joined event that is on, the
  // scanned code's event or space, or a saved space nearby. Changeable before saving.
  useEffect(() => {
    if (editing || draft.meetingPlace || draft.importSource) return;
    let live = true;
    void resolveMetDefault(props.metCode).then((found) => {
      if (!live || !found) return;
      onChange((current) => (current.meetingPlace ? current : { ...current, meetingPlace: found.place }));
    });
    return () => { live = false; };
  }, []);

  // After a scan (refined): the nearest place, when the position is already allowed. The old picker does this itself.
  useEffect(() => {
    if (!REFINED || !props.autoLocate || draft.meetingPlace) return;
    let live = true;
    void (async () => {
      if (!await locationGranted()) return;
      const { coords } = await currentPosition();
      const near = nearestOf(await nearPlaces({ latitude: coords.latitude, longitude: coords.longitude }));
      if (live && near) onChange((current) => current.meetingPlace ? current : { ...current, meetingPlace: linkMeetingPlace(near.place, demo.spaces) });
    })().catch(() => undefined);
    return () => { live = false; };
  }, [props.autoLocate]);

  function changePlace(place: MeetingPlace | null) {
    // A map place that is clearly one of SocialHub's spaces is stored linked to it.
    const linked = place ? linkMeetingPlace(place, demo.spaces) : null;
    onChange((current) => ({ ...current, meetingPlace: linked ? { ...linked, date: linked.date ?? current.meetingPlace?.date } : null }));
    if (!place || (place.city && place.country) || place.latitude === undefined || place.longitude === undefined) return;
    const { latitude, longitude } = place;
    void cityAt(latitude, longitude).then((label) => {
      if (!label) return;
      const [city, country] = label.split(", ");
      onChange((current) =>
        current.meetingPlace?.name === place.name && current.meetingPlace.latitude === latitude && current.meetingPlace.longitude === longitude
          ? { ...current, meetingPlace: { ...current.meetingPlace, city: current.meetingPlace.city ?? city, country: current.meetingPlace.country ?? country } }
          : current,
      );
    }).catch(() => undefined);
  }

  function changeAddress(homeAddress: HomeAddress | null) {
    const city = addressCity(homeAddress);
    onChange((current) => ({ ...current, homeAddress, homeCities: city ? [city] : [], homeCityPoints: {}, homeCitiesTouched: true }));
    if (city && !knownCity(city)) void cityPoint(city).then((point) => {
      if (point) onChange((current) => current.homeAddress === homeAddress
        ? { ...current, homeCityPoints: { [city]: point } } : current);
    }).catch(() => undefined);
  }

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (saving || !!photoFile) return;
    if (!draft.name.trim() && !draft.accounts.length && !draft.phone.trim()) {
      setError(t("addContact.nameRequired"));
      return;
    }
    setError("");
    setSaving(true);
    try {
      await onSave();
    } catch {
      setError(t("addContact.browserSaveFailed"));
    } finally {
      setSaving(false);
    }
  }

  // The profile link and the SocialHub peer link are bookkeeping, not accounts to show.
  const header = editing && contactId
    ? displayProfileBackground(undefined, demo.contacts.find(({ id }) => id === contactId) ?? ({ id: contactId } as SavedContact))?.header : undefined;
  const nameField = (
            <label data-component="ContactForm">
      <span className="sr-only">{t("addContact.name")}</span>
      <input
        ref={nameRef}
        autoComplete="off"
        autoCapitalize="words"
        enterKeyHint="next"
        placeholder={draft.accounts.find((account) => account.handle)?.label ? t("addContact.nameWithHandle", { handle: linkText(draft.accounts.find((account) => account.handle)!.label) }) : t("addContact.name")}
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
  );
  const met = draft.meetingPlace;
  const placeFields = REFINED ? (
    <div className="contact-met">
      {met ? <MetCard place={met} picture={<MetPicture place={met} />} onEdit={() => setPlacing(true)} />
        : <button type="button" className="contact-met-add" onClick={() => setPlacing(true)}><Lucide name="map-pin" size={20} />{t("places.metAdd")}</button>}
      {met ? <button type="button" className="contact-met-remove" aria-label={t("places.remove")} title={t("places.remove")} onClick={() => changePlace(null)}><Lucide name="x" size={18} /></button> : null}
    </div>
  ) : (
    <>
      <PlacePicker
        previousPlaces={demo.contacts.flatMap(({ meetingPlace }) => meetingPlace ? [meetingPlace] : [])}
        value={draft.meetingPlace}
        onChange={changePlace}
        autoLocate={props.autoLocate}
        socialhub={socialhub}
        fallback={placeFallback}
      />
      {draft.meetingPlace ? <MeetingDateInput key={draft.meetingPlace.name} value={draft.meetingPlace.date}
        onChange={(date) => onChange((current) => current.meetingPlace
          ? { ...current, meetingPlace: { ...current.meetingPlace, date } } : current)} /> : null}
    </>
  );
  const otherAccounts = draft.accounts.filter((account) => !formPlatforms.includes(account.platform as TypedPlatform) &&
    account.kind !== "socialhub-profile" && account.kind !== "socialhub-peer");

  return (
    <section aria-labelledby="contact-form-title" className={["contact-form", editing ? "editing" : ""].filter(Boolean).join(" ")} data-component="ContactForm">
      <div aria-hidden="true" className="top-circle" data-component="ContactForm">{header ? <img className="top-background" src={header} alt="" /> : null}</div>
      <h1 id="contact-form-title" className="sr-only" data-component="ContactForm">
        {editing ? t("addContact.editTitle") : t("addContact.enterTitle")}
      </h1>
      <form onSubmit={submit} noValidate data-component="ContactForm">
        {editing ? (
        <div className="photo-picker" data-component="ContactForm">
          <div className="photo-circle" data-component="ContactForm">
            {shownPhoto ? (
              <img src={shownPhoto} alt={t("addContact.photoAlt")} className="selected-photo" data-component="ContactForm" />
            ) : (
              <span className="camera" data-component="ContactForm"><UploadIcon /></span>
            )}
          </div>
        </div>
        ) : (
        <div className="photo-picker" data-component="ContactForm">
            {/* The only photo entry point: phones offer the camera or the library from this one picker. */}
            <label className="photo-circle" data-component="ContactForm">
              <ImageFileInput label={t("addContact.photoInput")} disabled={!!photoFile || saving} onChoose={setPhotoFile} />
              {shownPhoto ? (
                <img src={shownPhoto} alt={t("addContact.photoAlt")} className="selected-photo" data-component="ContactForm" />
              ) : (
                <>
                  <span className="camera" data-component="ContactForm">
                    <UploadIcon />
                  </span>
                  <span className="photo-text" data-component="ContactForm">
                    {t("addContact.photoCapture").split("\n").map((line, i) => <Fragment key={i}>{i ? <br /> : null}{line}</Fragment>)}
                  </span>
                </>
              )}
              {shownPhoto ? <span className="photo-upload-badge" aria-hidden="true"><UploadIcon /></span> : null}
            </label>
            {shownPhoto ? (
              <button type="button" className="photo-remove" aria-label={t("addContact.removePhoto")} disabled={!!photoFile || saving} data-component="ContactForm" onClick={() => onChange((current) => ({ ...current, photo: undefined, photoId: undefined }))}>
                ×
              </button>
            ) : null}
          </div>
        )}
        <div className="scroll-fields" data-component="ContactForm">
          <div className="fields" data-component="ContactForm">
            {notice ? (
              <div className="form-notice" role="status" data-component="ContactForm">
                {notice}
              </div>
            ) : null}
            {editing ? (
              <>
            <Section id="form-photo-title" glyph="posts" title={t("addContact.formPhoto")}>
              <div className="photo-actions" data-component="ContactForm">
                <ImageUpload label={t("addContact.photoInput")} className="chip-button" disabled={!!photoFile || saving} onChoose={setPhotoFile}>
                  {shownPhoto ? t("addContact.photoChange") : t("addContact.photoAdd")}
                </ImageUpload>
                {shownPhoto ? (
                  <button type="button" className="chip-button danger" disabled={!!photoFile || saving} data-component="ContactForm"
                    onClick={() => onChange((current) => ({ ...current, photo: undefined, photoId: undefined }))}>
                    <svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d="M4 7h16M9 7V4h6v3M6 7l1 13h10l1-13M10 11v6M14 11v6" /></svg>
                    {t("addContact.removePhoto")}
                  </button>
                ) : null}
              </div>
            </Section>
            <Section id="form-name-title" glyph="mutual" title={t("addContact.formName")}>
              {nameField}
            </Section>
            <Section id="form-ways-title" glyph="invite" title={t("addContact.formWays")}>
              <PrivateMessengers draftEdit={{ draft, onChange }} />
            </Section>
            <Section id="form-met-title" glyph="pin" title={t("addContact.formMet")}>
              {placeFields}
            </Section>
            <Section id="form-home-title" glyph="home" title={t("addContact.formHome")}>
              <HomeAddressInput
                allowCity
                value={draft.homeAddress ?? null}
                onChange={changeAddress}
                near={draft.homeCities[0] ? (draft.homeCityPoints?.[draft.homeCities[0]] ?? knownCity(draft.homeCities[0])) : undefined}
              />
            </Section>
            <Section id="form-birthday-title" glyph="cake" title={t("addContact.formBirthday")}>
              <BirthdayInput value={draft.birthday} onChange={(birthday) => onChange((current) => ({ ...current, birthday }))} />
            </Section>
            <Section id="form-notes-title" glyph="notes" title={t("addContact.formNotes")}>
              <textarea className="notes-field" rows={3} aria-labelledby="form-notes-title" placeholder={t("addContact.notes")} value={draft.notes ?? ""} data-component="ContactForm"
                onChange={(event) => { const notes = event.currentTarget.value; onChange((current) => ({ ...current, notes })); }} />
            </Section>
              </>
            ) : (
              <>
            <div className="platforms" role="group" aria-label={t("addContact.linkedAccounts")} data-component="ContactForm">
              {formPlatforms.map((platform) => {
                const linked = draft.accounts.filter((account) => account.platform === platform);
                const name = platformInfo[platform].name;
                return linked.length ? (
                  <button
                    key={platform}
                    type="button"
                    className="platform linked"
                    aria-label={t("addContact.a11yLinked", { platform: name, accounts: linked.map((account) => linkText(account.label)).join(", ") })}
                    aria-expanded={openPlatform === platform}
                    onClick={() => setOpenPlatform(openPlatform === platform ? null : platform)}
                    data-component="ContactForm"
                  >
                    <PlatformIcon platform={platform} />
                  </button>
                ) : (
                  <button key={platform} type="button" className="platform unlinked" aria-label={t("addContact.a11yAddPlatform", { platform: name })} onClick={() => onAddPlatform(platform)} data-component="ContactForm">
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
                  aria-label={t("addContact.a11yLinked", { platform: platformName(account.platform), accounts: linkText(account.label) })}
                  aria-expanded={openPlatform === account.id}
                  onClick={() => setOpenPlatform(openPlatform === account.id ? null : account.id)}
                  data-component="ContactForm"
                >
                  <PlatformIcon platform={account.platform} />
                </button>
              ))}
            </div>
            {openPlatform ? (
              <ul className="platform-details" aria-label={t("addContact.linkedAccountDetails")} data-component="ContactForm">
                {draft.accounts
                  .filter((account) => account.platform === openPlatform || account.id === openPlatform)
                  .map((account) => (
                    <li key={account.id}>
                      <span>
                        <strong>{platformName(account.platform)}</strong> {linkText(account.label)}
                        {account.note ? <small>{linkText(account.note)}</small> : null}
                      </span>
                      <button
                        type="button"
                        onClick={() => {
                          onChange((current) => ({ ...current, accounts: current.accounts.filter((item) => item.id !== account.id) }));
                          setOpenPlatform(null);
                        }}
                      >
                        {t("common.remove")}
                      </button>
                    </li>
                  ))}
              </ul>
            ) : null}
            <label data-component="ContactForm">
              <span className="sr-only">{t("addContact.name")}</span>
              <input
                ref={nameRef}
                autoComplete="off"
                autoCapitalize="words"
                enterKeyHint="next"
                placeholder={draft.accounts.find((account) => account.handle)?.label ? t("addContact.nameWithHandle", { handle: linkText(draft.accounts.find((account) => account.handle)!.label) }) : t("addContact.name")}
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
            {placeFields}
            <HomeAddressInput
              allowCity
              value={draft.homeAddress ?? null}
              onChange={changeAddress}
              near={draft.homeCities[0] ? (draft.homeCityPoints?.[draft.homeCities[0]] ?? knownCity(draft.homeCities[0])) : undefined}
            />
            <label className="phone-field" data-component="ContactForm">
              <span className="sr-only">{t("addContact.phone")}</span>
              <input
                type="tel"
                autoComplete="off"
                placeholder={t("addContact.phone")}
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
                  <span className="sr-only">{t("addContact.email")}</span>
                  <input type="email" placeholder={t("addContact.email")} value={draft.email ?? ""} onChange={(e) => {
                    const email = e.currentTarget.value;
                    onChange((current) => ({ ...current, email }));
                  }} />
                </label>
                <label className="phone-field" data-component="ContactForm">
                  <span className="sr-only">{t("addContact.notes")}</span>
                  <input placeholder={t("addContact.notes")} value={draft.notes ?? ""} onChange={(e) => {
                    const notes = e.currentTarget.value;
                    onChange((current) => ({ ...current, notes }));
                  }} />
                </label>
              </>
            ) : null}
            <BirthdayInput value={draft.birthday} onChange={(birthday) => onChange((current) => ({ ...current, birthday }))} />
            {props.onScanSocialHub && !draft.accounts.some(({ kind }) => kind === "socialhub-peer") ? (
              <button type="button" className="button outline" onClick={props.onScanSocialHub}>{t("addContact.scanSocialHubQr")}</button>
            ) : null}
              </>
            )}
            <p className="form-note" data-component="ContactForm">
              {REAL_BACKEND && !guest ? t("addContact.formNoteAccount") : t("addContact.formNoteBrowser")}
            </p>
          </div>
        </div>
        {error ? (
          <p role="alert" className="form-error" data-component="ContactForm">
            {error}
          </p>
        ) : null}
        <div className="save-area" data-component="ContactForm">
          <button type="submit" aria-label={props.submitLabel ?? t("addContact.saveContact")} disabled={!!photoFile || saving} className="save" data-component="ContactForm">
            {saving ? t("addContact.saving") : props.submitLabel ?? t("common.save")}
          </button>
        </div>
      </form>
      {photoFile ? <ContactImageCrop file={photoFile} shape="picture" onCancel={() => setPhotoFile(undefined)}
        onSave={(photo) => { onChange((current) => ({ ...current, photo })); setPhotoFile(undefined); }} /> : null}
      {placing && !met ? <PlaceSheet heading={t("addContact.whereDidYouMeet")} ask purpose="met" locate="ask" around={placeFallback}
        action={{ icon: "check", label: t("common.save") }} onDone={(place) => { changePlace(place); setPlacing(false); }} onClose={() => setPlacing(false)} /> : null}
      {placing && met ? <MetSheet name={draft.name.trim().split(/\s+/)[0]} value={draft.meetingPlace} onSave={changePlace} onClose={() => setPlacing(false)} /> : null}
    </section>
  );
}
