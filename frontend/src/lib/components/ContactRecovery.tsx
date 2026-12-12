import { useState } from "react";
import "./SignalImport.css";
import { t, useLanguage } from "#lib/i18n";

export interface ContactRecoveryProps {
  onRecover: (resetImported: boolean) => void;
  onClose?: () => void;
}

export default function ContactRecovery({ onRecover, onClose }: ContactRecoveryProps) {
  useLanguage();
  const [confirm, setConfirm] = useState(false);
  const [status, setStatus] = useState("");
  function recover(reset: boolean) {
    onRecover(reset);
    setConfirm(false);
    setStatus(reset ? t("addContact.recoveryResetDone") : t("addContact.recoveryRepairDone"));
  }
  return (
    <section className="signal-import" aria-labelledby="contact-recovery-title">
      <header>
        <h1 id="contact-recovery-title">{t("addContact.recoveryTitle")}</h1>
        {onClose && <button type="button" onClick={onClose}>{t("common.close")}</button>}
      </header>
      <p>{t("addContact.recoveryBody")}</p>
      {confirm ? (
        <>
          <p>{t("addContact.recoveryConfirm")}</p>
          <footer>
            <button type="button" onClick={() => setConfirm(false)}>{t("common.cancel")}</button>
            <button type="button" className="signal-primary" onClick={() => recover(true)}>{t("addContact.recoveryRemoveImported")}</button>
          </footer>
        </>
      ) : (
        <footer>
          <button type="button" className="signal-primary" onClick={() => recover(false)}>{t("addContact.recoveryRepair")}</button>
          <button type="button" onClick={() => { setStatus(""); setConfirm(true); }}>{t("addContact.recoveryReset")}</button>
        </footer>
      )}
      {status && <p role="status">{status}</p>}
    </section>
  );
}
