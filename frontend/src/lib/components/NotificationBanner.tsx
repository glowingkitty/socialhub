import { useCallback, useEffect, useRef, useState, type FocusEvent, type PointerEvent } from "react";
import { useStore } from "#lib/store";
import { goto } from "#lib/router";
import { reducedMotion } from "#lib/motion";
import { BANNER_MS, banners, dismissBanner, type Banner } from "#lib/notifications";
import { t, useLanguage, type MessageKey, type MessageParams } from "#lib/i18n";
import { formatNumber } from "#lib/i18n/format";
import PersonIcon from "./PersonIcon";
import "./NotificationBanner.css";

/** Keys of messages without placeholders. */
type PlainKey = { [K in MessageKey]: MessageParams[K] extends undefined ? K : never }[MessageKey];
const LABELS: Record<Banner["kind"], PlainKey> = {
  request: "notifications.kindRequest",
  "message-request": "notifications.kindMessageRequest",
  accepted: "notifications.kindAccepted",
  message: "notifications.newMessage",
  moderation: "notifications.kindModeration",
};
const label = (kind: Banner["kind"]) => t(LABELS[kind]);

interface ItemProps {
  banner: Banner;
  count: number;
  onOpen: (banner: Banner) => void;
  onDismiss: (id: string) => void;
}

function Item({ banner, count, onOpen, onDismiss }: ItemProps) {
  const [hovering, setHovering] = useState(false);
  const [touching, setTouching] = useState(false);
  const [focused, setFocused] = useState(false);
  const paused = hovering || touching || focused;
  const [leaving, setLeaving] = useState(false);
  const node = useRef<HTMLDivElement>(null);
  const drag = useRef<{ id: number; y: number; dy: number } | null>(null);
  const remaining = useRef(BANNER_MS);
  const leavingRef = useRef(false);

  function leave() {
    if (leavingRef.current) return;
    leavingRef.current = true;
    const element = node.current;
    if (!element || reducedMotion()) {
      onDismiss(banner.id);
      return;
    }
    setLeaving(true);
    const animation = element.animate(
      [{ transform: getComputedStyle(element).transform === "none" ? "translateY(0)" : getComputedStyle(element).transform, opacity: 1 },
        { transform: "translateY(-120%)", opacity: 0 }],
      { duration: 220, easing: "cubic-bezier(.55,.06,.68,.19)", fill: "forwards" },
    );
    void animation.finished.then(() => onDismiss(banner.id), () => onDismiss(banner.id));
  }

  // Auto-dismiss; hovering, touching or focusing the banner pauses the countdown.
  useEffect(() => {
    if (paused || leaving) return;
    const started = performance.now();
    const timer = setTimeout(leave, remaining.current);
    return () => {
      clearTimeout(timer);
      remaining.current = Math.max(1200, remaining.current - (performance.now() - started));
    };
  }, [paused, leaving]);

  useEffect(() => {
    const element = node.current;
    if (!element || reducedMotion()) return;
    element.animate(
      [{ transform: "translateY(-120%)", opacity: 0 }, { transform: "translateY(0)", opacity: 1 }],
      { duration: 280, easing: "cubic-bezier(.215,.61,.355,1)" },
    );
  }, []);

  function down(event: PointerEvent<HTMLDivElement>) {
    if (drag.current || !event.isPrimary || event.button !== 0) return;
    setTouching(true);
    drag.current = { id: event.pointerId, y: event.clientY, dy: 0 };
  }
  function move(event: PointerEvent<HTMLDivElement>) {
    const current = drag.current;
    if (!current || current.id !== event.pointerId) return;
    current.dy = Math.min(0, event.clientY - current.y);
    // Capture only once it is a drag, so a plain tap still clicks the inner button.
    if (current.dy < -6 && !event.currentTarget.hasPointerCapture(event.pointerId)) event.currentTarget.setPointerCapture(event.pointerId);
    if (node.current) node.current.style.transform = `translateY(${current.dy}px)`;
  }
  function endDrag(event: PointerEvent<HTMLDivElement>, cancelled = false) {
    const current = drag.current;
    if (!current || current.id !== event.pointerId) return;
    drag.current = null;
    setTouching(false);
    if (!cancelled && current.dy < -32) {
      leave();
      return;
    }
    if (node.current) node.current.style.transform = "";
  }

  function focus(event: FocusEvent<HTMLDivElement>) {
    setFocused(event.target.matches(":focus-visible"));
  }

  return (
    <div
      ref={node}
      className="notification-banner"
      data-kind={banner.kind}
      data-leaving={leaving || undefined}
      onPointerEnter={(event) => { if (event.pointerType === "mouse") setHovering(true); }}
      onPointerLeave={(event) => {
        if (event.pointerType === "mouse") setHovering(false);
        if (!event.currentTarget.hasPointerCapture(event.pointerId)) endDrag(event, true);
      }}
      onPointerDown={down}
      onPointerMove={move}
      onPointerUp={endDrag}
      onPointerCancel={(event) => endDrag(event, true)}
      onLostPointerCapture={(event) => endDrag(event, true)}
      onFocus={focus}
      onBlur={() => setFocused(false)}
      data-component="NotificationBanner"
    >
      <button type="button" className="notification-open" onClick={() => { if (!leavingRef.current) onOpen(banner); }} aria-label={banner.body ? t("notifications.a11yBannerOpenBody", { kind: label(banner.kind), title: banner.title, body: banner.body }) : t("notifications.a11yBannerOpen", { kind: label(banner.kind), title: banner.title })}>
        <span className="notification-avatar" aria-hidden="true">
          {banner.avatar ? <img src={banner.avatar} alt="" /> : <PersonIcon />}
        </span>
        <span className="notification-text">
          <small>{label(banner.kind)}</small>
          <strong>{banner.title}</strong>
          {banner.body ? <span>{banner.body}</span> : null}
        </span>
      </button>
      {count > 1 && <span className="notification-count" aria-label={t("notifications.a11yStackCount", { count })}>{formatNumber(count)}</span>}
      <button type="button" className="notification-close" aria-label={t("notifications.a11yDismiss")} onClick={leave}>
        <svg width="14" height="14" viewBox="0 0 20 20" aria-hidden="true"><path d="m5 5 10 10M15 5 5 15" stroke="currentColor" strokeWidth="2" strokeLinecap="round" /></svg>
      </button>
    </div>
  );
}

