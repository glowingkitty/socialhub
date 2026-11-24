import { useState } from "react";
import "./SignalImport.css";

export interface ContactRecoveryProps {
  onRecover: (resetImported: boolean) => void;
  onClose?: () => void;
}

export default function ContactRecovery({ onRecover, onClose }: ContactRecoveryProps) {
  const [confirm, setConfirm] = useState(false);
  const [status, setStatus] = useState("");
  function recover(reset: boolean) {
    onRecover(reset);
    setConfirm(false);
    setStatus(reset ? "Imported contacts reset." : "Local contacts checked and repaired.");
  }
  return (
    <section className="signal-import" aria-labelledby="contact-recovery-title">
      <header>
        <h1 id="contact-recovery-title">Contact data recovery</h1>
        {onClose && <button type="button" onClick={onClose}>Close</button>}
      </header>
      <p>Repair your local contacts or remove contacts imported from Signal or Telegram.</p>
      {confirm ? (
        <>
          <p>Remove imported contacts from this device? Your other contacts are kept.</p>
          <footer>
            <button type="button" onClick={() => setConfirm(false)}>Cancel</button>
            <button type="button" className="signal-primary" onClick={() => recover(true)}>Remove imported contacts</button>
          </footer>
        </>
      ) : (
        <footer>
          <button type="button" className="signal-primary" onClick={() => recover(false)}>Repair data</button>
          <button type="button" onClick={() => { setStatus(""); setConfirm(true); }}>Reset imported contacts</button>
        </footer>
      )}
      {status && <p role="status">{status}</p>}
    </section>
  );
}
