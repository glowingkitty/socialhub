/**
 * Chats banner after signing in on a new device (docs/specs/chat-history.md "New device"): offers
 * to bring the chat history here. "Choose" opens the setup; × hides it on this device. It sits in
 * the list (never over it), so the chats stay usable. Apple: `HistoryBannerView`.
 */
import "./NotificationAskCard.css";

export const HISTORY_BANNER_TEXT = "Bring your chat history to this device from another device or a backup.";

export interface HistoryBannerProps {
  onChoose: () => void;
  onClose: () => void;
}

export default function HistoryBanner({ onChoose, onClose }: HistoryBannerProps) {
  return (
    <section className="notification-ask-banner history-banner" role="region" aria-label="Chat history" data-component="HistoryBanner">
      <p>{HISTORY_BANNER_TEXT}</p>
      <button type="button" className="button primary" onClick={onChoose}>Choose</button>
      <button type="button" className="notification-ask-close" aria-label="Close chat history banner" onClick={onClose}>×</button>
    </section>
  );
}
