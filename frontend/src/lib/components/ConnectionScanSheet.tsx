import { useEffect, useRef, useState } from "react";
import { backend } from "#lib/backend";
import { toCoreForm } from "#lib/backend/contact-map";
import { friendlyError } from "#lib/backend/errors";
import { connectionScan } from "#lib/connection-scan";
import { demo, draftFromContact, saveDemo } from "#lib/demo";
import { localProfile } from "#lib/local-profile";
import { reducedMotion } from "#lib/motion";
import { sectionHref } from "#lib/navigation";
import { goto } from "#lib/router";
import { useStore } from "#lib/store";
import type { MeetingPlace, SavedContact } from "#lib/types";
import Modal from "#lib/Modal";
import PlacePicker from "./PlacePicker";
import { linkMeetingPlace } from "#lib/met-default";
import { resolveMetDefault } from "#lib/met-context";
import "./ConnectionScanSheet.css";
import { t } from "#lib/i18n";

type Scan = NonNullable<ReturnType<typeof backend>["connectionCodes"]>;
type Preview = Awaited<ReturnType<Scan["preview"]>>;

/** Waits before asking again about a code the server doesn't know yet: two more requests, 4.5 s. */
const UNKNOWN_CODE_WAITS_MS = [1_500, 3_000];

/**
 * A new person's code shows at once, while their device still registers its key with the server
 * (docs/specs/offline-qr.md): someone scanning in that moment is told the code is unknown. It
 * counts as soon as the key is there, so ask again briefly before giving up. The first answer
 * stays the message: a code that grows too old meanwhile must not blame someone's clock.
 */
async function openScanned(scan: Scan, code: Parameters<Scan["preview"]>[0], wanted: () => boolean): Promise<Preview> {
  try {
    return await scan.preview(code);
  } catch (unknown) {
    if ((unknown as Error).message !== "404: unavailable") throw unknown;
    for (const wait of UNKNOWN_CODE_WAITS_MS) {
      await new Promise((resolve) => setTimeout(resolve, wait));
      if (!wanted()) break;
      const opened = await scan.preview(code).catch(() => null);
      if (opened) return opened;
    }
    throw unknown;
  }
}

export default function ConnectionScanSheet() {
  useStore();
  const code = connectionScan.code;
  const [preview, setPreview] = useState<Preview | null>(null);
  const [contact, setContact] = useState<SavedContact | null>(null);
  const [connected, setConnected] = useState(false);
  const [saving, setSaving] = useState(false);
  const [place, setPlace] = useState<MeetingPlace | null>(null);
  const [error, setError] = useState("");
  const [closing, setClosing] = useState(false);
  const active = useRef<symbol | null>(null);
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
    connectionScan.code = null;
  }

  useEffect(() => {
    if (!code) {
      setPreview(null);
      setContact(null);
      setConnected(false);
      setPlace(null);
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
    const defaultPlace = Promise.race([
      resolveMetDefault(code.met).catch(() => null),
      new Promise<null>((resolve) => setTimeout(() => resolve(null), 1500)),
    ]);
    // A clear "connecting" state and a tap at once (Marco, 23 Dec: within 0.3 s of the scan).
    navigator.vibrate?.(10);
    // The scanned contact is always kept, also when connecting fails or the name sheet closes.
    let kept: Promise<SavedContact | null> | null = null;
    const keep = (scanned: Preview) => (kept ??= scan.saveScannedContact(scanned.draft, scanned.hasSharedProfile).then((saved) => {
      if (active.current === operation) setContact(saved);
      return saved;
    }, () => null));
    let scanned: Preview | null = null;
    void (async () => {
      try {
        await goto(sectionHref("people", { preservePanel: false }));
        scanned = await openScanned(scan, code, () => active.current === operation);
        if (active.current !== operation) return;
        setPreview(scanned);
        const id = `acct:${scanned.peer.id}`;
        // Speed (decision B): the redeem's answer opens About me with the code's one-time key;
        // everything else runs after the profile shows.
        await scan.redeem(scanned.ticket, code.token, scanned.peer, code.once);
        if (active.current !== operation) return;
        demo.profileTabs[id] = "About me"; // i18n-ignore: tab id
        saveDemo();
        await goto(sectionHref("people", { preservePanel: false, query: { panel: `profile:${id}` } }));
        await keep(scanned);
        await scan.afterRedeem?.(scanned.peer).catch(() => {});
        const found = await defaultPlace;
        if (active.current === operation) {
          if (found) setPlace((current) => current ?? found.place);
          setConnected(true);
        }
      } catch (failure) {
        if (scanned) void keep(scanned);
        if (active.current !== operation) return;
        if ((failure as Error).message === "profile_required") {
          close();
          return;
        }
        setError(friendlyError(failure, t("addContact.connectionOpenFailed")));
      }
    })();
    return () => {
      delete document.documentElement.dataset.connectionScan;
      if (active.current === operation) active.current = null;
    };
  }, [code]);

  async function finish(share: boolean) {
    if (saving || closing) return;
    if (share && place && preview && contact) {
      setSaving(true);
      setError("");
      try {
        const draft = { ...draftFromContact(contact), meetingPlace: { ...linkMeetingPlace(place, demo.spaces), date: contact.meetingPlace?.date ?? new Date().toISOString() } };
        await backend().contacts.save(draft, contact.id);
        const wire = toCoreForm(draft, contact).met;
        if (wire) await backend().connectionCodes?.sharePlace(preview.peer.id, wire);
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
  return (
    <Modal className="local-profile-sheet connection-scan-sheet" aria-labelledby="connection-scan-title"
      animateOpening={false} onClose={connected ? () => void finish(false) : close}
      data-closing={closing || undefined} onAnimationEnd={(event) => {
        if (closing && event.currentTarget === event.target) close();
      }}>
      <div className="local-profile-form">
        <h2 id="connection-scan-title">{connected ? t("addContact.whereDidYouMeet") : preview ? t("addContact.connectWith", { name: preview.draft.name }) : t("addContact.openingConnection")}</h2>
        {connected ? <>
          <PlacePicker value={place} onChange={setPlace} autoLocate socialhub={{ events: demo.events, spaces: demo.spaces }} previousPlaces={demo.contacts.flatMap(({ meetingPlace }) => meetingPlace ? [meetingPlace] : [])} />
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
        ) : <p role="status" className="local-profile-note">{t("addContact.connecting")}</p>}
      </div>
    </Modal>
  );
}
