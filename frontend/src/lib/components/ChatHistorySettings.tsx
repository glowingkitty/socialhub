/**
 * Settings → Backups (docs/specs/chat-history.md): messages live on your
 * devices; the server only passes them on. A backup file (recommended) or an opt-in cloud backup,
 * both sealed with a backup key that never leaves this device, restores and new-device transfers
 * approved here with a matching code. Browser storage is requested as persistent.
 * Apple counterpart: apple/SocialHub/Sources/Features/Settings/ChatHistorySettingsView.swift
 * (copy in HistoryCopy, apple/SocialHubKit/Sources/SocialHubKit/LiveHistory.swift).
 */
import { useEffect, useId, useState, type FormEvent } from "react";
import Modal from "#lib/Modal";
import { notify } from "#lib/demo";
import { formatBytes } from "#lib/chat-files";
import type { HistoryBackend, HistoryBackupStatus, HistoryTransferRequest } from "#lib/backend/types";
import { securityDay } from "./SecuritySettings";
import HistorySetup from "./HistorySetup";
import "./PrivacyDialogs.css";
import "./ChatHistorySettings.css";

export const HISTORY_COPY = {
  title: "Chat history",
  note: "Your messages are kept on your devices, encrypted. Our server only passes new messages on and doesn’t keep your history.",
  browserKept: "This browser keeps your history.",
  browserAsk: "This browser may clear your history if space runs low or the site isn’t used for a while.",
  browserKeep: "Keep history in this browser",
  browserNative: "For history that stays, use the app on your phone or computer, or keep a backup.",
  fileTitle: "Backup file",
  recommended: "Recommended",
  fileNote: "An encrypted file you keep, for example in Files or on a USB stick. It holds your messages, not photos or files.",
  fileNone: "No backup file yet.",
  fileLast: "Last backup file",
  fileMake: "Save a backup file",
  fileSavedQuestion: "Did you save the backup file?",
  fileSavedNote: "Keep it somewhere safe, apart from your backup key.",
  fileSavedYes: "I saved it",
  cloudTitle: "Cloud backup",
  cloudSwitch: "Keep an encrypted backup on our server",
  cloudNote: "Up to 100 MB of messages, encrypted with your backup key. We can’t read it, and without the key nobody can restore it.",
  cloudLast: "Last cloud backup",
  mediaSwitch: "Include photos and files",
  mediaNote: "Up to 1 GB in all. A browser keeps only photo previews, so photos and files are added from the app on your phone or computer.",
  mediaLine: (count: number, size: string) => `Photos and files: ${count} · ${size}`,
  cloudNow: "Back up now",
  cloudOffQuestion: "Turn off cloud backup?",
  cloudOffNote: "Your cloud backup is deleted. Messages on your devices and backup files you saved stay.",
  cloudOff: "Turn off and delete",
  keyTitle: "Your backup key",
  keyNote: "You need this key to restore a backup. Store it apart from the backup, for example in your password manager. It is shown once and never leaves this device.",
  keyConfirm: "Type the last 4 characters of the key",
  keyDone: "I saved my backup key",
  restoreTitle: "Restore",
  restoreFile: "Restore from a file",
  restoreCloud: "Restore the cloud backup",
  restoreKey: "Backup key",
  restoreRun: "Restore",
  restored: (n: number) => (n === 1 ? "Added 1 message." : `Added ${n} messages.`),
  devicesTitle: "New devices",
  devicesNote: "When you sign in on a new device, it can ask this device for your history. Approve only if the code matches the one on the new device.",
  devicesNone: "No new device is asking right now.",
  approve: "Send history",
  decline: "Decline",
  bringHere: "Bring history to this browser",
  lossNote: "If every device and backup is gone, earlier messages can’t be recovered. New messages still arrive.",
} as const;

const PLATFORM: Record<string, string> = { iphone: "iPhone", ipad: "iPad", mac: "Mac", watch: "Apple Watch", cli: "Terminal", tui: "Terminal" };
export const platformName = (platform: string) => PLATFORM[platform] ?? (platform.startsWith("web") ? "Browser" : "New device");

