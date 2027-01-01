/**
 * "Export my data" and "Delete account" from the settings menu (docs/specs/privacy.md), for
 * guests and accounts. The export is built on this device; deletion explains what happens,
 * offers the export first, re-authenticates accounts and then wipes this device.
 * Apple counterpart: apple/SocialHub/Sources/Features/Privacy/PrivacySheets.swift.
 */
import { useEffect, useState, type FormEvent } from "react";
import Modal from "#lib/Modal";
import type { DeleteOptions, PrivacyBackend } from "#lib/backend/types";
import { setDemoPersistenceEnabled } from "#lib/demo";
import { buildExport, type ExportProgress } from "#lib/privacy/export";
import { wipeDevice } from "#lib/privacy/device-data";
import { t, tRich } from "#lib/i18n";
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
  if (text.includes("export_rate_limited") || text.includes("429")) return t("privacy.errorExportRateLimited");
  if (text.includes("invalid_verification")) return t("privacy.errorCodeWrong");
  if (text.includes("invalid_authenticator_code")) return t("privacy.errorAuthenticatorWrong");
  if (text.includes("passkey_cancelled")) return t("privacy.errorPasskeyCancelled");
  if (text.includes("too_many_attempts")) return t("privacy.errorTooManyAttempts");
  if (text.includes("reauthentication_required")) return t("privacy.errorConfirmFirst");
  return t("privacy.errorDeleteFailed");
}

/** Builds the export on this device and saves it; for the dialog and Settings → Account. */
export function useExport(backend?: PrivacyBackend) {
  const [progress, setProgress] = useState<ExportProgress | null>(null);
  const [error, setError] = useState("");
  const [done, setDone] = useState<{ name: string; size: number } | null>(null);
  async function run() {
    setError("");
    setDone(null);
    setProgress({ phase: "device", fraction: 0, label: t("privacy.exportStarting") });
    try {
      const server = backend && (await backend.checkServerIdentity()) ? backend.server : undefined;
      const { blob, name } = await buildExport({ server, onProgress: setProgress });
      save(blob, name);
      setDone({ name, size: blob.size });
    } catch (failure) {
      setError(friendly(failure));
      setProgress(null);
    }
  }
  return { run, progress, error, done, busy: !!progress && !done && !error };
}

