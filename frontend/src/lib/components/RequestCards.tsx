import { useEffect, useRef, useState, type PointerEvent as ReactPointerEvent, type ReactNode } from "react";
import type { PendingRequest } from "#lib/social";
import { generatedAvatarSrc } from "#lib/generated-avatar";
import "./RequestCards.css";
import { t } from "#lib/i18n";

/** What a stack of request cards needs of each request. */
export interface RequestCardItem { id: string; personId: string; name: string; avatar: string; photo?: string; via?: string }

/** The words of one kind of request stack ("say you've met", or message requests). */
export interface RequestCardsCopy {
  /** Section id prefix and test id (`<id>-title`, `data-testid=<id>`). */
  id: string;
  title: string;
  roleDescription: string;
  /** The line under the name on the card. */
  detail(request: RequestCardItem): string;
  label(request: RequestCardItem): string;
  accept: string;
  acceptLabel(request: RequestCardItem): string;
  rejectLabel(request: RequestCardItem): string;
  rejectTitle: string;
  rejectStamp: string;
  accepted(request: RequestCardItem): string;
  rejected(request: RequestCardItem): string;
}
const viaText = (request: RequestCardItem) =>
  request.via === "qr" ? t("requests.viaQr") : request.via === "chat" ? t("requests.viaChat") : request.via === "link" ? t("requests.viaLink") : t("requests.viaOther");
/** Getters: the words are read in the current UI language each time they are shown. */
export const MEET_COPY: RequestCardsCopy = {
  id: "request-card",
  get title() { return t("requests.meetTitle"); },
  get roleDescription() { return t("requests.meetRole"); },
  detail: viaText,
  label: (request) => t("requests.meetLabel", { name: request.name, via: viaText(request) }),
  get accept() { return t("requests.meetAccept"); },
  acceptLabel: (request) => t("requests.meetAcceptLabel", { name: request.name }),
  rejectLabel: (request) => t("requests.rejectLabel", { name: request.name }),
  get rejectTitle() { return t("requests.meetRejectTitle"); },
  get rejectStamp() { return t("requests.rejectStamp"); },
  accepted: (request) => t("requests.meetAccepted", { name: request.name }),
  rejected: (request) => t("requests.meetRejected", { name: request.name }),
};

interface Props<T extends RequestCardItem> {
  requests: T[];
  /** Accept ("We've met"): runs the full connect; the caller opens "where you met" after. */
  onAccept: (request: T) => Promise<void>;
  /** Silent reject: nothing is sent to them; it is listed under Settings to undo. */
  onReject: (request: T) => Promise<void>;
  copy?: RequestCardsCopy;
  /** Under the card: a message request's first message. */
  body?: (request: T) => ReactNode;
  /** Under the buttons: Report and Block. */
  footer?: (request: T, hide: () => void) => ReactNode;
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
export default function RequestCards<T extends RequestCardItem>({ requests, onAccept, onReject, copy = MEET_COPY, body, footer }: Props<T>) {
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
        setStatus(copy.rejected(request));
      } else {
        await Promise.all([onAccept(request), new Promise((resolve) => setTimeout(resolve, wait))]);
        setHidden((list) => [...list, request.id]);
        setStatus(copy.accepted(request));
      }
    } catch (error) {
      setHidden((list) => list.filter((id) => id !== request.id));
      setLeaving("");
      setDx(0);
      setStatus(error instanceof Error && error.message ? error.message : t("requests.failed"));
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
  const titleId = `${copy.id}s-title`;
  return (
    <section className={["request-cards", copy.id === MEET_COPY.id ? "" : copy.id + "s"].filter(Boolean).join(" ")} aria-labelledby={titleId} data-component="RequestCards">
      <h2 id={titleId} className="request-title" data-component="RequestCards">{copy.title}</h2>
      <div className="request-stage" data-component="RequestCards">
        <div className="request-action reject" data-component="RequestCards">
          <button type="button" className="request-button reject" disabled={busy} onClick={() => void decide("reject")}
            aria-label={copy.rejectLabel(current)} title={copy.rejectTitle} data-component="RequestCards">
            <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 6l12 12M18 6 6 18" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" /></svg>
          </button>
        </div>
        <div
          ref={card}
          className={["request-card", "card", dx || leaving ? "moving" : "", drag.current ? "dragging" : "", lean ? `lean-${lean}` : ""].filter(Boolean).join(" ")}
          role="group"
          aria-roledescription={copy.roleDescription}
          aria-label={copy.label(current)}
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
          data-testid={copy.id}
          data-request-id={current.id}
          data-component="RequestCards"
        >
          <img src={photo} alt="" draggable={false} className="request-photo" data-component="RequestCards" />
          <span className="request-shade" aria-hidden="true" data-component="RequestCards" />
          <span className="request-stamp accept" aria-hidden="true" data-component="RequestCards">{copy.accept}</span>
          <span className="request-stamp reject" aria-hidden="true" data-component="RequestCards">{copy.rejectStamp}</span>
          <span className="request-identity" data-component="RequestCards">
            <strong data-component="RequestCards">{current.name}</strong>
            <small data-component="RequestCards">{copy.detail(current)}</small>
          </span>
        </div>
        <div className="request-action accept" data-component="RequestCards">
          <button type="button" className="request-button accept" disabled={busy} onClick={() => void decide("accept")}
            aria-label={copy.acceptLabel(current)} data-component="RequestCards">
            <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 12.5l4.5 4.5L19 7.5" fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round" /></svg>
          </button>
          <span className="request-caption" aria-hidden="true" data-component="RequestCards">{copy.accept}</span>
        </div>
      </div>
      {body ? body(current) : null}
      {footer ? footer(current, () => setHidden((list) => [...list, current.id])) : null}
      {more > 0 ? <p className="request-more" data-component="RequestCards">{t("requests.moreCount", { count: more })}</p> : null}
      <p className="request-status" role="status" data-component="RequestCards">{status}</p>
    </section>
  );
}