/** The caps as the owner set them (decimal: 100 MB, 1 GB), measured on stored ciphertext. */
export const capText = (bytes: number) => (bytes >= 1e9 ? `${+(bytes / 1e9).toFixed(1)} GB` : `${+(bytes / 1e6).toFixed(0)} MB`);

export function historyError(error: unknown): string {
  const text = String((error as Error)?.message ?? error);
  if (text.includes("unlock_failed") || text.includes("invalid_backup_key")) return "That backup key doesn’t open this backup.";
  if (text.includes("invalid_chat_backup") || text.includes("unsupported_chat_backup")) return "That file isn’t a SocialHub backup.";
  if (text.includes("history_quota_exceeded")) return "Your history is larger than the 100 MB cloud limit. Save a backup file instead.";
  if (text.includes("no_cloud_backup")) return "There is no cloud backup yet.";
  if (text.includes("backup_too_large") || text.includes("history_too_large")) return "Your history is too large to back up in one file.";
  if (text.includes("transfer_closed")) return "That request was already answered or expired.";
  if (text.includes("too_many_transfers")) return "Too many open requests. Wait a moment and try again.";
  return "That didn’t work. Check your connection and try again.";
}

const lastFour = (key: string) => key.slice(-4);

/** Shows a new backup key once, with copy and download, until the user typed its end. */
export function BackupKeySave({ keyText, onDone, onCancel }: { keyText: string; onDone: () => void; onCancel: () => void }) {
  const [typed, setTyped] = useState("");
  const id = useId();
  const ok = typed.trim() === lastFour(keyText);
  function download() {
    const blob = new Blob([`SocialHub backup key\n\n${keyText}\n\nKeep it apart from your backups.\n`], { type: "text/plain" });
    const url = URL.createObjectURL(blob);
    Object.assign(document.createElement("a"), { href: url, download: "SocialHub backup key.txt" }).click();
    setTimeout(() => URL.revokeObjectURL(url), 10_000);
  }
  return (
    <Modal className="privacy-dialog history-dialog" aria-labelledby={`${id}-title`} onClose={onCancel} data-component="ChatHistorySettings">
      <form noValidate onSubmit={(event) => { event.preventDefault(); if (ok) onDone(); }}>
        <h2 id={`${id}-title`}>{HISTORY_COPY.keyTitle}</h2>
        <p>{HISTORY_COPY.keyNote}</p>
        <p className="history-key" aria-label="Backup key"><code>{keyText}</code></p>
        <div className="history-actions">
          <button type="button" className="button outline" onClick={() => void navigator.clipboard?.writeText(keyText).then(() => notify("Copied."), () => {})}>Copy</button>
          <button type="button" className="button outline" onClick={download}>Download</button>
        </div>
        <label className="privacy-field" htmlFor={id}><span>{HISTORY_COPY.keyConfirm}</span>
          <input id={id} autoComplete="off" spellCheck={false} maxLength={4} value={typed} onChange={(e) => setTyped(e.currentTarget.value)} /></label>
        <div className="privacy-actions">
          <button type="button" className="button outline" onClick={onCancel}>Cancel</button>
          <button type="submit" className="button primary" disabled={!ok}>{HISTORY_COPY.keyDone}</button>
        </div>
      </form>
    </Modal>
  );
}

type Dialog =
  | { kind: "key"; key: string; then: "file" | "cloud" }
  | { kind: "file-saved" }
  | { kind: "cloud-off" }
  | { kind: "restore"; from: "file" | "cloud" }
  | { kind: "setup" };

export interface ChatHistorySettingsProps {
  history: HistoryBackend | undefined;
  /** `navigator.storage` in this browser (previews pass a stand-in). */
  storage?: Pick<StorageManager, "persisted" | "persist">;
}

