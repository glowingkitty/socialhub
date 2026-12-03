import { useEffect, useRef, useState } from "react";
import { backend } from "#lib/backend";
import { toCoreForm } from "#lib/backend/contact-map";
import { friendlyError } from "#lib/backend/errors";
import { connectionScan } from "#lib/connection-scan";
import { demo, draftFromContact } from "#lib/demo";
import { localProfile } from "#lib/local-profile";
import { reducedMotion } from "#lib/motion";
import { sectionHref } from "#lib/navigation";
import { privateRecordFor } from "#lib/private-messengers";
import { goto } from "#lib/router";
import { useStore } from "#lib/store";
import type { MeetingPlace, SavedContact } from "#lib/types";
import Modal from "#lib/Modal";
import PlacePicker from "./PlacePicker";
import "./ConnectionScanSheet.css";

type Scan = NonNullable<ReturnType<typeof backend>["connectionCodes"]>;
type Preview = Awaited<ReturnType<Scan["preview"]>>;

export default function ConnectionScanSheet() {
  useStore();
  const code = connectionScan.code;
  const [preview, setPreview] = useState<Preview | null>(null);
  const [contact, setContact] = useState<SavedContact | null>(null);
  const [chat, setChat] = useState("");
  const [saving, setSaving] = useState(false);
  const [place, setPlace] = useState<MeetingPlace | null>(null);
  const [error, setError] = useState("");
  const [closing, setClosing] = useState(false);
  const active = useRef<symbol | null>(null);

  function close() {
    active.current = null;
    connectionScan.code = null;
  }

  useEffect(() => {
    if (!code) {
      setPreview(null);
      setContact(null);
      setChat("");
      setPlace(null);
      setError("");
      setSaving(false);
      setClosing(false);
      return;
    }
    document.documentElement.dataset.connectionScan = "";
    const operation = Symbol();
    active.current = operation;
    const api = backend();
    const scan = api.connectionCodes;
    if (!scan || !api.chats) return;
    const chats = api.chats;
    void (async () => {
      try {
        await goto(sectionHref("chats", { preservePanel: false }));
        const scanned = await scan.preview(code);
        if (active.current !== operation) return;
        setPreview(scanned);
        const id = `acct:${scanned.peer.id}`;
        const existing = privateRecordFor(id, demo.contacts);
        // The contact is saved locally even if the scanner closes the consent sheet later.
        // Registration and redemption run after consent.
        const saved = existing ?? await scan.saveScannedContact(scanned.draft);
        if (active.current !== operation) return;
        setContact(saved);
        await scan.redeem(scanned.ticket, code.token, scanned.peer);
        if (active.current !== operation) return;
        const chatId = await chats.create(id);
        if (active.current !== operation) return;
        await goto(sectionHref("chats", { preservePanel: false, query: { panel: `chat:${chatId}` } }));
        if (active.current === operation) setChat(chatId);
      } catch (failure) {
        if (active.current !== operation) return;
        if ((failure as Error).message === "profile_required") {
          close();
          return;
        }
        setError(friendlyError(failure, "Couldn’t open this connection. Ask them for a fresh QR code and scan again."));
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
        const draft = { ...draftFromContact(contact), meetingPlace: place };
        await backend().contacts.save(draft, contact.id);
        const wire = toCoreForm(draft, contact).met;
        if (wire) await backend().connectionCodes?.sharePlace(preview.peer.id, wire);
      } catch (failure) {
        setError(friendlyError(failure, "Couldn’t share the place. Try again or skip to chat."));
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
    <div className="connection-chat-placeholder" aria-hidden="true">
      <strong>{preview.draft.name}</strong>
    </div>
  ) : null;
  return (
    <Modal className="local-profile-sheet connection-scan-sheet" aria-labelledby="connection-scan-title"
      animateOpening={false} onClose={chat ? () => void finish(false) : close}
      data-closing={closing || undefined} onAnimationEnd={(event) => {
        if (closing && event.currentTarget === event.target) close();
      }}>
      <div className="local-profile-form">
        <h2 id="connection-scan-title">{chat ? "Where did you meet?" : preview ? `Connect with ${preview.draft.name}` : "Opening connection"}</h2>
        {chat ? <>
          <PlacePicker value={place} onChange={setPlace} autoLocate previousPlaces={demo.contacts.flatMap(({ meetingPlace }) => meetingPlace ? [meetingPlace] : [])} />
          {error ? <p role="alert" className="local-profile-error">{error}</p> : null}
          <div className="local-profile-actions">
            <button type="button" className="button outline" disabled={saving} onClick={() => void finish(false)}>Skip</button>
            <button type="button" className="button primary" disabled={!place || saving} onClick={() => void finish(true)}>{saving ? "Sharing…" : "Save and share"}</button>
          </div>
        </> : error ? <>
          <p role="alert" className="local-profile-error">{error}</p>
          <button type="button" className="button outline" onClick={close}>Close</button>
        </> : <p role="status" className="local-profile-note">Preparing your chat…</p>}
      </div>
    </Modal>
  );
}
