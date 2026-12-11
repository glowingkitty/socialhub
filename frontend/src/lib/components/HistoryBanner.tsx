/**
 * Chats banner after signing in on a new device (docs/specs/chat-history.md "New device"): offers
 * to bring the chat history here. "Choose" opens the setup; × hides it on this device. It sits in
 * the list (never over it), so the chats stay usable. Apple: `HistoryBannerView`.
 */
import { t } from "#lib/i18n";
import "./NotificationAskCard.css";

export interface HistoryBannerProps {
  onChoose: () => void;
  onClose: () => void;
}

export default function HistoryBanner({ onChoose, onClose }: HistoryBannerProps) {
  return (
    <section className="notification-ask-banner history-banner" role="region" aria-label={t("history.title")} data-component="HistoryBanner">
      <p>{t("history.bannerText")}</p>
      <button type="button" className="button primary" onClick={onChoose}>{t("history.bannerChoose")}</button>
      <button type="button" className="notification-ask-close" aria-label={t("history.bannerClose")} onClick={onClose}>×</button>
    </section>
  );
}
