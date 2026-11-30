import { useEffect, useRef, useState, type PointerEvent as ReactPointerEvent } from "react";
import type { PendingRequest } from "#lib/social";
import { generatedAvatarSrc } from "#lib/generated-avatar";
import "./RequestCards.css";

interface Props {
  requests: PendingRequest[];
  /** Accept ("We've met"): runs the full connect; the caller opens "where you met" after. */
  onAccept: (request: PendingRequest) => Promise<void>;
  /** Silent reject: nothing is sent to them; it is listed under Settings to undo. */
  onReject: (request: PendingRequest) => Promise<void>;
}

/** How far (px) a drag must go before letting go decides; a fast flick decides earlier. */
export const DECIDE_PX = 96;
const FLICK = 0.6;
const MAX_TILT = 14;

function reducedMotion() {
  return typeof matchMedia === "function" && matchMedia("(prefers-reduced-motion: reduce)").matches;
}

/**
 * "These people say you've met" at the top of People (docs/specs/invite-links.md): one square
 * card at a time with the private name and photo they sent with the request. Reject (X, left)
 * and "We've met" (check, right) sit outside the card; the card can also be dragged left or
 * right with a slight tilt. Arrow keys on the focused card do the same. "N more requests" below.
 */
export default function RequestCards({ requests, onAccept, onReject }: Props) {
  const [hidden, setHidden] = useState<string[]>([]);
  const [busy, setBusy] = useState(false);
  const [status, setStatus] = useState("");
  const [dx, setDx] = useState(0);
  const [leaving, setLeaving] = useState<"" | "accept" | "reject">("");
  const drag = useRef<{ id: number; x: number; t: number; lastX: number; lastT: number } | null>(null);
  const card = useRef<HTMLDivElement>(null);
  const visible = requests.filter((request) => !hidden.includes(request.id));
  const current = visible[0];
  const more = visible.length - 1;

  // Forget hidden ids once the list no longer has them, so an undo in Settings shows it again.
  const ids = requests.map((request) => request.id).join(",");
  useEffect(() => {
    setHidden((list) => list.filter((id) => requests.some((request) => request.id === id)));
  }, [ids]);
  useEffect(() => {
    setDx(0);
    setLeaving("");
  }, [current?.id]);

  if (!current) return status ? <p className="request-status" role="status" data-component="RequestCards">{status}</p> : null;

  async function decide(kind: "accept" | "reject") {
    if (busy || !current) return;
    const request = current;
    setBusy(true);
    setStatus("");
    setLeaving(kind);
    const wait = reducedMotion() ? 0 : 220;
    try {
      if (kind === "reject") {
        // Silent and immediate: the card goes; nothing reaches them.
        await new Promise((resolve) => setTimeout(resolve, wait));
        setHidden((list) => [...list, request.id]);
        await onReject(request);
        setStatus(`Rejected ${request.name}. You can undo this in Settings.`);
      } else {
        await Promise.all([onAccept(request), new Promise((resolve) => setTimeout(resolve, wait))]);
        setHidden((list) => [...list, request.id]);
        setStatus(`Connected with ${request.name}.`);
      }
    } catch (error) {
      setHidden((list) => list.filter((id) => id !== request.id));
      setLeaving("");
      setDx(0);
      setStatus(error instanceof Error && error.message ? error.message : "That didn’t work. Try again.");
    } finally {
      setBusy(false);
    }
  }

  function down(event: ReactPointerEvent<HTMLDivElement>) {
    if (busy || (event.pointerType === "mouse" && event.button !== 0)) return;
    drag.current = { id: event.pointerId, x: event.clientX, t: event.timeStamp, lastX: event.clientX, lastT: event.timeStamp };
    event.currentTarget.setPointerCapture?.(event.pointerId);
  }
  function move(event: ReactPointerEvent<HTMLDivElement>) {
    const d = drag.current;
    if (!d || d.id !== event.pointerId) return;
    d.lastX = event.clientX;
    d.lastT = event.timeStamp;
    setDx(event.clientX - d.x);
  }
  function up(event: ReactPointerEvent<HTMLDivElement>) {
    const d = drag.current;
    if (!d || d.id !== event.pointerId) return;
    drag.current = null;
    const distance = event.clientX - d.x;
    const velocity = distance / Math.max(1, event.timeStamp - d.t);
    if (distance > DECIDE_PX || (distance > 30 && velocity > FLICK)) void decide("accept");
    else if (distance < -DECIDE_PX || (distance < -30 && velocity < -FLICK)) void decide("reject");
    else setDx(0);
  }

  const offset = leaving === "accept" ? 520 : leaving === "reject" ? -520 : dx;
  const tilt = Math.max(-MAX_TILT, Math.min(MAX_TILT, offset * 0.07));
  const lean = leaving || (dx > 40 ? "accept" : dx < -40 ? "reject" : "");
  const photo = current.photo || current.avatar || generatedAvatarSrc(current.personId);
  const viaText = current.via === "qr" ? "Scanned your code" : current.via === "link" ? "Through your invite link" : "Sent you a request";
  return (
    <section className="request-cards" aria-labelledby="request-cards-title" data-component="RequestCards">
      <h2 id="request-cards-title" className="request-title" data-component="RequestCards">These people say you’ve met</h2>
      <div className="request-stage" data-component="RequestCards">
        <div className="request-action reject" data-component="RequestCards">
          <button type="button" className="request-button reject" disabled={busy} onClick={() => void decide("reject")}
            aria-label={`Reject ${current.name}`} title="Reject (they aren’t told)" data-component="RequestCards">
            <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 6l12 12M18 6 6 18" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" /></svg>
          </button>
        </div>
        <div
          ref={card}
          className={["request-card", "card", dx || leaving ? "moving" : "", drag.current ? "dragging" : "", lean ? `lean-${lean}` : ""].filter(Boolean).join(" ")}
          role="group"
          aria-roledescription="connection request"
          aria-label={`${current.name} says you’ve met. ${viaText}.`}
          aria-keyshortcuts="ArrowLeft ArrowRight"
          tabIndex={0}
          style={{ transform: offset ? `translateX(${offset}px) rotate(${tilt}deg)` : undefined }}
          onPointerDown={down}
          onPointerMove={move}
          onPointerUp={up}
          onPointerCancel={() => { drag.current = null; setDx(0); }}
          onKeyDown={(event) => {
            if (event.key === "ArrowRight") { event.preventDefault(); void decide("accept"); }
            if (event.key === "ArrowLeft") { event.preventDefault(); void decide("reject"); }
          }}
          data-testid="request-card"
          data-request-id={current.id}
          data-component="RequestCards"
        >
          <img src={photo} alt="" draggable={false} className="request-photo" data-component="RequestCards" />
          <span className="request-shade" aria-hidden="true" data-component="RequestCards" />
          <span className="request-stamp accept" aria-hidden="true" data-component="RequestCards">We’ve met</span>
          <span className="request-stamp reject" aria-hidden="true" data-component="RequestCards">Reject</span>
          <span className="request-identity" data-component="RequestCards">
            <strong data-component="RequestCards">{current.name}</strong>
            <small data-component="RequestCards">{viaText}</small>
          </span>
        </div>
        <div className="request-action accept" data-component="RequestCards">
          <button type="button" className="request-button accept" disabled={busy} onClick={() => void decide("accept")}
            aria-label={`We’ve met: accept ${current.name}`} data-component="RequestCards">
            <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 12.5l4.5 4.5L19 7.5" fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round" /></svg>
          </button>
          <span className="request-caption" aria-hidden="true" data-component="RequestCards">We’ve met</span>
        </div>
      </div>
      {more > 0 ? <p className="request-more" data-component="RequestCards">{more === 1 ? "1 more request" : `${more} more requests`}</p> : null}
      <p className="request-status" role="status" data-component="RequestCards">{status}</p>
    </section>
  );
}
