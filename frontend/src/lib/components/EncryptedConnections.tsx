import { useEffect, useState, type FormEvent } from "react";
import QRCode from "qrcode";
import { goto } from "#lib/router";
import { backend } from "#lib/backend";
import { demo, draftFromContact, notify } from "#lib/demo";
import { sectionHref } from "#lib/navigation";
import Modal from "#lib/Modal";
import type { SavedContact } from "#lib/types";
import "./EncryptedConnections.css";

const connectionKind = "socialhub-peer";

export default function EncryptedConnections({ contact }: { contact?: SavedContact }) {
  const data = backend();
  const [open, setOpen] = useState(false);
  const [code, setCode] = useState("");
  const [qr, setQr] = useState("");
  const [paste, setPaste] = useState("");
  const [requestSent, setRequestSent] = useState(false);
  const [requests, setRequests] = useState<{ id: string; name: string }[]>([]);
  const [peer, setPeer] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const connections = data.connectionCodes;
  const chats = data.chats;
  const peers = demo.people.filter(({ id, connected }) => id.startsWith("acct:") && connected);
  const linked = contact?.accounts?.find(({ kind }) => kind === connectionKind)?.raw;
  const recipient = linked && peers.find(({ id }) => id === linked);

  useEffect(() => {
    if (!open || !connections) return;
    let active = true;
    let loading = false;
    async function refresh() {
      if (loading || document.visibilityState !== "visible") return;
      loading = true;
      try {
        const next = await connections!.requests();
        if (active) setRequests(next);
      } catch {
        // Explicit actions still report their errors. Retry temporary polling failures.
      } finally {
        loading = false;
      }
    }
    void refresh();
    const timer = setInterval(refresh, 2500);
    return () => { active = false; clearInterval(timer); };
  }, [connections, open]);

  if (!connections || !chats) return null;

  function show() {
    setCode("");
    setQr("");
    setPaste("");
    setRequestSent(false);
    setPeer("");
    setError("");
    setOpen(true);
  }

  async function run(action: () => Promise<void>) {
    setBusy(true);
    setError("");
    try {
      await action();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : String(cause));
    } finally {
      setBusy(false);
    }
  }

  async function openChat(id: string) {
    const chatId = await chats!.create(id);
    await goto(sectionHref("chats", { preservePanel: false, query: { panel: `chat:${chatId}` } }));
  }

  function linkContact(event: FormEvent) {
    event.preventDefault();
    if (!contact || !peers.some(({ id }) => id === peer)) return;
    void run(async () => {
      const draft = draftFromContact(contact);
      draft.accounts = [
        ...draft.accounts.filter(({ kind }) => kind !== connectionKind),
        { id: crypto.randomUUID(), platform: "text", kind: connectionKind, raw: peer, href: null,
          label: "SocialHub connection", via: "typed", addedAt: new Date().toISOString() },
      ];
      await data.contacts.save(draft, contact.id);
      await openChat(peer);
      setOpen(false);
    });
  }

  return <div className="encrypted-connections">
    <button type="button" className="button outline" onClick={recipient ? () => {
      void openChat(recipient.id).catch((cause: Error) => notify(cause.message));
    } : show}>{contact ? "Encrypted chat" : "Connect for encrypted chat"}</button>
    {open ? <Modal className="encrypted-connections-dialog" aria-label="Connect for encrypted chat" onClose={() => setOpen(false)}>
      <button type="button" className="button outline" onClick={() => setOpen(false)}>Close</button>
      <h2>Connect for encrypted chat</h2>
      <p>Exchange a code with the person you want to chat with. The person sharing the code then accepts the request.</p>
      <button type="button" className="button outline" disabled={busy} onClick={() => void run(async () => {
        const token = await connections.create();
        setCode(token);
        setQr(await QRCode.toDataURL(token));
      })}>Generate connection code</button>
      {code ? <div className="encrypted-code">
        {qr ? <img width="150" height="150" src={qr} alt="Connection QR code" /> : null}
        <label>My connection code<input readOnly value={code} onFocus={(event) => event.currentTarget.select()} /></label>
      </div> : null}
      <form onSubmit={(event) => {
        event.preventDefault();
        void run(async () => {
          await connections.scan(paste.trim());
          setPaste("");
          setRequestSent(true);
        });
      }}>
        <label>Their connection code<input autoComplete="off" required value={paste} onChange={(event) => setPaste(event.currentTarget.value)} /></label>
        <button className="button outline" disabled={busy || !paste.trim()}>Send connection request</button>
      </form>
      {requestSent ? <p role="status">Request sent. Ask the other person to accept it.</p> : null}
      {requests.map(({ id, name }) => <p key={id}>
        <button type="button" className="button outline" disabled={busy} onClick={() => void run(async () => {
          await connections.accept(id);
          setRequests(await connections.requests());
        })}>Accept request from {name}</button>
      </p>)}
      {contact && peers.length ? <form onSubmit={linkContact}>
        <label>Link this contact to a confirmed connection
          <select required value={peer} onChange={(event) => setPeer(event.currentTarget.value)}>
            <option value="">Choose a connection</option>
            {peers.map(({ id, name }) => <option key={id} value={id}>{name}</option>)}
          </select>
        </label>
        <button className="button primary" disabled={busy || !peer}>Link and open chat</button>
      </form> : null}
      {error ? <p role="alert">{error}</p> : null}
    </Modal> : null}
  </div>;
}
