import { t } from "#lib/i18n";
import "./ChatListSkeleton.css";

interface Props {
  /** Rows drawn; about one screen's worth. */
  rows?: number;
}

/**
 * The chat list while the first sync runs and this device has no cached list yet
 * (docs/specs/chat-list.md). Never "No chats": that shows only once a sync confirmed it.
 */
export default function ChatListSkeleton({ rows = 6 }: Props) {
  return (
    <div className="chat-skeleton" role="status" aria-live="polite" aria-busy="true" data-component="ChatListSkeleton">
      <span className="chat-skeleton-label" data-component="ChatListSkeleton">{t("chats.loadingChats")}</span>
      {Array.from({ length: rows }, (_, index) => (
        <div key={index} className="chat-skeleton-row" aria-hidden="true" data-component="ChatListSkeleton">
          <span className="chat-skeleton-portrait" data-component="ChatListSkeleton" />
          <span className="chat-skeleton-copy" data-component="ChatListSkeleton">
            <span className="chat-skeleton-line name" style={{ width: `${44 + ((index * 17) % 30)}%` }} data-component="ChatListSkeleton" />
            <span className="chat-skeleton-line" style={{ width: `${62 + ((index * 23) % 30)}%` }} data-component="ChatListSkeleton" />
          </span>
        </div>
      ))}
    </div>
  );
}
