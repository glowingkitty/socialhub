/**
 * Settings → Backups (docs/specs/chat-history.md): messages live on your
 * devices; the server only passes them on. A backup file (recommended) or an opt-in cloud backup,
 * both sealed with a backup key that never leaves this device, restores and new-device transfers
 * approved here with a matching code. Browser storage is requested as persistent.
 * Apple counterpart: apple/SocialHub/Sources/Features/Settings/ChatHistorySettingsView.swift
 * (copy in HistoryCopy, apple/SocialHubKit/Sources/SocialHubKit/LiveHistory.swift).
 */
import { t } from "#lib/i18n";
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
  get title() { return t("history.title"); },
  get note() { return t("history.note"); },
  get browserKept() { return t("history.browserKept"); },
  get browserAsk() { return t("history.browserAsk"); },
  get browserKeep() { return t("history.browserKeep"); },
  get browserNative() { return t("history.browserNative"); },
  get fileTitle() { return t("history.fileTitle"); },
  get recommended() { return t("history.recommended"); },
  get fileNote() { return t("history.fileNote"); },
  get fileNone() { return t("history.fileNone"); },
  get fileLast() { return t("history.fileLast"); },
  get fileMake() { return t("history.fileMake"); },
  get fileSavedQuestion() { return t("history.fileSavedQuestion"); },
  get fileSavedNote() { return t("history.fileSavedNote"); },
  get fileSavedYes() { return t("history.fileSavedYes"); },
  get cloudTitle() { return t("history.cloudTitle"); },
  get cloudSwitch() { return t("history.cloudSwitch"); },
  get cloudNote() { return t("history.cloudNote"); },
  get cloudLast() { return t("history.cloudLast"); },
  get mediaSwitch() { return t("history.mediaSwitch"); },
  get mediaNote() { return t("history.mediaNoteBrowser"); },
  mediaLine: (count: number, size: string) => t("history.mediaLine", { count, size }),
  get cloudNow() { return t("history.cloudNow"); },
  get cloudOffQuestion() { return t("history.cloudOffQuestion"); },
  get cloudOffNote() { return t("history.cloudOffNote"); },
  get cloudOff() { return t("history.cloudOff"); },
  get keyTitle() { return t("history.keyTitle"); },
  get keyNote() { return t("history.keyNote"); },
  get keyConfirm() { return t("history.keyConfirm"); },
  get keyDone() { return t("history.keyDone"); },
  get restoreTitle() { return t("history.restoreTitle"); },
  get restoreFile() { return t("history.restoreFile"); },
  get restoreCloud() { return t("history.restoreCloud"); },
  get restoreKey() { return t("history.restoreKey"); },
  get restoreRun() { return t("history.restoreRun"); },
  restored: (n: number) => t("history.restored", { count: n }),
  get devicesTitle() { return t("history.devicesTitle"); },
  get devicesNote() { return t("history.devicesNote"); },
  get devicesNone() { return t("history.devicesNone"); },
  get approve() { return t("history.approve"); },
  get decline() { return t("history.decline"); },
  get bringHere() { return t("history.bringHereBrowser"); },
  get lossNote() { return t("history.lossNote"); },
} as const;

const PLATFORM: Record<string, string> = { iphone: "iPhone", ipad: "iPad", mac: "Mac", watch: "Apple Watch", cli: "Terminal", tui: "Terminal" };
export const platformName = (platform: string) => PLATFORM[platform] ?? (platform.startsWith("web") ? "Browser" : t("history.newDevice"));

/** The caps as the owner set them (decimal: 100 MB, 1 GB), measured on stored ciphertext. */
export const capText = (bytes: number) => (bytes >= 1e9 ? `${+(bytes / 1e9).toFixed(1)} GB` : `${+(bytes / 1e6).toFixed(0)} MB`);

export function historyError(error: unknown): string {
  const text = String((error as Error)?.message ?? error);
  if (text.includes("unlock_failed") || text.includes("invalid_backup_key")) return t("history.badKey");
  if (text.includes("invalid_chat_backup") || text.includes("unsupported_chat_backup")) return t("history.badFile");
  if (text.includes("history_quota_exceeded")) return t("history.cloudLimit");
  if (text.includes("no_cloud_backup")) return t("history.noCloud");
  if (text.includes("backup_too_large") || text.includes("history_too_large")) return t("history.tooLarge");
  if (text.includes("transfer_closed")) return t("history.transferClosed");
  if (text.includes("too_many_transfers")) return t("history.tooMany");
  return t("history.failed");
}

const lastFour = (key: string) => key.slice(-4);

