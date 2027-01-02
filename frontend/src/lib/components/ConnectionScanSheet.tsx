import { useEffect, useRef, useState } from "react";
import { backend } from "#lib/backend";
import { toCoreForm } from "#lib/backend/contact-map";
import { friendlyError } from "#lib/backend/errors";
import { releaseClaim } from "#lib/connect-claim";
import { connectionScan } from "#lib/connection-scan";
import { demo, draftFromContact, saveDemo } from "#lib/demo";
import { hasLocalProfile, localProfile } from "#lib/local-profile";
import { rememberScan } from "#lib/scan-chats";
import { useGuestAccount } from "#lib/backend/guest";
import { reducedMotion } from "#lib/motion";
import { sectionHref } from "#lib/navigation";
import { goto } from "#lib/router";
import { useStore } from "#lib/store";
import type { MeetingPlace, SavedContact } from "#lib/types";
import Modal from "#lib/Modal";
import PlacePicker from "./PlacePicker";
import PlaceSheet from "./PlaceSheet";
import { REFINED } from "#lib/refined";
import { linkMeetingPlace } from "#lib/met-default";
import { samePlaceAs } from "#lib/met-place";
import { resolveMetDefault } from "#lib/met-context";
import { lockdownState } from "#lib/lockdown";
import "./ConnectionScanSheet.css";
import { t } from "#lib/i18n";

type Scan = NonNullable<ReturnType<typeof backend>["connectionCodes"]>;
type Preview = Awaited<ReturnType<Scan["preview"]>>;

