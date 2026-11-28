/**
 * "Export my data" and "Delete account" from the settings menu (docs/specs/privacy.md), for
 * guests and accounts. The export is built on this device; deletion explains what happens,
 * offers the export first, re-authenticates accounts and then wipes this device.
 * Apple counterpart: apple/SocialHub/Sources/Features/Privacy/PrivacySheets.swift.
 */
import { useEffect, useState, type FormEvent } from "react";
import Modal from "#lib/Modal";
import type { DeleteOptions, PrivacyBackend } from "#lib/backend/types";
import { buildExport, type ExportProgress } from "#lib/privacy/export";
import { wipeDevice } from "#lib/privacy/device-data";
import "./PrivacyDialogs.css";

export interface PrivacyDialogProps {
  /** Present with a server identity (account or online guest). */
  backend?: PrivacyBackend;
  onClose: () => void;
}

function save(blob: Blob, name: string) {
  const href = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = href;
  link.download = name;
  document.body.append(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(href), 10_000);
}

function friendly(error: unknown): string {
  const text = String((error as Error)?.message ?? error);
  if (text.includes("export_rate_limited") || text.includes("429")) return "You exported your data a moment ago. Please try again in a few minutes.";
  if (text.includes("invalid_verification")) return "That code is wrong or expired. Request a new one.";
  if (text.includes("invalid_authenticator_code")) return "That authenticator code is wrong. Try the next one.";
  if (text.includes("passkey_cancelled")) return "Passkey check cancelled.";
  if (text.includes("too_many_attempts")) return "Too many attempts. Please wait and try again.";
  if (text.includes("reauthentication_required")) return "Confirm it’s you first.";
  return "Something went wrong. Nothing was deleted. Please try again.";
}

