import { t } from "#lib/i18n";
import { channelName, isDirect, serviceName, usable, type BufferChannel, type CrosspostMode, type CrosspostProblem } from "#lib/crosspost";
import CrosspostPlatformIcon from "./CrosspostPlatformIcon";
import { attachmentNotes } from "./CrosspostPicker";
import "./BufferChannels.css";

export interface BufferChannelsProps {
  id: string;
  channels: BufferChannel[];
  /** The channels this post goes to (the saved defaults until changed here). */
  selected: string[];
  problems: Record<string, CrosspostProblem[]>;
  /** The post's attachment kinds ("image", "video"), for the per-row notes. */
  kinds: string[];
  mode?: CrosspostMode;
  /** An empty composer that isn't being written in: only the icons in one line. */
  compact: boolean;
  /** For this post only; the saved defaults stay. */
  onToggle: (channelId: string, on: boolean) => void;
  /** What Buffer gets, when it differs from the post's text (the core's buffer_text). */
  sentAs?: string;
  notes?: string[];
}

const HANDLE_AT = new Set(["mastodon", "bluesky", "instagram", "threads", "twitter"]);
/** "@ada.example.org": the account as people know it on that platform. */
export function channelHandle(channel: BufferChannel): string | undefined {
  const handle = channel.handle?.trim();
  if (!handle) return undefined;
  return HANDLE_AT.has(channel.service) && !handle.startsWith("@") ? `@${handle}` : handle;
}

/**
 * "Also posting via Buffer:" under the post composer (docs/specs/crossposting.md): one row per
 * connected account (platform icon, name, handle), so it's clear which of several profiles get
 * the post. A tap leaves an account out of (or adds it to) this post only. Problems from the
 * core's checks show on their row. Empty and not focused: just the icons of the chosen accounts.
 * Apple counterpart: BufferChannelsView.
 */
export default function BufferChannels({ id, channels, selected, problems, kinds, mode, compact, onToggle, sentAs, notes = [] }: BufferChannelsProps) {
  const choosable = channels.filter(usable);
  const blockedOf = (channel: BufferChannel) => (mode === "queue" && isDirect(channel.service))
    || (problems[channel.id] ?? []).some((problem) => problem.level === "block" && problem.constraint !== "text");
  const on = choosable.filter((channel) => selected.includes(channel.id) && !blockedOf(channel));
  if (!choosable.length) return null;
  if (compact) {
    if (!on.length) return null;
    const names = on.map((channel) => `${channelName(channel)} (${serviceName(channel.service)})`).join(", ");
    return <p className="buffer-channels-compact" id={id} data-component="BufferChannels" aria-label={t("crosspost.alsoViaCompact", { names })}>
      <span aria-hidden="true">{t("crosspost.alsoVia")}</span>
      {on.map((channel) => <span key={channel.id} className="buffer-channels-mark" title={channelName(channel)}><CrosspostPlatformIcon service={channel.service} /></span>)}
    </p>;
  }
  const attachment = attachmentNotes(choosable, selected, problems, kinds);
  return <section id={id} className="buffer-channels" aria-labelledby={`${id}-title`} data-component="BufferChannels">
    <h3 id={`${id}-title`}>{t("crosspost.alsoVia")}</h3>
    <ul>
      {choosable.map((channel) => {
        const blocked = blockedOf(channel);
        const checked = selected.includes(channel.id) && !blocked;
        const handle = channelHandle(channel);
        const issues = (problems[channel.id] ?? []).filter((problem) => checked || problem.level === "block");
        const describedBy = issues.length ? `${id}-${channel.id}-problems` : undefined;
        return <li key={channel.id} data-channel={channel.id} data-on={checked || undefined} data-blocked={blocked || undefined}>
          <button type="button" role="switch" aria-checked={checked} disabled={blocked} className="buffer-channel"
            aria-label={t("crosspost.channelRow", { name: [channelName(channel), handle].filter(Boolean).join(" "), service: serviceName(channel.service) })}
            aria-describedby={describedBy} onClick={() => onToggle(channel.id, !checked)}>
            <span className="buffer-channel-icon"><CrosspostPlatformIcon service={channel.service} /></span>
            <span className="buffer-channel-who">
              <span className="buffer-channel-name" dir="auto">{channelName(channel)}</span>
              <small dir="auto">{[handle ?? serviceName(channel.service), mode === "queue" && isDirect(channel.service) ? t("crosspost.requiredNow") : "",
                channel.account_hint ? t("crosspost.accountKeyEnding", { hint: channel.account_hint }) : ""].filter(Boolean).join(" · ")}</small>
            </span>
            <span className="buffer-channel-check" aria-hidden="true">{checked && <svg viewBox="0 0 24 24" width="14" height="14" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round"><path d="m5 12 5 5 9-10" /></svg>}</span>
          </button>
          {issues.length > 0 && <ul id={describedBy} className="crosspost-problems">
            {issues.map((problem, index) => <li key={index} data-level={problem.level}>{problem.text}</li>)}
          </ul>}
        </li>;
      })}
    </ul>
    {attachment.map((note) => <p key={note} className="buffer-channels-note" role="status">{note}</p>)}
    {sentAs && <div className="buffer-channels-sent">
      <span>{t("crosspost.sentAs")}</span>
      <p dir="auto">{sentAs}</p>
    </div>}
    {notes.map((note) => <p key={note} className="buffer-channels-note">{note}</p>)}
    <p className="buffer-channels-note">{t("crosspost.thisPostOnly")}</p>
  </section>;
}