/** The export with a progress bar; `auto` starts it at once (the "export first" path). */
export function ExportDialog({ backend, onClose, auto = false }: PrivacyDialogProps & { auto?: boolean }) {
  const { run, progress, error, done, busy } = useExport(backend);
  const online = !!backend?.hasServerIdentity();
  useEffect(() => {
    if (auto) void run();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  return (
    <Modal className="privacy-dialog" aria-label={t("privacy.exportTitle")} onClose={busy ? undefined : onClose} data-component="ExportDialog">
      <h2>{t("privacy.exportTitle")}</h2>
      <p>{online ? t("privacy.exportIntroServer") : t("privacy.exportIntroDevice")}</p>
      <p className="privacy-small">{tRich("privacy.exportContents", { code: (c) => <code>{c}</code> })}</p>
      {progress ? (
        <div className="privacy-progress" role="status" aria-live="polite">
          <progress max={1} value={progress.fraction} aria-label={t("privacy.a11yExportProgress")} />
          <span>{done ? t("privacy.exportSaved", { name: done.name, size: Math.max(1, Math.round(done.size / 1024)) }) : progress.label}</span>
        </div>
      ) : null}
      {error ? <p className="privacy-error" role="alert">{error}</p> : null}
      <div className="privacy-actions">
        <button type="button" className="button outline" onClick={onClose} disabled={busy}>{done ? t("common.done") : t("common.cancel")}</button>
        {!done ? <button type="button" className="button primary" onClick={() => void run()} disabled={busy}>{busy ? t("privacy.exporting") : t("privacy.export")}</button> : null}
      </div>
    </Modal>
  );
}

type Step = "explain" | "verify" | "working" | "failed" | "done";

/** `confirmed`: DELETE was typed on the page before (Settings → Account → Delete account). */
export function DeleteAccountDialog({ backend, onClose, onExport, onDeleted, confirmed = false }: PrivacyDialogProps & { onExport: () => void; onDeleted?: () => void; confirmed?: boolean }) {
  const online = !!backend?.hasServerIdentity();
  const [options, setOptions] = useState<DeleteOptions | null>(online ? null : { kind: "guest", methods: ["confirm"] });
  const [step, setStep] = useState<Step>(confirmed ? "working" : "explain");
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
  useEffect(() => {
    if (!confirmed || !options || step !== "working") return;
    if (account) setStep("verify");
    else void finish(null);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [options]);
  async function finish(reauth: Parameters<PrivacyBackend["deleteAccount"]>[0]) {
    setError("");
    setStep("working");
    if (!backend) setDemoPersistenceEnabled(false);
    try {
      // Real build: deletes the server identity (if any) and stops the core; demo: nothing to do.
      if (backend) await backend.deleteAccount(reauth);
      await wipeDevice();
      setStep("done");
      onDeleted?.();
    } catch (failure) {
      if (!backend) setDemoPersistenceEnabled(true);
      setError(friendly(failure));
      setStep(account ? "verify" : confirmed ? "failed" : "explain");
    }
  }
  function confirm(event: FormEvent) {
    event.preventDefault();
    if (typed.trim().toUpperCase() !== "DELETE") return setError(t("privacy.typeDeleteError"));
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
    else if (!verification) setError(t("privacy.sendCodeFirst"));
    else void finish({ method: "email", verification_id: verification, code: code.trim() });
  }
  if (step === "done") {
    return (
      <Modal className="privacy-dialog" aria-label={t("privacy.accountDeleted")} onClose={() => location.assign("/")} data-component="DeleteAccountDialog">
        <h2>{account ? t("privacy.deletedAccountTitle") : t("privacy.deletedDataTitle")}</h2>
        <p>{account ? t("privacy.deletedAccountBody") : t("privacy.deletedDataBody")}</p>
        <div className="privacy-actions"><button type="button" className="button primary" onClick={() => location.assign("/")}>{t("onboarding.startOver")}</button></div>
      </Modal>
    );
  }
  return (
    <Modal className="privacy-dialog danger" aria-label={t("privacy.deleteAccount")} onClose={step === "working" && !error ? undefined : onClose} data-component="DeleteAccountDialog">
      <h2>{account ? t("privacy.deleteAccountTitle") : t("privacy.deleteDataTitle")}</h2>
      {confirmed && !account ? <>
        {error ? <p className="privacy-error" role="alert">{error}</p> : <p role="status">{t(options ? "privacy.deleting" : "common.loading")}</p>}
        {error ? <div className="privacy-actions">
          <button type="button" className="button outline" onClick={onClose}>{t("common.cancel")}</button>
          {options ? <button type="button" className="button danger" onClick={() => void finish(null)}>{t("common.retry")}</button> : null}
        </div> : null}
      </> : step === "explain" ? (
        <form onSubmit={confirm} noValidate>
          <ul className="privacy-list">
            {account ? <>
              <li>{t("privacy.consequenceAccount")}</li>
              <li>{t("privacy.consequenceAccountContent")}</li>
              <li>{t("privacy.consequenceAccountDevices")}</li>
            </> : <>
              <li>{t("privacy.consequenceGuestDevice")}</li>
              {online ? <li>{t("privacy.consequenceGuestServer")}</li> : null}
            </>}
            <li>{tRich("privacy.consequenceMessages", { b: (c) => <strong>{c}</strong> })}</li>
            <li>{t("privacy.consequenceRetention")}</li>
          </ul>
          <button type="button" className="button outline privacy-export-first" onClick={onExport}>{t("privacy.exportFirst")}</button>
          <label className="privacy-field">
            <span>{t("privacy.typeDeleteLabel")}</span>
            <input value={typed} autoCapitalize="characters" autoComplete="off" spellCheck={false} onChange={(e) => setTyped(e.currentTarget.value)} aria-describedby="privacy-delete-error" />
          </label>
          {error ? <p id="privacy-delete-error" className="privacy-error" role="alert">{error}</p> : null}
          <div className="privacy-actions">
            <button type="button" className="button outline" onClick={onClose}>{t("common.cancel")}</button>
            <button type="submit" className="button danger" disabled={!options} data-incomplete={typed.trim().toUpperCase() !== "DELETE" || undefined}>{account ? t("common.continue") : t("common.delete")}</button>
          </div>
        </form>
      ) : (
        <form onSubmit={verify} noValidate aria-busy={step === "working"}>
          <p>{t("privacy.confirmItsYou")}</p>
          <div className="privacy-methods" role="radiogroup" aria-label={t("privacy.a11yReauthMethods")}>
            {options!.methods.filter((m) => m !== "confirm").map((m) => (
              <label key={m}><input type="radio" name="reauth" checked={method === m} onChange={() => { setMethod(m as typeof method); setCode(""); setError(""); }} />
                {m === "passkey" ? t("privacy.methodPasskey") : m === "authenticator" ? t("privacy.methodAuthenticator") : t("privacy.methodEmail")}</label>
            ))}
          </div>
          {method === "authenticator" || method === "email" ? <>
            {method === "email" ? <button type="button" className="button outline" onClick={() => void sendCode()}>{verification ? t("onboarding.sendNewCode") : options?.email ? t("privacy.sendCodeTo", { email: options.email }) : t("privacy.sendCodeToYourEmail")}</button> : null}
            <label className="privacy-field">
              <span>{method === "email" ? t("onboarding.emailCodeLabel") : t("privacy.authenticatorAppCode")}</span>
              <input inputMode="numeric" autoComplete="one-time-code" maxLength={6} value={code} onChange={(e) => setCode(e.currentTarget.value.replace(/\D/g, ""))} />
            </label>
          </> : <p className="privacy-small">{t("privacy.passkeyPromptBrowser")}</p>}
          {error ? <p className="privacy-error" role="alert">{error}</p> : null}
          <div className="privacy-actions">
            <button type="button" className="button outline" onClick={onClose} disabled={step === "working"}>{t("common.cancel")}</button>
            <button type="submit" className="button danger" disabled={step === "working" || (method !== "passkey" && code.length !== 6)}>{step === "working" ? t("privacy.deleting") : t("privacy.deleteAccount")}</button>
          </div>
        </form>
      )}
    </Modal>
  );
}