/** Shows a new backup key once, with copy and download, until the user typed its end. */
export function BackupKeySave({ keyText, onDone, onCancel }: { keyText: string; onDone: () => void; onCancel: () => void }) {
  const [typed, setTyped] = useState("");
  const id = useId();
  const ok = typed.trim() === lastFour(keyText);
  function download() {
    const blob = new Blob([t("history.exportedKey", { key: keyText })], { type: "text/plain" });
    const url = URL.createObjectURL(blob);
    Object.assign(document.createElement("a"), { href: url, download: "SocialHub backup key.txt" }).click();
    setTimeout(() => URL.revokeObjectURL(url), 10_000);
  }
  return (
    <Modal className="privacy-dialog history-dialog" aria-labelledby={`${id}-title`} onClose={onCancel} data-component="ChatHistorySettings">
      <form noValidate onSubmit={(event) => { event.preventDefault(); if (ok) onDone(); }}>
        <h2 id={`${id}-title`}>{HISTORY_COPY.keyTitle}</h2>
        <p>{HISTORY_COPY.keyNote}</p>
        <p className="history-key" aria-label={t("history.restoreKey")}><code>{keyText}</code></p>
        <div className="history-actions">
          <button type="button" className="button outline" onClick={() => void navigator.clipboard?.writeText(keyText).then(() => notify(t("history.copied")), () => {})}>{t("common.copy")}</button>
          <button type="button" className="button outline" onClick={download}>{t("chats.downloadButton")}</button>
        </div>
        <label className="privacy-field" htmlFor={id}><span>{HISTORY_COPY.keyConfirm}</span>
          <input id={id} autoComplete="off" spellCheck={false} maxLength={4} value={typed} onChange={(e) => setTyped(e.currentTarget.value)} /></label>
        <div className="privacy-actions">
          <button type="button" className="button outline" onClick={onCancel}>{t("common.cancel")}</button>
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
        <p className="note">{t("history.guestNote")}</p>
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
    notify(t("history.cloudSaved"));
  }
  async function keepInBrowser() {
    const granted = await storage?.persist?.().catch(() => false);
    setPersisted(!!granted);
    if (!granted) setMessage(t("history.storageDenied"));
  }
  async function answer(request: HistoryTransferRequest, approve: boolean) {
    await (approve ? api.approveTransfer(request.id) : api.declineTransfer(request.id));
    setRequests((list) => list.filter((r) => r.id !== request.id));
    notify(approve ? t("history.sent", { platform: platformName(request.platform) }) : t("history.declined"));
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
        <p className="history-line">{status?.localAt ? t("history.fileLine", { when: securityDay(new Date(status.localAt).toISOString()) }) : HISTORY_COPY.fileNone}</p>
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
            <p className="history-line">{t("history.cloudLine", { when: securityDay(new Date(status.cloud.at).toISOString()), used: formatBytes(status.cloud.bytes), total: capText(status.withMedia ? status.mediaLimit ?? status.limit : status.limit) })}</p>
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
          <ul className="history-requests" aria-label={t("history.devicesList")}>
            {requests.map((request) => (
              <li key={request.id}>
                <div>
                  <span className="name">{platformName(request.platform)}</span>
                  <span className="meta">{t("history.codeLabel")} <strong className="history-code">{request.code}</strong></span>
                </div>
                <div className="history-actions">
                  <button type="button" className="button outline" disabled={busy} onClick={() => void run(() => answer(request, false))}>{HISTORY_COPY.decline}</button>
                  <button type="button" className="button primary" disabled={busy}
                    aria-label={t("history.approveLabel", { platform: platformName(request.platform), code: request.code })}
                    onClick={() => void run(() => answer(request, true))}>{HISTORY_COPY.approve}</button>
                </div>
              </li>
            ))}
          </ul>
        ) : <p className="history-line">{HISTORY_COPY.devicesNone}</p>}
      </section>
      <p className="note">{HISTORY_COPY.lossNote}</p>
      <p className="status" role="status" aria-live="polite">{busy ? t("history.working") : message}</p>

      {dialog?.kind === "key" ? (
        <BackupKeySave keyText={dialog.key} onCancel={() => setDialog(null)}
          onDone={() => { const then = dialog.then; setDialog(null); void run(then === "file" ? saveFile : () => backUpCloud()); }} />
      ) : null}
      {dialog?.kind === "file-saved" ? (
        <Modal className="privacy-dialog history-dialog" role="alertdialog" aria-labelledby="history-saved-title" onClose={() => setDialog(null)} data-component="ChatHistorySettings">
          <h2 id="history-saved-title">{HISTORY_COPY.fileSavedQuestion}</h2>
          <p>{HISTORY_COPY.fileSavedNote}</p>
          <div className="privacy-actions">
            <button type="button" className="button outline" onClick={() => setDialog(null)}>{t("history.notYet")}</button>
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
            <button type="button" className="button outline" autoFocus onClick={() => setDialog(null)}>{t("common.cancel")}</button>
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
        <p>{t("history.restoreNote")}</p>
        {from === "file" ? (
          <label className="privacy-field" htmlFor={`${id}-file`}><span>{t("history.fileTitle")}</span>
            <input id={`${id}-file`} type="file" onChange={(e) => setFile(e.currentTarget.files?.[0] ?? null)} /></label>
        ) : null}
        <label className="privacy-field" htmlFor={`${id}-key`}><span>{HISTORY_COPY.restoreKey}</span>
          <input id={`${id}-key`} autoComplete="off" spellCheck={false} value={key} onChange={(e) => setKey(e.currentTarget.value)} /></label>
        <p className="privacy-error" role="alert">{error}</p>
        <div className="privacy-actions">
          <button type="button" className="button outline" onClick={onClose}>{t("common.cancel")}</button>
          <button type="submit" className="button primary" disabled={busy || key.trim().length < 20 || (from === "file" && !file)}>{busy ? t("history.restoring") : HISTORY_COPY.restoreRun}</button>
        </div>
      </form>
    </Modal>
  );
}
