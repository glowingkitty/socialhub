import { useEffect, useRef, useState, type PointerEvent as ReactPointerEvent, type ReactNode } from "react";
import { generatedAvatarSrc } from "#lib/generated-avatar";
import { reducedMotion } from "#lib/motion";
import ActionsMenu, { type MenuAction } from "./ActionsMenu";
import "./RequestCards.css";
import { t } from "#lib/i18n";
import { REFINED } from "#lib/refined";
import Lucide, { type LucideName } from "./Lucide";
import SectionHeader from "./SectionHeader";

/** What a stack of request cards needs of each request. */
export interface RequestCardItem { id: string; personId: string; name: string; avatar: string; photo?: string; via?: string }

/** The words of one kind of request stack ("say you've met", or message requests). */
export interface RequestCardsCopy {
  /** Section id prefix and test id (`<id>-title`, `data-testid=<id>`). */
  id: string;
  /** The card's kind, above it ("Wants to message you", "Says you've met"). */
  title: string;
  roleDescription: string;
  /** Refined design: the heading's icon and the one on the accept button. */
  icon?: LucideName;
  acceptIcon?: LucideName;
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
  icon: "heart-handshake",
  acceptIcon: "check",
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
  /** Accept ("We've met", "Reply"): the caller does the rest. */
  onAccept: (request: T) => Promise<void>;
  /** Silent reject: nothing is sent to them; it is listed under Settings to undo. */
  onReject: (request: T) => Promise<void>;
  /** The words of each card; one stack can hold several kinds of request. */
  copy?: RequestCardsCopy | ((request: T) => RequestCardsCopy);
  /** The whole stack's name for screen readers ("Requests"). */
  label?: string;
  /** Under the card: a message request's first message, or where and when you met. */
  body?: (request: T) => ReactNode;
  /** The card's "…" menu (Report, Block); `hide` takes the card off the stack. */
  menu?: (request: T, hide: () => void) => MenuAction[];
  /** Right after a reject, in place of the status line: Block or Report them too. */
  followUp?: (request: T, done: () => void) => ReactNode;
}

/** How far (px) a drag must go before letting go decides; a fast flick decides earlier. */
export const DECIDE_PX = 96;
const FLICK = 0.6;
const MAX_TILT = 14;

/**
 * The request stack at the top of People (docs/specs/invite-links.md, docs/specs/message-requests.md):
 * one square card at a time with the private name and photo they sent with the request, the
 * others peeking behind it like the notification banner stack, and "1 of N" under it. Reject
 * (X, left) and accept (check, right) sit outside the card; the card can also be dragged left or
 * right with a slight tilt. Arrow keys on the focused card do the same. Report and Block sit in
 * the card's "…" menu, and once more right after a reject. Native: RequestCardsView.swift.
 */
