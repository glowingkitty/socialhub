/**
 * The in-context notification ask (docs/specs/notification-permission.md): the explanation card
 * (first time) or the reminder card (another moment kind, after "Not now"). A small floating
 * card with a bell, the moment's title, one line of explanation, the primary ("Turn on
 * notifications" or "Turn on in Settings") and "Not now". Escape is "Not now".
 * Apple: `NotificationAskCardView`. AppShell shows it (lib/notification-ask-flow.ts).
 */
import { useEffect, useId } from "react";
import { t, useLanguage } from "#lib/i18n";
import "./NotificationAskCard.css";

export interface NotificationAskCardProps {
  kind: "explain" | "remind";
  title: string;
  body: string;
  primaryLabel: string;
  onPrimary: () => void;
  onDismiss: () => void;
  /** Previews: in the page flow instead of floating at the top. */
  inline?: boolean;
}

export function BellMark() {
  return (
    <svg viewBox="0 0 24 24" width="22" height="22" aria-hidden="true" focusable="false" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round">
      <path d="M6 16.5V11a6 6 0 0 1 12 0v5.5l1.5 1.5h-15zM10 20.5a2.2 2.2 0 0 0 4 0" />
    </svg>
  );
}

export default function NotificationAskCard({ kind, title, body, primaryLabel, onPrimary, onDismiss, inline = false }: NotificationAskCardProps) {
  const id = useId();
  useLanguage();
  useEffect(() => {
    // Escape is "Not now" wherever the focus is (the card doesn't take the focus from the composer).
    const escape = (event: KeyboardEvent) => {
      if (event.key !== "Escape" || event.defaultPrevented) return;
      event.preventDefault();
      event.stopPropagation();
      onDismiss();
    };
    window.addEventListener("keydown", escape, true);
    return () => window.removeEventListener("keydown", escape, true);
  }, [onDismiss]);
  return (
    <section className="notification-ask" data-kind={kind} data-inline={inline || undefined} role="dialog" aria-modal="false"
      aria-labelledby={`${id}-title`} aria-describedby={`${id}-body`} data-component="NotificationAskCard">
      <span className="notification-ask-icon"><BellMark /></span>
      <div className="notification-ask-text">
        <h2 id={`${id}-title`}>{title}</h2>
        <p id={`${id}-body`}>{body}</p>
      </div>
      <div className="notification-ask-actions">
        <button type="button" className="button outline" onClick={onDismiss}>{t("notifications.askNotNow")}</button>
        <button type="button" className="button primary" onClick={onPrimary}>{primaryLabel}</button>
      </div>
    </section>
  );
}