export default function ConnectionScanSheet() {
  useStore();
  const code = connectionScan.code;
  const [preview, setPreview] = useState<Preview | null>(null);
  const [contact, setContact] = useState<SavedContact | null>(null);
  const [connected, setConnected] = useState(false);
  const [saving, setSaving] = useState(false);
  const [place, setPlace] = useState<MeetingPlace | null>(null);
  /** The person chose the place here themselves. */
  const [chosen, setChosen] = useState(false);
  const [error, setError] = useState("");
  const [closing, setClosing] = useState(false);
  const active = useRef<symbol | null>(null);
  /** Without an account (read when the code has been opened, not when it was scanned). */
  const guest = useRef(false);
  guest.current = !!useGuestAccount();
  // The QR photo from the preview, shown while the connection is made (progressive, Marco 6 Dec 2026).
  const [photoUrl, setPhotoUrl] = useState("");
  useEffect(() => {
    const photo = preview?.draft.photo;
    if (!photo) {
      setPhotoUrl("");
      return;
    }
    const url = URL.createObjectURL(photo);
    setPhotoUrl(url);
    return () => URL.revokeObjectURL(url);
  }, [preview]);

  function close() {
    active.current = null;
    releaseClaim();
    connectionScan.code = null;
  }

  useEffect(() => {
    if (!code) {
      setPreview(null);
      setContact(null);
      setConnected(false);
      setPlace(null);
      setChosen(false);
      setError("");
      setSaving(false);
      setClosing(false);
      return;
    }
    document.documentElement.dataset.connectionScan = "";
    const operation = Symbol();
    active.current = operation;
    const scan = backend().connectionCodes;
    if (!scan) return;
    // Where you most likely met (docs/specs/met-default.md), worked out on this device while the
    // connection is made; never holds the sheet up for more than a moment.
    // Lockdown (docs/specs/lockdown.md LD-5): no automatic place or time and no question.
    const noMetPrompt = lockdownState.on;
    const defaultPlace = noMetPrompt ? Promise.resolve(null) : Promise.race([
      resolveMetDefault(code.met, code.picked).catch(() => null),
      new Promise<null>((resolve) => setTimeout(() => resolve(null), 1500)),
    ]);
    void (async () => {
      let kept: SavedContact | undefined;
      try {
        await goto(sectionHref("people", { preservePanel: false }));
        const scanned = await scan.preview(code);
        if (active.current !== operation) return;
        setPreview(scanned);
        const id = `acct:${scanned.peer.id}`;
        // The contact is saved locally even if the scanner closes the consent sheet later.
        // Registration and redemption run after consent.
        const saved = await scan.saveScannedContact(scanned.draft, scanned.hasSharedProfile);
        kept = saved;
        if (active.current !== operation) return;
        setContact(saved);
        if (guest.current && !hasLocalProfile()) {
          // Nobody is asked anything yet: the profile opens, and the first message introduces them
          // and connects (owner, 1 Jan 2027). The ticket stays with this tab, also over a reload.
          rememberScan(scanned, code.token);
          await goto(sectionHref("people", { preservePanel: false, query: { panel: `contact:${saved.id}` } }));
          connectionScan.code = null;
          const met = await defaultPlace;
          if (met && !saved.meetingPlace) await backend().contacts.save({ ...draftFromContact(saved), meetingPlace: { ...linkMeetingPlace(met.place, demo.spaces), date: new Date().toISOString() } }, saved.id).catch(() => {});
          return;
        }
        await scan.redeem(scanned.ticket, code.token, scanned.peer);
        releaseClaim();
        if (active.current !== operation) return;
        demo.profileTabs[id] = "About me"; // i18n-ignore: tab id
        saveDemo();
        await goto(sectionHref("people", { preservePanel: false, query: { panel: `profile:${id}` } }));
        const found = await defaultPlace;
        if (active.current === operation) {
          if (noMetPrompt) return close();
          if (found) setPlace((current) => current ?? found.place);
          setConnected(true);
        }
      } catch (failure) {
        if (active.current !== operation) return;
        if ((failure as Error).message === "profile_required") {
          // No name given: who they scanned is saved already, so show them instead of an empty page.
          if (kept) await goto(sectionHref("people", { preservePanel: false, query: { panel: `contact:${kept.id}` } }));
          close();
          return;
        }
        releaseClaim();
        setError(friendlyError(failure, t("addContact.connectionOpenFailed")));
      }
    })();
    return () => {
      delete document.documentElement.dataset.connectionScan;
      if (active.current === operation) active.current = null;
    };
  }, [code]);

  /** Where you met, privately in your record and to the person you just met; nothing without the tap. */
  async function savePlace(place: MeetingPlace) {
    if (!preview || !contact) return;
    const draft = { ...draftFromContact(contact), meetingPlace: { ...linkMeetingPlace(place, demo.spaces), date: contact.meetingPlace?.date ?? new Date().toISOString() } };
    await backend().contacts.save(draft, contact.id);
    const wire = toCoreForm(draft, contact).met;
    if (wire) await backend().connectionCodes?.sharePlace(preview.peer.id, wire);
  }

  // The place they chose arrives end to end encrypted, right after connecting.
  const theirs = code?.picked && preview ? demo.people.find(({ id }) => id === `acct:${preview.peer.id}`)?.meetingPlace : undefined;
  useEffect(() => { if (connected && theirs) setPlace((current) => current ?? theirs); }, [connected, theirs]);

  async function finish(share: boolean) {
    if (saving || closing) return;
    // Their own place stays as they sent it.
    if (share && place && preview && contact && (chosen || !theirs)) {
      setSaving(true);
      setError("");
      try {
        await savePlace(place);
      } catch (failure) {
        setError(friendlyError(failure, t("addContact.sharePlaceFailed")));
        return;
      } finally {
        setSaving(false);
      }
    }
    if (reducedMotion()) close();
    else setClosing(true);
  }

  if (!code) return null;
  // The consent sheet already owns focus and its own backdrop while the guest enters a name.
  if (localProfile.prompt) return preview ? (
    <div className="connection-profile-placeholder" aria-hidden="true">
      <strong>{preview.draft.name}</strong>
    </div>
  ) : null;
  if (REFINED && connected) return <PlaceSheet heading={t("addContact.whereDidYouMeet")} ask value={place} purpose="met" locate={code.picked ? "never" : "granted"}
    action={{ icon: "check", label: t("addContact.saveAndShare") }} skip={t("addContact.skip")} failed={t("addContact.sharePlaceFailed")}
    onDone={async (next) => { if (!theirs || !samePlaceAs(theirs, next)) await savePlace(next); close(); }} onClose={close} />;
  return (
    <Modal className="local-profile-sheet connection-scan-sheet" aria-labelledby="connection-scan-title"
      animateOpening={false} onClose={connected ? () => void finish(false) : close}
      data-closing={closing || undefined} onAnimationEnd={(event) => {
        if (closing && event.currentTarget === event.target) close();
      }}>
      <div className="local-profile-form">
        <h2 id="connection-scan-title">{connected ? t("addContact.whereDidYouMeet") : preview ? t("addContact.connectWith", { name: preview.draft.name }) : t("addContact.openingConnection")}</h2>
        {connected ? <>
          <PlacePicker value={place} onChange={(next) => { setChosen(true); setPlace(next); }} autoLocate={!code.picked} socialhub={{ events: demo.events, spaces: demo.spaces }} previousPlaces={demo.contacts.flatMap(({ meetingPlace }) => meetingPlace ? [meetingPlace] : [])} />
          {error ? <p role="alert" className="local-profile-error">{error}</p> : null}
          <div className="local-profile-actions">
            <button type="button" className="button outline" disabled={saving} onClick={() => void finish(false)}>{t("addContact.skip")}</button>
            <button type="button" className="button primary" disabled={!place || saving} onClick={() => void finish(true)}>{saving ? t("addContact.sharing") : t("addContact.saveAndShare")}</button>
          </div>
        </> : error ? <>
          <p role="alert" className="local-profile-error">{error}</p>
          <button type="button" className="button outline" onClick={close}>{t("common.close")}</button>
        </> : preview ? (
          // Progressive: who you scanned shows as soon as their QR profile opens (one round
          // trip); saving the contact and connecting run behind it.
          <div className="connection-scan-person" data-testid="connection-scan-person">
            {photoUrl ? <img src={photoUrl} alt="" /> : <span className="initial" aria-hidden="true">{preview.draft.name.slice(0, 1).toUpperCase()}</span>}
            <div>
              <strong>{preview.draft.name}</strong>
              <p role="status" className="local-profile-note">{t("addContact.connecting")}</p>
            </div>
          </div>
        ) : <p role="status" className="local-profile-note">{t("addContact.openingProfile")}</p>}
      </div>
    </Modal>
  );
}
