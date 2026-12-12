import { t } from "#lib/i18n";
/** Buffer destinations inside the public audience selector. */
import { channelName, isDirect, serviceName, usable, type BufferChannel, type CrosspostProblem, type CrosspostMode } from "#lib/crosspost";
import ComposerCrosspostIcon from "./ComposerCrosspostIcon";
import "./CrosspostPicker.css";

export interface CrosspostPickerProps {
  id: string;
  channels: BufferChannel[];
  selected: string[];
  kinds: string[];
  problems: Record<string, CrosspostProblem[]>;
  mode?: CrosspostMode;
  onToggle: (channelId: string, on: boolean) => void;
}

export default function CrosspostPicker({ id, channels, selected, kinds, problems, mode, onToggle }: CrosspostPickerProps) {
  const choosable = channels.filter(usable);
  return (
    <div id={id} className="crosspost-picker" role="group" aria-labelledby={`${id}-title`} data-component="CrosspostPicker">
      <h3 id={`${id}-title`}>{t("crosspost.pickerHeading")}</h3>
      {choosable.length ? <ul>
        {choosable.map((channel) => {
          const on = selected.includes(channel.id);
          const all = problems[channel.id] ?? [];
          const queueBlocked = mode === "queue" && isDirect(channel.service);
          const blocked = queueBlocked || all.some((p) => p.level === "block" && p.constraint !== "text");
          const attachment = all.find((problem) => problem.attachment !== undefined);
          const list = on ? all.filter((p) => p.level !== "block" || (!attachment && p.constraint !== "text")) : [];
          const note = on && attachment ? incompatibility(channel, attachment, kinds) : "";
          return (
            <li key={channel.id} data-channel={channel.id} data-blocked={blocked || undefined}>
              <label className="crosspost-channel">
                <input type="checkbox" checked={on && !blocked} disabled={blocked} onChange={(event) => onToggle(channel.id, event.currentTarget.checked)}
                  aria-describedby={list.length || note ? `${id}-${channel.id}-problems` : undefined} />
                <ComposerCrosspostIcon service={channel.service} />
                <span className="crosspost-name">{channelName(channel)}<small>{serviceName(channel.service)}{queueBlocked ? " · " + t("crosspost.requiredNow") : ""}{channel.account_hint ? " · " + t("crosspost.accountKeyEnding", { hint: channel.account_hint }) : ""}</small></span>
              </label>
              {list.length || note ? <ul id={`${id}-${channel.id}-problems`} className="crosspost-problems">
                {note && <li data-level="block">{note}</li>}
                {list.map((problem, index) => <li key={index} data-level={problem.level}>
                  {problem.text}
                </li>)}
              </ul> : null}
            </li>
          );
        })}
      </ul> : <p className="crosspost-empty" role="status">{t("crosspost.pickerEmpty")}</p>}
    </div>
  );
}


/** A platform turns back on when the user removes the incompatible file. */
export function attachmentNotes(
  channels: BufferChannel[],
  selected: string[],
  problems: Record<string, CrosspostProblem[]>,
  kinds: string[],
): string[] {
  return channels.filter((channel) => selected.includes(channel.id)).flatMap((channel) => {
    const issue = problems[channel.id]?.find((problem) => problem.attachment !== undefined);
    return issue ? [incompatibility(channel, issue, kinds)] : [];
  });
}

function incompatibility(channel: BufferChannel, issue: CrosspostProblem, kinds: string[]): string {
  const index = issue.attachment!;
  const service = serviceName(channel.service);
  return kinds[index] === "video"
    ? t("crosspost.turnedOffVideo", { service, problem: issue.text })
    : t("crosspost.turnedOffPhoto", { service, problem: issue.text, number: index + 1 });
}
