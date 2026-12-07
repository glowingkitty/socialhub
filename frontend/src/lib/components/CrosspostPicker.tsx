/** Buffer destinations inside the public audience selector. */
import { channelName, serviceName, usable, type BufferChannel, type CrosspostMode, type CrosspostProblem } from "#lib/crosspost";
import { ServiceBadge } from "./BufferSettings";
import "./CrosspostPicker.css";

export interface CrosspostPickerProps {
  id: string;
  channels: BufferChannel[];
  selected: string[];
  mode: CrosspostMode;
  problems: Record<string, CrosspostProblem[]>;
  onToggle: (channelId: string, on: boolean) => void;
  onMode: (mode: CrosspostMode) => void;
  onDone: () => void;
}

export default function CrosspostPicker({ id, channels, selected, mode, problems, onToggle, onMode, onDone }: CrosspostPickerProps) {
  const choosable = channels.filter(usable);
  return (
    <div id={id} className="crosspost-picker" role="group" aria-label="Also post to" data-component="CrosspostPicker">
      {choosable.length ? <ul>
        {choosable.map((channel) => {
          const on = selected.includes(channel.id);
          const all = problems[channel.id] ?? [];
          const blocked = all.some((p) => p.level === "block" && p.constraint !== "text");
          const list = on ? all.filter((p) => p.attachment === undefined && p.constraint !== "text") : [];
          return (
            <li key={channel.id} data-channel={channel.id} data-blocked={blocked || undefined}>
              <label className="crosspost-channel">
                <input type="checkbox" checked={on && !blocked} disabled={blocked} onChange={(event) => onToggle(channel.id, event.currentTarget.checked)}
                  aria-describedby={list.length ? `${id}-${channel.id}-problems` : undefined} />
                <ServiceBadge service={channel.service} />
                <span className="crosspost-name">{channelName(channel)}<small>{serviceName(channel.service)}</small></span>
              </label>
              {list.length ? <ul id={`${id}-${channel.id}-problems`} className="crosspost-problems">
                {list.map((problem, index) => <li key={index} data-level={problem.level}>
                  {problem.text}
                </li>)}
              </ul> : null}
            </li>
          );
        })}
      </ul> : <p className="crosspost-empty" role="status">No Buffer channels SocialHub can post to. Add them in Buffer, then refresh in Settings → Connected accounts.</p>}
      <div className="crosspost-mode" role="radiogroup" aria-label="When Buffer publishes">
        {([["now", "Post now"], ["queue", "Add to queue"]] as const).map(([value, label]) => (
          <button key={value} type="button" role="radio" aria-checked={mode === value} onClick={() => onMode(value)}>{label}</button>
        ))}
        <button type="button" className="crosspost-done" onClick={onDone}>Done</button>
      </div>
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
    if (!issue || issue.attachment === undefined) return [];
    const kind = kinds[issue.attachment] === "video" ? "the video" : `photo ${issue.attachment + 1}`;
    return [`${serviceName(channel.service)} turned off: ${issue.text}. Remove ${kind} to post there too.`];
  });
}
