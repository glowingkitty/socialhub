/**
 * Bring chat history to this device (docs/specs/chat-history.md "New device"): transfer from one
 * of your signed-in devices (it shows the same code and you approve there), restore a backup file
 * or the cloud backup, or continue without history. Shown after signing in on a new device and
 * from Settings → Backups.
 * Apple counterpart: apple/SocialHub/Sources/Features/Settings/HistorySetupView.swift.
 */
import { useEffect, useId, useRef, useState } from "react";
import Modal from "#lib/Modal";
import { notify } from "#lib/demo";
import type { HistoryBackend, OwnHistoryTransfer } from "#lib/backend/types";
import { HISTORY_COPY, historyError, RestoreDialog } from "./ChatHistorySettings";
import "./PrivacyDialogs.css";
import "./ChatHistorySettings.css";

export const SETUP_COPY = {
  title: "Bring your chat history",
  note: "Your messages are kept on your devices, not on our server. Choose where this device gets them from.",
  transfer: "From another device",
  transferNote: "Approve it on a phone, computer or browser where you’re signed in.",
  file: "From a backup file",
  cloud: "From the cloud backup",
  skip: "Continue without history",
  skipNote: "New messages arrive as usual. You can bring history later in Settings → Backups.",
  waitingTitle: "Approve on your other device",
  waitingNote: "Open SocialHub on a device where you’re signed in. Go to Settings → Backups and send history to this device if it shows this code:",
  waitingOffline: "Your other device needs to be online. This request waits for 24 hours.",
  declined: "Your other device declined. You can ask again.",
  expired: "The request expired. You can ask again.",
  done: (n: number) => (n === 1 ? "1 message moved to this device." : `${n} messages moved to this device.`),
} as const;

export interface HistorySetupProps {
  history: HistoryBackend;
  onClose: () => void;
  /** How often to look for the approval (ms); previews and tests shorten it. */
  pollEvery?: number;
}

export default function HistorySetup({ history, onClose, pollEvery = 3000 }: HistorySetupProps) {
  const [step, setStep] = useState<"choose" | "transfer" | "file" | "cloud">("choose");
  const [transfer, setTransfer] = useState<OwnHistoryTransfer>({ status: "none" });
  const [error, setError] = useState("");
  const id = useId();
  // The parent re-renders often (the real build refreshes every second) and passes fresh
  // closures: keep them in refs so the poll below isn't restarted before it ever fires.
  const latest = useRef({ history, onClose });
  latest.current = { history, onClose };
  useEffect(() => {
    if (step !== "transfer" || transfer.status !== "requested") return;
    let alive = true;
    const timer = setInterval(() => {
      void latest.current.history.transferStatus().then((next) => {
        if (!alive) return;
        setError("");
        setTransfer(next);
        if (next.status === "complete") {
          notify(SETUP_COPY.done(next.messages));
          latest.current.onClose();
        }
      }, (failure) => { if (!alive) return; console.warn("history transfer:", String((failure as Error)?.message ?? failure)); setError(historyError(failure)); });
    }, pollEvery);
    return () => { alive = false; clearInterval(timer); };
  }, [step, transfer.status, pollEvery]);
  async function ask() {
    setError("");
    try {
      setTransfer(await history.requestTransfer());
      setStep("transfer");
    } catch (failure) {
      setError(historyError(failure));
    }
  }
  if (step === "file" || step === "cloud") return <RestoreDialog history={history} from={step} onClose={onClose} />;
  return (
    <Modal className="privacy-dialog history-dialog history-setup" aria-labelledby={`${id}-title`} onClose={onClose} data-component="HistorySetup">
      {step === "choose" ? (
        <>
          <h2 id={`${id}-title`}>{SETUP_COPY.title}</h2>
          <p>{SETUP_COPY.note}</p>
          <div className="history-choices">
            <button type="button" className="history-choice" onClick={() => void ask()}>
              <strong>{SETUP_COPY.transfer}</strong><small>{SETUP_COPY.transferNote}</small>
            </button>
            <button type="button" className="history-choice" onClick={() => setStep("file")}>
              <strong>{SETUP_COPY.file}</strong><small>{HISTORY_COPY.fileNote}</small>
            </button>
            <button type="button" className="history-choice" onClick={() => setStep("cloud")}>
              <strong>{SETUP_COPY.cloud}</strong><small>{HISTORY_COPY.cloudNote}</small>
            </button>
            <button type="button" className="history-choice quiet" onClick={onClose}>
              <strong>{SETUP_COPY.skip}</strong><small>{SETUP_COPY.skipNote}</small>
            </button>
          </div>
          <p className="privacy-error" role="alert">{error}</p>
        </>
      ) : (
        <>
          <h2 id={`${id}-title`}>{SETUP_COPY.waitingTitle}</h2>
          {transfer.status === "requested" ? (
            <>
              <p>{SETUP_COPY.waitingNote}</p>
              <p className="history-code big" aria-label={`Code ${transfer.code}`}>{transfer.code}</p>
              <p className="note" role="status">{SETUP_COPY.waitingOffline}</p>
            </>
          ) : (
            <p role="status">{transfer.status === "declined" ? SETUP_COPY.declined : SETUP_COPY.expired}</p>
          )}
          <div className="privacy-actions">
            <button type="button" className="button outline" onClick={() => { void history.cancelTransfer().catch(() => {}); onClose(); }}>Cancel</button>
            {transfer.status !== "requested" ? <button type="button" className="button primary" onClick={() => void ask()}>Ask again</button> : null}
          </div>
        </>
      )}
    </Modal>
  );
}
