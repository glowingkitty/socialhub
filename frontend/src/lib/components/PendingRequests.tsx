import { useEffect, useState } from "react";
import Modal from "#lib/Modal";
import type { PendingRequest } from "#lib/social";
import { generatedAvatarSrc } from "#lib/generated-avatar";
import "./PendingRequests.css";

interface Props {
  requests: PendingRequest[];
  onAccept: (id: string) => Promise<void>;
  onDecline: (id: string) => Promise<void>;
  /** Open the list right away (a banner or the `?requests=1` link). */
  initiallyOpen?: boolean;
  onOpenChange?: (open: boolean) => void;
}

/** Their photo, else the generated avatar of their identity (names are shown beside it). */
function Avatar({ request }: { request: PendingRequest }) {
  return <img src={request.avatar || generatedAvatarSrc(request.personId)} alt="" />;
}

/**
 * One slim summary row above the People grid ("3 people want to connect" with stacked
 * avatars). Tapping it opens the list with Accept and Decline; the grid never moves further.
 */
export default function PendingRequests({ requests, onAccept, onDecline, initiallyOpen = false, onOpenChange }: Props) {
  const [open, setOpenState] = useState(initiallyOpen);
  const [busy, setBusy] = useState("");
  const [status, setStatus] = useState("");
  const setOpen = (value: boolean) => {
    setOpenState(value);
    onOpenChange?.(value);
  };
  // A banner tap sets the flag while People is already on screen.
  useEffect(() => {
    if (initiallyOpen) setOpenState(true);
  }, [initiallyOpen]);
  if (!requests.length && !open) return null;
  const count = requests.length;
  const summary = count === 1 ? `${requests[0].name} wants to connect` : `${count} people want to connect`;
  async function run(id: string, action: (id: string) => Promise<void>, done: string) {
    setBusy(id);
    setStatus("");
    try {
      await action(id);
      setStatus(done);
    } catch (error) {
      setStatus(error instanceof Error && error.message ? error.message : "That didn’t work. Try again.");
    } finally {
      setBusy("");
    }
  }
  return (
    <>
      {count ? (
        <button type="button" className="pending-requests-row" onClick={() => setOpen(true)} aria-haspopup="dialog" data-component="PendingRequests">
          <span className="pending-avatars" aria-hidden="true">
            {requests.slice(0, 3).map((request) => <span key={request.id} className="pending-avatar"><Avatar request={request} /></span>)}
          </span>
          <span className="pending-summary">{summary}</span>
          <span className="pending-chevron" aria-hidden="true">›</span>
        </button>
      ) : null}
      {open ? (
        <Modal className="pending-requests-sheet" aria-labelledby="pending-requests-title" onClose={() => setOpen(false)}>
          <div className="pending-sheet-head">
            <h2 id="pending-requests-title">Connection requests</h2>
            <button type="button" className="pending-close" aria-label="Close connection requests" onClick={() => setOpen(false)}>
              <svg width="16" height="16" viewBox="0 0 20 20" aria-hidden="true"><path d="m5 5 10 10M15 5 5 15" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" /></svg>
            </button>
          </div>
          {count ? (
            <ul className="pending-list">
              {requests.map((request) => (
                <li key={request.id} className="pending-item">
                  <span className="pending-avatar large" aria-hidden="true"><Avatar request={request} /></span>
                  <span className="pending-name">{request.name}</span>
                  <button type="button" className="button outline" disabled={!!busy} aria-label={`Decline ${request.name}`}
                    onClick={() => void run(request.id, onDecline, `Declined ${request.name}.`)}>Decline</button>
                  <button type="button" className="button primary" disabled={!!busy} aria-label={`Accept ${request.name}`}
                    onClick={() => void run(request.id, onAccept, `Connected with ${request.name}.`)}>Accept</button>
                </li>
              ))}
            </ul>
          ) : <p className="pending-empty">No open requests.</p>}
          <p className="pending-status" role="status">{status}</p>
        </Modal>
      ) : null}
    </>
  );
}
