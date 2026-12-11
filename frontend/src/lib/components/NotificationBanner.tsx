import { useEffect, useRef, useState, type PointerEvent } from "react";
import { useStore } from "#lib/store";
import { goto } from "#lib/router";
import { reducedMotion } from "#lib/motion";
import { BANNER_MS, banners, dismissBanner, type Banner } from "#lib/notifications";
import { t, useLanguage, type MessageKey, type MessageParams } from "#lib/i18n";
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

function Item({ banner, onOpen }: { banner: Banner; onOpen: (banner: Banner) => void }) {
  const [paused, setPaused] = useState(false);
  const [leaving, setLeaving] = useState(false);
  const node = useRef<HTMLDivElement>(null);
  const drag = useRef<{ id: number; y: number; dy: number } | null>(null);
  const remaining = useRef(BANNER_MS);

  function leave() {
    const element = node.current;
    if (!element || reducedMotion()) {
      dismissBanner(banner.id);
      return;
    }
    setLeaving(true);
    const animation = element.animate(
      [{ transform: getComputedStyle(element).transform === "none" ? "translateY(0)" : getComputedStyle(element).transform, opacity: 1 },
        { transform: "translateY(-120%)", opacity: 0 }],
      { duration: 220, easing: "cubic-bezier(.55,.06,.68,.19)", fill: "forwards" },
    );
    void animation.finished.then(() => dismissBanner(banner.id), () => dismissBanner(banner.id));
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
    setPaused(true);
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
  function up(event: PointerEvent<HTMLDivElement>) {
    const current = drag.current;
    drag.current = null;
    if (event.pointerType !== "mouse") setPaused(false);
    if (!current) return;
    if (current.dy < -32) {
      leave();
      return;
    }
    if (node.current) node.current.style.transform = "";
  }

  return (
    <div
      ref={node}
      className="notification-banner"
      data-kind={banner.kind}
      data-leaving={leaving || undefined}
      onPointerEnter={(event) => event.pointerType === "mouse" && setPaused(true)}
      onPointerLeave={(event) => event.pointerType === "mouse" && setPaused(false)}
      onPointerDown={down}
      onPointerMove={move}
      onPointerUp={up}
      onPointerCancel={up}
      onFocus={() => setPaused(true)}
      onBlur={() => setPaused(false)}
      data-component="NotificationBanner"
    >
      <button type="button" className="notification-open" onClick={() => onOpen(banner)} aria-label={banner.body ? t("notifications.a11yBannerOpenBody", { kind: label(banner.kind), title: banner.title, body: banner.body }) : t("notifications.a11yBannerOpen", { kind: label(banner.kind), title: banner.title })}>
        <span className="notification-avatar" aria-hidden="true">
          {banner.avatar ? <img src={banner.avatar} alt="" /> : <PersonIcon />}
        </span>
        <span className="notification-text">
          <small>{label(banner.kind)}</small>
          <strong>{banner.title}</strong>
          {banner.body ? <span>{banner.body}</span> : null}
        </span>
      </button>
      <button type="button" className="notification-close" aria-label={t("notifications.a11yDismiss")} onClick={leave}>
        <svg width="14" height="14" viewBox="0 0 20 20" aria-hidden="true"><path d="m5 5 10 10M15 5 5 15" stroke="currentColor" strokeWidth="2" strokeLinecap="round" /></svg>
      </button>
    </div>
  );
}

/** The top banner stack. One polite live region announces each banner once. */
export default function NotificationBanners({ list }: { list?: Banner[] }) {
  useStore();
  useLanguage();
  // Previews and tests seed the shared queue once; the app pushes through `pushBanner`.
  useState(() => {
    if (list) banners.list = list.map((banner) => ({ ...banner }));
    return null;
  });
  const shown = banners.list;
  function open(banner: Banner) {
    dismissBanner(banner.id);
    banner.onOpen?.();
    if (banner.href) void goto(banner.href);
  }
  return (
    <div className="notification-stack" aria-live="polite" aria-relevant="additions" role="region" aria-label={t("notifications.a11yRegion")} data-component="NotificationBanner">
      {shown.map((banner) => <Item key={banner.id} banner={banner} onOpen={open} />)}
    </div>
  );
}
