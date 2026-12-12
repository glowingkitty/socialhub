import { useId, useState, type ReactNode } from "react";
import { t } from "#lib/i18n";
import Icon from "./Icon";
import "./CommunityChatRow.css";

interface Props {
  title: string;
  unread: number;
  initialExpanded?: boolean;
  children: ReactNode;
  onOpen?: () => void;
  photo?: string;
  lastActivity?: string;
  time?: string;
}

export default function CommunityChatRow({ title, unread, initialExpanded = false, children, onOpen, photo, lastActivity, time }: Props) {
  const channels = useId();
  const [expanded, setExpanded] = useState(initialExpanded);
  return (
    <div className="community-chat-row">
      <button type="button" aria-expanded={onOpen ? undefined : expanded} aria-controls={onOpen ? undefined : channels} onClick={onOpen ?? (() => setExpanded(!expanded))}>
        <span className="community-chat-icon" aria-hidden="true">{photo ? <img src={photo} alt="" /> : <Icon name="people" width={26} height={26} />}</span>
        <span className="community-chat-title">{title}{lastActivity && <small>{lastActivity}</small>}</span>
        {time && <time className="community-chat-time">{time}</time>}
        {unread > 0 && <span className="community-chat-unread" aria-label={t("chats.a11yRowUnread", { count: unread })}>{unread}</span>}
        <span className="community-chat-chevron" aria-hidden="true" />
      </button>
      <div id={channels} className="community-chat-channels" hidden={!expanded}>
        {expanded && children}
      </div>
    </div>
  );
}