function Front(props: ItemProps) {
  const { banner, onDismiss } = props;
  const [claimed, setClaimed] = useState(!banner.claim);
  const pending = useRef<Promise<boolean> | undefined>(undefined);

  useEffect(() => {
    const claim = banner.claim;
    if (!claim || claimed) return;
    let active = true;
    let retry: ReturnType<typeof setTimeout>;
    function check(claim: () => Promise<boolean>) {
      pending.current ??= claim();
      void pending.current.then((success) => {
        if (!active) return;
        if (success) setClaimed(true);
        else onDismiss(banner.id);
      }, () => {
        if (!active) return;
        pending.current = undefined;
        retry = setTimeout(() => check(claim), 3000);
      });
    }
    check(claim);
    return () => {
      active = false;
      clearTimeout(retry);
    };
  }, [banner, claimed, onDismiss]);

  if (!claimed) return null;
  return <>
    {props.count > 2 && <div className="notification-peek" data-depth="2" aria-hidden="true" />}
    {props.count > 1 && <div className="notification-peek" data-depth="1" aria-hidden="true" />}
    <Item {...props} />
  </>;
}

/** The top banner stack. One polite live region announces each banner once. */
export default function NotificationBanners({ list }: { list?: Banner[] }) {
  useStore();
  useLanguage();
  const [preview, setPreview] = useState(list);
  const shown = preview ?? banners.list;
  const front = shown[0];

  const isPreview = preview !== undefined;
  const dismiss = useCallback((id: string) => {
    if (isPreview) setPreview((current) => current?.filter((banner) => banner.id !== id));
    else dismissBanner(id);
  }, [isPreview]);

  function open(banner: Banner) {
    dismiss(banner.id);
    banner.onOpen?.();
    if (banner.href) void goto(banner.href);
  }

  return (
    <div className="notification-stack" aria-live="polite" aria-relevant="additions" role="region" aria-label={t("notifications.a11yRegion")} data-component="NotificationBanner">
      {front && <Front key={front.id} banner={front} count={shown.length} onOpen={open} onDismiss={dismiss} />}
    </div>
  );
}