export default function ChatHistorySettings({ history, storage = globalThis.navigator?.storage }: ChatHistorySettingsProps) {
  const [status, setStatus] = useState<HistoryBackupStatus | null>(null);
  const [requests, setRequests] = useState<HistoryTransferRequest[]>([]);
  const [persisted, setPersisted] = useState<boolean | null>(null);
  const [dialog, setDialog] = useState<Dialog | null>(null);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");
  useEffect(() => {
    if (!history) return;
    let alive = true;
    const load = () => {
      void history.status().then((s) => alive && setStatus(s), () => alive && setMessage(historyError("offline")));
      void history.transferRequests().then((r) => alive && setRequests(r), () => {});
    };
    load();
    // New devices asking for history show up while this page is open.
    const timer = setInterval(() => void history.transferRequests().then((r) => alive && setRequests(r), () => {}), 5000);
    void storage?.persisted?.().then((p) => alive && setPersisted(p), () => {});
    return () => { alive = false; clearInterval(timer); };
  }, [history, storage]);
  if (!history) {
    return (
      <section className="chat-history-settings" aria-labelledby="chat-history-title" data-component="ChatHistorySettings">
        <h3 id="chat-history-title">{HISTORY_COPY.title}</h3>
        <p className="note">Backups and transfers are for accounts.</p>
      </section>
    );
  }
  const api = history;
  async function run(step: () => Promise<void>) {
    setBusy(true);
    setMessage("");
    try {
      await step();
    } catch (error) {
      setMessage(historyError(error));
    } finally {
      setBusy(false);
    }
  }
  /** Needs a key first: a new one is shown once. */
  async function withKey(then: "file" | "cloud") {
    const { key, created } = await api.recoveryKey(true);
    if (created) setDialog({ kind: "key", key, then });
    else await (then === "file" ? saveFile() : backUpCloud());
  }
  async function saveFile() {
    const blob = await api.backupFile();
    const url = URL.createObjectURL(blob);
    const day = new Date().toISOString().slice(0, 10);
    Object.assign(document.createElement("a"), { href: url, download: `SocialHub chat backup ${day}.shbackup` }).click();
    setTimeout(() => URL.revokeObjectURL(url), 30_000);
    setDialog({ kind: "file-saved" });
  }
  async function backUpCloud(withMedia?: boolean) {
    setStatus(await api.cloudUpload(withMedia));
    notify("Cloud backup saved.");
  }
  async function keepInBrowser() {
    const granted = await storage?.persist?.().catch(() => false);
    setPersisted(!!granted);
    if (!granted) setMessage("This browser didn’t allow it. Keep a backup to be safe.");
  }
  async function answer(request: HistoryTransferRequest, approve: boolean) {
    await (approve ? api.approveTransfer(request.id) : api.declineTransfer(request.id));
    setRequests((list) => list.filter((r) => r.id !== request.id));
    notify(approve ? `History sent to the ${platformName(request.platform)}.` : "Request declined.");
  }
  return (
    <section className="chat-history-settings" aria-labelledby="chat-history-title" data-component="ChatHistorySettings">
      <h3 id="chat-history-title">{HISTORY_COPY.title}</h3>
      <p className="note">{HISTORY_COPY.note}</p>
      <div className="history-browser" data-persisted={persisted === true}>
        <p className="note" role="status">{persisted ? HISTORY_COPY.browserKept : HISTORY_COPY.browserAsk}</p>
        {persisted === false ? <button type="button" className="button outline" disabled={busy} onClick={() => void run(keepInBrowser)}>{HISTORY_COPY.browserKeep}</button> : null}
        <p className="note">{HISTORY_COPY.browserNative}</p>
      </div>

      <section aria-labelledby="history-file-title">
        <h4 id="history-file-title">{HISTORY_COPY.fileTitle} <span className="history-badge">{HISTORY_COPY.recommended}</span></h4>
        <p className="note">{HISTORY_COPY.fileNote}</p>
        <p className="history-line">{status?.localAt ? `${HISTORY_COPY.fileLast}: ${securityDay(new Date(status.localAt).toISOString())}` : HISTORY_COPY.fileNone}</p>
        <button type="button" className="button primary" disabled={busy || !status} onClick={() => void run(() => withKey("file"))}>{HISTORY_COPY.fileMake}</button>
      </section>

      <section aria-labelledby="history-cloud-title">
        <h4 id="history-cloud-title">{HISTORY_COPY.cloudTitle}</h4>
        <label className="toggle-row">
          <input type="checkbox" role="switch" checked={!!status?.cloudOn} disabled={busy || !status}
            onChange={(event) => event.currentTarget.checked ? void run(() => withKey("cloud")) : setDialog({ kind: "cloud-off" })} />
          <span>{HISTORY_COPY.cloudSwitch}</span>
        </label>
        <p className="note">{HISTORY_COPY.cloudNote}</p>
        <label className="toggle-row">
          <input type="checkbox" role="switch" checked={!!status?.withMedia} disabled={busy || !status?.cloudOn}
            onChange={(event) => { const on = event.currentTarget.checked; void run(() => backUpCloud(on)); }} />
          <span>{HISTORY_COPY.mediaSwitch}</span>
        </label>
        <p className="note">{HISTORY_COPY.mediaNote}</p>
        {status?.cloud ? (
          <>
            <p className="history-line">{HISTORY_COPY.cloudLast}: {securityDay(new Date(status.cloud.at).toISOString())} · {formatBytes(status.cloud.bytes)} of {capText(status.withMedia ? status.mediaLimit ?? status.limit : status.limit)}</p>
            {status.withMedia && status.cloud.media ? <p className="history-line">{HISTORY_COPY.mediaLine(status.cloud.media.count, formatBytes(status.cloud.media.bytes))}</p> : null}
            <button type="button" className="button outline" disabled={busy} onClick={() => void run(() => backUpCloud())}>{HISTORY_COPY.cloudNow}</button>
          </>
        ) : null}
      </section>

      <section aria-labelledby="history-restore-title">
        <h4 id="history-restore-title">{HISTORY_COPY.restoreTitle}</h4>
        <div className="history-actions">
          <button type="button" className="button outline" disabled={busy} onClick={() => setDialog({ kind: "restore", from: "file" })}>{HISTORY_COPY.restoreFile}</button>
          {status?.cloud ? <button type="button" className="button outline" disabled={busy} onClick={() => setDialog({ kind: "restore", from: "cloud" })}>{HISTORY_COPY.restoreCloud}</button> : null}
          <button type="button" className="button outline" disabled={busy} onClick={() => setDialog({ kind: "setup" })}>{HISTORY_COPY.bringHere}</button>
        </div>
      </section>

      <section aria-labelledby="history-devices-title">
        <h4 id="history-devices-title">{HISTORY_COPY.devicesTitle}</h4>
        <p className="note">{HISTORY_COPY.devicesNote}</p>
        {requests.length ? (
          <ul className="history-requests" aria-label="Devices asking for your history">
            {requests.map((request) => (
              <li key={request.id}>
                <div>
                  <span className="name">{platformName(request.platform)}</span>
                  <span className="meta">Code <strong className="history-code">{request.code}</strong></span>
                </div>
                <div className="history-actions">
                  <button type="button" className="button outline" disabled={busy} onClick={() => void run(() => answer(request, false))}>{HISTORY_COPY.decline}</button>
                  <button type="button" className="button primary" disabled={busy}
                    aria-label={`${HISTORY_COPY.approve} to the ${platformName(request.platform)}, code ${request.code}`}
                    onClick={() => void run(() => answer(request, true))}>{HISTORY_COPY.approve}</button>
                </div>
              </li>
            ))}
          </ul>
        ) : <p className="history-line">{HISTORY_COPY.devicesNone}</p>}
      </section>
      <p className="note">{HISTORY_COPY.lossNote}</p>
      <p className="status" role="status" aria-live="polite">{busy ? "Working…" : message}</p>

      {dialog?.kind === "key" ? (
        <BackupKeySave keyText={dialog.key} onCancel={() => setDialog(null)}
          onDone={() => { const then = dialog.then; setDialog(null); void run(then === "file" ? saveFile : () => backUpCloud()); }} />
      ) : null}
      {dialog?.kind === "file-saved" ? (
        <Modal className="privacy-dialog history-dialog" role="alertdialog" aria-labelledby="history-saved-title" onClose={() => setDialog(null)} data-component="ChatHistorySettings">
          <h2 id="history-saved-title">{HISTORY_COPY.fileSavedQuestion}</h2>
          <p>{HISTORY_COPY.fileSavedNote}</p>
          <div className="privacy-actions">
            <button type="button" className="button outline" onClick={() => setDialog(null)}>Not yet</button>
            <button type="button" className="button primary" autoFocus
              onClick={() => { setDialog(null); void run(async () => { setStatus(await api.backupSaved()); }); }}>{HISTORY_COPY.fileSavedYes}</button>
          </div>
        </Modal>
      ) : null}
      {dialog?.kind === "cloud-off" ? (
        <Modal className="privacy-dialog history-dialog" role="alertdialog" aria-labelledby="history-off-title" onClose={() => setDialog(null)} data-component="ChatHistorySettings">
          <h2 id="history-off-title">{HISTORY_COPY.cloudOffQuestion}</h2>
          <p>{HISTORY_COPY.cloudOffNote}</p>
          <div className="privacy-actions">
            <button type="button" className="button outline" autoFocus onClick={() => setDialog(null)}>Cancel</button>
            <button type="button" className="button danger" onClick={() => { setDialog(null); void run(async () => { setStatus(await api.cloudOff()); }); }}>{HISTORY_COPY.cloudOff}</button>
          </div>
        </Modal>
      ) : null}
      {dialog?.kind === "restore" ? (
        <RestoreDialog history={api} from={dialog.from} onClose={() => setDialog(null)} />
      ) : null}
      {dialog?.kind === "setup" ? <HistorySetup history={api} onClose={() => setDialog(null)} /> : null}
    </section>
  );
}

