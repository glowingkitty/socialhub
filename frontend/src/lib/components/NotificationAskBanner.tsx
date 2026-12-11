/**
 * Chats banner (docs/specs/notification-permission.md): in the chat list while the explanation
 * card was answered and notifications aren't on. "Turn on" does what the reminder card's
 * primary does; × hides it for good on this device. Apple: `NotificationAskBannerView`.
 */
import { BellMark } from "./NotificationAskCard";
import { bannerText } from "#lib/notification-ask-flow";
import { t, useLanguage } from "#lib/i18n";
import "./NotificationAskCard.css";

export interface NotificationAskBannerProps {
  onTurnOn: () => void;
  onClose: () => void;
}

export default function NotificationAskBanner({ onTurnOn, onClose }: NotificationAskBannerProps) {
  useLanguage();
  return (
    <section className="notification-ask-banner" role="region" aria-label={t("notifications.askBannerLabel")} data-component="NotificationAskBanner">
      <span className="notification-ask-icon"><BellMark /></span>
      <p>{bannerText()}</p>
      <button type="button" className="button primary" onClick={onTurnOn}>{t("notifications.askBannerTurnOn")}</button>
      <button type="button" className="notification-ask-close" aria-label={t("notifications.a11yCloseAskBanner")} onClick={onClose}>×</button>{/* i18n-ignore */}
    </section>
  );
}
