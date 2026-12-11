import type { MentionCandidate } from "#lib/chat-mentions";
import MentionIcon from "./MentionIcon";
import { t } from "#lib/i18n";
import "./MentionPicker.css";

interface Props {
  id: string;
  query: string;
  spaces: MentionCandidate[];
  events: MentionCandidate[];
  projects?: MentionCandidate[];
  /** Index into [...spaces, ...events] of the highlighted row (keyboard). */
  active: number;
  onPick: (candidate: MentionCandidate) => void;
  onHover: (index: number) => void;
}

/**
 * The "@" picker above the chat composer (docs/specs/chat-mentions.md): spaces and events in two
 * sections, yours first. The field keeps focus; arrows move, Enter or Tab picks, Escape closes.
 */
export default function MentionPicker({ id, query, spaces, events, projects = [], active, onPick, onHover }: Props) {
  const sections = [
    { title: t("common.spaces"), kind: "space" as const, items: spaces, offset: 0 },
    { title: t("common.events"), kind: "event" as const, items: events, offset: spaces.length },
    { title: t("events.projects"), kind: "project" as const, items: projects, offset: spaces.length + events.length },
  ];
  const empty = sections.every((section) => !section.items.length);
  return (
    <div className="mention-picker" id={id} role="listbox" aria-label={t("chats.a11yMentionPicker")} data-component="MentionPicker">
      {empty ? (
        <p className="mention-empty" role="status" data-component="MentionPicker">
          {query.trim() ? t("chats.mentionNoMatch", { query: query.trim() }) : t("chats.mentionNone")}
        </p>
      ) : sections.map((section) => section.items.length ? (
        <div className="mention-section" role="group" aria-label={section.title} key={section.kind} data-component="MentionPicker">
          <h3 className="mention-heading" aria-hidden="true" data-component="MentionPicker">
            <MentionIcon kind={section.kind} />{section.title}
          </h3>
          {section.items.map((candidate, index) => {
            const at = section.offset + index;
            return (
              <div
                key={candidate.mention.id}
                id={`${id}-${at}`}
                role="option"
                aria-selected={at === active}
                className={["mention-option", candidate.past ? "past" : ""].filter(Boolean).join(" ")}
                data-kind={candidate.mention.kind}
                // Keep the caret in the field while choosing.
                onMouseDown={(event) => event.preventDefault()}
                onPointerEnter={(event) => { if (event.pointerType === "mouse") onHover(at); }}
                onClick={() => onPick(candidate)}
                data-component="MentionPicker"
              >
                <span className="mention-mark" data-component="MentionPicker"><MentionIcon kind={candidate.mention.kind} /></span>
                <span className="mention-text" data-component="MentionPicker">
                  <span className="mention-name" dir="auto">{candidate.mention.name}</span>
                  {candidate.detail && <span className="mention-detail" dir="auto">{candidate.detail}</span>}
                </span>
                {candidate.badge && <span className={["mention-badge", candidate.past ? "past" : ""].filter(Boolean).join(" ")} data-component="MentionPicker">{candidate.badge}</span>}
              </div>
            );
          })}
        </div>
      ) : null)}
    </div>
  );
}