/** Restore from a backup file or the cloud backup with the user's backup key. */
export function RestoreDialog({ history, from, onClose }: { history: HistoryBackend; from: "file" | "cloud"; onClose: () => void }) {
  const [file, setFile] = useState<File | null>(null);
  const [key, setKey] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const id = useId();
  async function submit(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError("");
    try {
      const added = from === "file" ? await history.restoreFile(file!, key) : await history.restoreCloud(key);
      notify(HISTORY_COPY.restored(added));
      onClose();
    } catch (failure) {
      setError(historyError(failure));
    } finally {
      setBusy(false);
    }
  }
  return (
    <Modal className="privacy-dialog history-dialog" aria-labelledby={`${id}-title`} onClose={onClose} data-component="ChatHistorySettings">
      <form noValidate onSubmit={(event) => void submit(event)}>
        <h2 id={`${id}-title`}>{from === "file" ? HISTORY_COPY.restoreFile : HISTORY_COPY.restoreCloud}</h2>
        <p>Messages you already have stay as they are. Messages you deleted stay deleted.</p>
        {from === "file" ? (
          <label className="privacy-field" htmlFor={`${id}-file`}><span>Backup file</span>
            <input id={`${id}-file`} type="file" onChange={(e) => setFile(e.currentTarget.files?.[0] ?? null)} /></label>
        ) : null}
        <label className="privacy-field" htmlFor={`${id}-key`}><span>{HISTORY_COPY.restoreKey}</span>
          <input id={`${id}-key`} autoComplete="off" spellCheck={false} value={key} onChange={(e) => setKey(e.currentTarget.value)} /></label>
        <p className="privacy-error" role="alert">{error}</p>
        <div className="privacy-actions">
          <button type="button" className="button outline" onClick={onClose}>Cancel</button>
          <button type="submit" className="button primary" disabled={busy || key.trim().length < 20 || (from === "file" && !file)}>{busy ? "Restoring…" : HISTORY_COPY.restoreRun}</button>
        </div>
      </form>
    </Modal>
  );
}
