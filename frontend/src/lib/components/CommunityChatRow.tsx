import { useId, useState, type ReactNode } from "react";
import { t } from "#lib/i18n";
import Icon from "./Icon";
import "./CommunityChatRow.css";

interface Props {
  title: string;
  unread: number;
  initialExpanded?: boolean;
  children: ReactNode;
}

export default function CommunityChatRow({ title, unread, initialExpanded = false, children }: Props) {
  const channels = useId();
  const [expanded, setExpanded] = useState(initialExpanded);
  return (
    <div className="community-chat-row">
      <button type="button" aria-expanded={expanded} aria-controls={channels} onClick={() => setExpanded(!expanded)}>
        <span className="community-chat-icon" aria-hidden="true"><Icon name="people" width={26} height={26} /></span>
        <span className="community-chat-title">{title}</span>
        {unread > 0 && <span className="community-chat-unread" aria-label={t("chats.a11yRowUnread", { count: unread })}>{unread}</span>}
        <span className="community-chat-chevron" aria-hidden="true" />
      </button>
      <div id={channels} className="community-chat-channels" hidden={!expanded}>
        {expanded && children}
      </div>
    </div>
  );
}