export default function RequestCards<T extends RequestCardItem>({ requests, onAccept, onReject, copy: copyOf = MEET_COPY, label, body, menu, followUp }: Props<T>) {
  const [hidden, setHidden] = useState<string[]>([]);
  const [busy, setBusy] = useState(false);
  const [status, setStatus] = useState("");
  const [dx, setDx] = useState(0);
  /** The card flying out, by request id, so the next card never starts out "leaving". */
  const [leavingCard, setLeaving] = useState<{ id: string; kind: "accept" | "reject" } | null>(null);
  /** The request just rejected, while its Block/Report follow-up shows. */
  const [rejected, setRejected] = useState<T | null>(null);
  const [menuAt, setMenuAt] = useState<{ x: number; y: number; opener: HTMLElement } | null>(null);
  const drag = useRef<{ id: number; x: number; t: number; lastX: number; lastT: number } | null>(null);
  const card = useRef<HTMLDivElement>(null);
  /** Keyboard users keep their place: the next card takes focus when the decided one had it. */
  const refocus = useRef(false);
  const visible = requests.filter((request) => !hidden.includes(request.id));
  const current = visible[0];
  const copyFor = (request: T) => (typeof copyOf === "function" ? copyOf(request) : copyOf);

  // Forget hidden ids once the list no longer has them, so an undo in Settings shows it again.
  const ids = requests.map((request) => request.id).join(",");
  useEffect(() => {
    setHidden((list) => list.filter((id) => requests.some((request) => request.id === id)));
  }, [ids]);
  useEffect(() => {
    setDx(0);
    setLeaving(null);
    setMenuAt(null);
    // The next card moves forward from the pile behind.
    const node = card.current;
    if (node && refocus.current) node.focus({ preventScroll: true });
    refocus.current = false;
    if (!node || reducedMotion() || !node.animate) return;
    node.animate(
      [{ transform: "translateY(10px) scale(.94)", opacity: .6 }, { transform: "none", opacity: 1 }],
      { duration: 240, easing: "cubic-bezier(.215,.61,.355,1)" },
    );
  }, [current?.id]);

  const after = rejected && followUp
    ? <div className="request-follow-up-wrap" data-component="RequestCards">{followUp(rejected, () => setRejected(null))}</div>
    : <p className="request-status" role="status" data-component="RequestCards">{status}</p>;
  if (!current) return status || (rejected && followUp) ? <div className="request-cards request-cards-done" data-component="RequestCards">{after}</div> : null;
  const copy = copyFor(current);
  const count = visible.length;

  async function decide(kind: "accept" | "reject") {
    if (busy || !current) return;
    const request = current;
    setBusy(true);
    setStatus("");
    setRejected(null);
    setLeaving({ id: request.id, kind });
    refocus.current = !!card.current && card.current.contains(document.activeElement);
    const wait = reducedMotion() ? 0 : 220;
    try {
      if (kind === "reject") {
        // Silent and immediate: the card goes; nothing reaches them.
        await new Promise((resolve) => setTimeout(resolve, wait));
        setDx(0);
        setHidden((list) => [...list, request.id]);
        await onReject(request);
        setStatus(copyFor(request).rejected(request));
        setRejected(request);
      } else {
        await Promise.all([onAccept(request), new Promise((resolve) => setTimeout(resolve, wait))]);
        setDx(0);
        setHidden((list) => [...list, request.id]);
        setStatus(copyFor(request).accepted(request));
      }
    } catch (error) {
      setHidden((list) => list.filter((id) => id !== request.id));
      setLeaving(null);
      setDx(0);
      setStatus(error instanceof Error && error.message ? error.message : t("requests.failed"));
    } finally {
      setBusy(false);
    }
  }

  function down(event: ReactPointerEvent<HTMLDivElement>) {
    if (busy || (event.pointerType === "mouse" && event.button !== 0)) return;
    // The "…" button is a button, not a drag handle.
    if (event.target instanceof Element && event.target.closest("button")) return;
    // Grabbed while it is still moving forward: the drag takes over (the entry animation would
    // otherwise hold the transform and hide the tilt).
    event.currentTarget.getAnimations?.().forEach((animation) => animation.cancel());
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

  const leaving = leavingCard?.id === current.id ? leavingCard.kind : "";
  const offset = leaving === "accept" ? 520 : leaving === "reject" ? -520 : dx;
  const tilt = Math.max(-MAX_TILT, Math.min(MAX_TILT, offset * (REFINED ? 1 / 16 : 0.07)));
  const lean = leaving || (dx > 40 ? "accept" : dx < -40 ? "reject" : "");
  const photo = current.photo || current.avatar || generatedAvatarSrc(current.personId);
  const titleId = `${copy.id}s-title`;
  const position = count > 1 ? (
      <p className="request-position" data-testid="request-position" data-component="RequestCards">
        <span aria-hidden="true">{t("requests.position", { index: 1, count })}</span>
        <span className="sr-only" aria-live="polite">{t("requests.a11yPosition", { index: 1, count })}</span>
      </p>
    ) : null;
  /** Refined design: the word on the card comes up with the drag, not at a step. */
  const stamp = (side: number) => REFINED ? { opacity: leaving ? Number(leaving === (side > 0 ? "accept" : "reject")) : Math.max(0, Math.min(1, (dx * side) / 60)) } : undefined;
  const hide = () => setHidden((list) => [...list, current.id]);
  const actions = menu ? menu(current, hide) : [];
  return (
    <section className={["request-cards", copy.id === MEET_COPY.id ? "" : copy.id + "s"].filter(Boolean).join(" ")}
      aria-label={label} aria-labelledby={label ? undefined : titleId} data-kind={copy.id} data-component="RequestCards">
      {REFINED ? <div className="request-heading">
        <SectionHeader id={titleId} icon={copy.icon ?? "message-circle"} level={2}>{copy.title}</SectionHeader>
        {position}
      </div> : <h2 id={titleId} className="request-title" data-component="RequestCards">{copy.title}</h2>}
      <div className="request-stage" data-component="RequestCards">
        <div className="request-action reject" data-component="RequestCards">
          <button type="button" className="request-button reject" disabled={busy} onClick={() => void decide("reject")}
            aria-label={copy.rejectLabel(current)} title={copy.rejectTitle} data-component="RequestCards">
            {REFINED ? <Lucide name="x" size={26} stroke={2.4} />
            : <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 6l12 12M18 6 6 18" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" /></svg>}
          </button>
          {REFINED ? <span className="request-caption" aria-hidden="true">{t("profile.notNow")}</span> : null}
        </div>
        <div className="request-pile" data-component="RequestCards">
        {count > 2 ? <span className="request-peek" data-depth="2" aria-hidden="true" data-component="RequestCards" /> : null}
        {count > 1 ? <span className="request-peek" data-depth="1" aria-hidden="true" data-component="RequestCards" /> : null}
        <div
          key={current.id}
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
          <span className="request-stamp accept" style={stamp(1)} aria-hidden="true" data-component="RequestCards">{REFINED ? <Lucide name={copy.acceptIcon ?? "check"} size={18} stroke={2.6} /> : null}{copy.accept}</span>
          <span className="request-stamp reject" style={stamp(-1)} aria-hidden="true" data-component="RequestCards">{REFINED ? <><Lucide name="x" size={18} stroke={2.6} />{t("profile.notNow")}</> : copy.rejectStamp}</span>
          <span className="request-identity" data-component="RequestCards">
            <strong data-component="RequestCards">{current.name}</strong>
            <small data-component="RequestCards">{copy.detail(current)}</small>
          </span>
          {actions.length ? (
            <button type="button" className="request-options" aria-label={t("requests.a11yOptions", { name: current.name })}
              aria-haspopup="menu" aria-expanded={!!menuAt} disabled={busy} data-component="RequestCards"
              onClick={(event) => {
                const rect = event.currentTarget.getBoundingClientRect();
                setMenuAt({ x: rect.right, y: rect.bottom, opener: event.currentTarget });
              }}>
              <svg viewBox="0 0 24 24" aria-hidden="true"><circle cx="5" cy="12" r="2" /><circle cx="12" cy="12" r="2" /><circle cx="19" cy="12" r="2" /></svg>
            </button>
          ) : null}
        </div>
        </div>
        <div className="request-action accept" data-component="RequestCards">
          <button type="button" className="request-button accept" disabled={busy} onClick={() => void decide("accept")}
            aria-label={copy.acceptLabel(current)} data-component="RequestCards">
            {REFINED ? <Lucide name={copy.acceptIcon ?? "check"} size={26} stroke={2.4} />
            : <svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 12.5l4.5 4.5L19 7.5" fill="none" stroke="currentColor" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round" /></svg>}
          </button>
          <span className="request-caption" aria-hidden="true" data-component="RequestCards">{copy.accept}</span>
        </div>
      </div>
      {body ? body(current) : null}
      {REFINED ? null : position}
      {after}
      {menuAt ? <ActionsMenu label={t("requests.a11yOptions", { name: current.name })} anchor={menuAt} opener={menuAt.opener}
        onClose={() => setMenuAt(null)} actions={actions} /> : null}
    </section>
  );
}