/** The export with a progress bar; `auto` starts it at once (the "export first" path). */
export function ExportDialog({ backend, onClose, auto = false }: PrivacyDialogProps & { auto?: boolean }) {
  const [progress, setProgress] = useState<ExportProgress | null>(null);
  const [error, setError] = useState("");
  const [done, setDone] = useState<{ name: string; size: number } | null>(null);
  const server = backend?.hasServerIdentity() ? backend.server : undefined;
  async function run() {
    setError("");
    setDone(null);
    setProgress({ phase: "device", fraction: 0, label: "Starting" });
    try {
      const { blob, name } = await buildExport({ server, onProgress: setProgress });
      save(blob, name);
      setDone({ name, size: blob.size });
    } catch (failure) {
      setError(friendly(failure));
      setProgress(null);
    }
  }
  useEffect(() => {
    if (auto) void run();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  const busy = !!progress && !done && !error;
  return (
    <Modal className="privacy-dialog" aria-label="Export my data" onClose={busy ? undefined : onClose} data-component="ExportDialog">
      <h2>Export my data</h2>
      <p>
        One ZIP file with {server ? "everything on this device and everything our server holds for your account, decrypted on this device" : "everything SocialHub keeps on this device"}:
        your profile, consent record, contacts and notes, where you met, chats, posts and their photos and videos, and settings.
      </p>
      <p className="privacy-small">It contains <code>export.json</code> (machine-readable), the original media files and <code>index.html</code> to read it in any browser.</p>
      {progress ? (
        <div className="privacy-progress" role="status" aria-live="polite">
          <progress max={1} value={progress.fraction} aria-label="Export progress" />
          <span>{done ? `Saved ${done.name} (${Math.max(1, Math.round(done.size / 1024))} KB)` : progress.label}</span>
        </div>
      ) : null}
      {error ? <p className="privacy-error" role="alert">{error}</p> : null}
      <div className="privacy-actions">
        <button type="button" className="button outline" onClick={onClose} disabled={busy}>{done ? "Done" : "Cancel"}</button>
        {!done ? <button type="button" className="button primary" onClick={() => void run()} disabled={busy}>{busy ? "Exporting…" : "Export"}</button> : null}
      </div>
    </Modal>
  );
}

type Step = "explain" | "verify" | "working" | "done";

export function DeleteAccountDialog({ backend, onClose, onExport, onDeleted }: PrivacyDialogProps & { onExport: () => void; onDeleted?: () => void }) {
  const online = !!backend?.hasServerIdentity();
  const [options, setOptions] = useState<DeleteOptions | null>(online ? null : { kind: "guest", methods: ["confirm"] });
  const [step, setStep] = useState<Step>("explain");
  const [method, setMethod] = useState<"passkey" | "authenticator" | "email">("passkey");
  const [code, setCode] = useState("");
  const [verification, setVerification] = useState("");
  const [typed, setTyped] = useState("");
  const [error, setError] = useState("");
  useEffect(() => {
    if (!online) return;
    backend!.deleteOptions().then((next) => {
      setOptions(next);
      const first = next.methods.find((m) => m !== "confirm");
      if (first) setMethod(first as typeof method);
    }, (failure) => setError(friendly(failure)));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  const account = options?.kind === "account";
  async function finish(reauth: Parameters<PrivacyBackend["deleteAccount"]>[0]) {
    setError("");
    setStep("working");
    try {
      // Real build: deletes the server identity (if any) and stops the core; demo: nothing to do.
      if (backend) await backend.deleteAccount(reauth);
      await wipeDevice();
      setStep("done");
      onDeleted?.();
    } catch (failure) {
      setError(friendly(failure));
      setStep(account ? "verify" : "explain");
    }
  }
  function confirm(event: FormEvent) {
    event.preventDefault();
    if (typed.trim().toUpperCase() !== "DELETE") return setError("Type DELETE to confirm.");
    if (account) {
      setError("");
      setStep("verify");
    } else void finish(null);
  }
  async function sendCode() {
    setError("");
    try {
      setVerification((await backend!.sendDeleteCode()).verification_id);
    } catch (failure) {
      setError(friendly(failure));
    }
  }
  function verify(event: FormEvent) {
    event.preventDefault();
    if (method === "passkey") void finish({ method: "passkey" });
    else if (method === "authenticator") void finish({ method: "authenticator", code: code.trim() });
    else if (!verification) setError("Send the code first.");
    else void finish({ method: "email", verification_id: verification, code: code.trim() });
  }
  if (step === "done") {
    return (
      <Modal className="privacy-dialog" aria-label="Account deleted" onClose={() => location.assign("/")} data-component="DeleteAccountDialog">
        <h2>{account ? "Your account was deleted" : "Your data was deleted"}</h2>
        <p>{account ? "Everything our server held for your account is gone, and this device is cleared. We sent a confirmation to your email address." : "Everything SocialHub kept on this device is gone."}</p>
        <div className="privacy-actions"><button type="button" className="button primary" onClick={() => location.assign("/")}>Start over</button></div>
      </Modal>
    );
  }
  return (
    <Modal className="privacy-dialog danger" aria-label="Delete account" onClose={step === "working" ? undefined : onClose} data-component="DeleteAccountDialog">
      <h2>{account ? "Delete your account" : "Delete your data"}</h2>
      {step === "explain" ? (
        <form onSubmit={confirm} noValidate>
          <ul className="privacy-list">
            {account ? <>
              <li>Your account, email address, username, passkeys and sign-ins are deleted from our server.</li>
              <li>So are your profile and profile pictures, contacts, connections, posts with their photos and videos, likes, follows, events, places, and messages still waiting to be delivered.</li>
              <li>All your devices are signed out and cleared the next time they connect.</li>
            </> : <>
              <li>Your profile, contacts and notes, chats, posts, photos and settings are deleted from this device, together with its keys.</li>
              {online ? <li>Your device registration, connections, connection codes and requests are deleted from our server.</li> : null}
            </>}
            <li><strong>Messages you already sent stay on the devices of the people who received them.</strong> Connected people see “deleted account”.</li>
            <li>We keep only what the law or abuse prevention requires (see the Privacy Policy). This cannot be undone.</li>
          </ul>
          <button type="button" className="button outline privacy-export-first" onClick={onExport}>Export my data first</button>
          <label className="privacy-field">
            <span>Type DELETE to confirm</span>
            <input value={typed} autoCapitalize="characters" autoComplete="off" spellCheck={false} onChange={(e) => setTyped(e.currentTarget.value)} aria-describedby="privacy-delete-error" />
          </label>
          {error ? <p id="privacy-delete-error" className="privacy-error" role="alert">{error}</p> : null}
          <div className="privacy-actions">
            <button type="button" className="button outline" onClick={onClose}>Cancel</button>
            <button type="submit" className="button danger" disabled={!options} data-incomplete={typed.trim().toUpperCase() !== "DELETE" || undefined}>{account ? "Continue" : "Delete"}</button>
          </div>
        </form>
      ) : (
        <form onSubmit={verify} noValidate aria-busy={step === "working"}>
          <p>Confirm it’s you.</p>
          <div className="privacy-methods" role="radiogroup" aria-label="How to confirm">
            {options!.methods.filter((m) => m !== "confirm").map((m) => (
              <label key={m}><input type="radio" name="reauth" checked={method === m} onChange={() => { setMethod(m as typeof method); setCode(""); setError(""); }} />
                {m === "passkey" ? "Passkey" : m === "authenticator" ? "Authenticator app" : "Code by email"}</label>
            ))}
          </div>
          {method === "authenticator" || method === "email" ? <>
            {method === "email" ? <button type="button" className="button outline" onClick={() => void sendCode()}>{verification ? "Send a new code" : `Send a code to ${options?.email ?? "your email"}`}</button> : null}
            <label className="privacy-field">
              <span>{method === "email" ? "Code from the email" : "Code from your authenticator app"}</span>
              <input inputMode="numeric" autoComplete="one-time-code" maxLength={6} value={code} onChange={(e) => setCode(e.currentTarget.value.replace(/\D/g, ""))} />
            </label>
          </> : <p className="privacy-small">Your browser asks for your passkey.</p>}
          {error ? <p className="privacy-error" role="alert">{error}</p> : null}
          <div className="privacy-actions">
            <button type="button" className="button outline" onClick={onClose} disabled={step === "working"}>Cancel</button>
            <button type="submit" className="button danger" disabled={step === "working" || (method !== "passkey" && code.length !== 6)}>{step === "working" ? "Deleting…" : "Delete account"}</button>
          </div>
        </form>
      )}
    </Modal>
  );
}
