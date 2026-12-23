import { mentionParts, mentionsInText } from "#lib/chat-mentions";
import { t } from "#lib/i18n";
import type { MessageMention } from "#lib/types";
import "./MentionText.css";

/**
 * Text people wrote with its "@" mentions as links (the chat bubble's `.mention-inline`, same
 * `mentionParts`). Apple counterpart: MentionText in MentionSuggestions.swift.
 */
export default function MentionText({ text, mentions, onOpen, className }: {
  text: string;
  mentions: MessageMention[];
  onOpen: (mention: MessageMention) => void;
  className?: string;
}) {
  const named = mentionsInText(text, mentions);
  const label = { space: "chats.a11yOpenSpace", event: "chats.a11yOpenEvent", project: "chats.a11yOpenProject" } as const;
  return <p className={className} data-component="MentionText">
    {mentionParts(text, named).map((run, index) => run.mention
      ? <button key={index} type="button" className="mention-inline" data-component="MentionText"
          aria-label={t(label[run.mention.kind], { name: run.mention.name })}
          onClick={() => onOpen(run.mention!)}>{run.text}</button>
      : <span key={index}>{run.text}</span>)}
  </p>;
}
