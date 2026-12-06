/**
 * Chats banner (docs/specs/notification-permission.md): in the chat list while the explanation
 * card was answered and notifications aren't on. "Turn on" does what the reminder card's
 * primary does; × hides it for good on this device. Apple: `NotificationAskBannerView`.
 */
import { BellMark } from "./NotificationAskCard";
import { BANNER_TEXT } from "#lib/notification-ask";
import "./NotificationAskCard.css";

export interface NotificationAskBannerProps {
  onTurnOn: () => void;
  onClose: () => void;
}

export default function NotificationAskBanner({ onTurnOn, onClose }: NotificationAskBannerProps) {
  return (
    <section className="notification-ask-banner" role="region" aria-label="Notifications are off" data-component="NotificationAskBanner">
      <span className="notification-ask-icon"><BellMark /></span>
      <p>{BANNER_TEXT}</p>
      <button type="button" className="button primary" onClick={onTurnOn}>Turn on</button>
      <button type="button" className="notification-ask-close" aria-label="Close notification banner" onClick={onClose}>×</button>
    </section>
  );
}
