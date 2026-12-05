/**
 * The composer's "Also post to…" (docs/specs/crossposting.md): a compact picker of the Buffer
 * channels SocialHub can post to, "Post now" or "Add to queue", and per channel what the
 * platform would refuse (from the shared core's check) before anything is sent. Channels with a
 * blocking problem are skipped when posting. Only for public posts; the composer disables the
 * button with a reason for met and close-friends posts.
 * Native: CrosspostPickerView.swift.
 */
import { channelName, serviceName, usable, type BufferChannel, type CrosspostMode, type CrosspostProblem } from "#lib/crosspost";
import { ServiceBadge } from "./BufferSettings";
import "./CrosspostPicker.css";

/** Original line icon: a post with an arrow leaving it. */
export function CrosspostIcon() {
  return (
    <svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true" focusable="false">
      <path d="M13 4.5H6.5a2 2 0 0 0-2 2v11a2 2 0 0 0 2 2h11a2 2 0 0 0 2-2V11M15 3.5h5.5V9M20.5 3.5 11 13" fill="none"
        stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}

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
      <p className="crosspost-head">Also post to, through Buffer</p>
      {choosable.length ? <ul>
        {choosable.map((channel) => {
          const on = selected.includes(channel.id);
          const list = on ? problems[channel.id] ?? [] : [];
          const blocked = list.some((p) => p.level === "block");
          return (
            <li key={channel.id} data-channel={channel.id} data-blocked={blocked || undefined}>
              <label className="crosspost-channel">
                <input type="checkbox" checked={on} onChange={(event) => onToggle(channel.id, event.currentTarget.checked)}
                  aria-describedby={list.length ? `${id}-${channel.id}-problems` : undefined} />
                <ServiceBadge service={channel.service} />
                <span className="crosspost-name">{channelName(channel)}<small>{serviceName(channel.service)}</small></span>
              </label>
              {list.length ? <ul id={`${id}-${channel.id}-problems`} className="crosspost-problems">
                {list.map((problem, index) => <li key={index} data-level={problem.level}>
                  {problem.level === "block" ? <strong>Won’t be sent: </strong> : null}{problem.text}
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
      <p className="crosspost-note">Buffer gets the post’s text and its photos or video and publishes them under each platform’s rules.</p>
    </div>
  );
}

/** The line under the composer's tools: where this public post also goes. */
export function crosspostSummary(channels: BufferChannel[], selected: string[], problems: Record<string, CrosspostProblem[]>, mode: CrosspostMode) {
  const chosen = channels.filter((c) => selected.includes(c.id));
  const sending = chosen.filter((c) => !(problems[c.id] ?? []).some((p) => p.level === "block"));
  const skipped = chosen.length - sending.length;
  if (!chosen.length) return "";
  const names = sending.map((c) => serviceName(c.service)).join(", ");
  const head = sending.length ? `Also posting to ${names} via Buffer${mode === "queue" ? " (queue)" : ""}.` : "";
  return [head, skipped ? `${skipped} ${skipped === 1 ? "channel" : "channels"} will be skipped: see Also post to.` : ""].filter(Boolean).join(" ");
}
