import { useEffect, useLayoutEffect, useRef, useState, type ButtonHTMLAttributes, type MouseEvent, type ReactNode } from "react";
import { t } from "#lib/i18n";
import { REFINED } from "#lib/refined";
import type { PublishAudience } from "#lib/backend/types";
import { channelName, isDirect, serviceName, type BufferChannel, type CrosspostMode, type CrosspostProblem } from "#lib/crosspost";
import { networkProfileUrl } from "#lib/network-profile";
import { scheduleLabel } from "#lib/post-schedule";
import { POST_TEXT_LIMIT } from "#lib/post-media-limits";
import { textOverflow, overflowAccount } from "#lib/text-overflow";
import BottomSheet from "./BottomSheet";
import { channelHandle } from "./BufferChannels";
import CrosspostPlatformIcon from "./CrosspostPlatformIcon";
import Icon from "./Icon";
import Lucide, { type LucideName } from "./Lucide";
import OverLimitField from "./OverLimitMark";
import RoundButton from "./RoundButton";
import { MapArt } from "./SheetArt";
import "./PostBox.css";

/**
 * The refined design's post box (docs/ui/refined, boards PhPub, PhPlus and S4*): what it shows.
 * All behaviour stays in PostComposer. Apple counterpart: PostBoxView (follows).
 */

/** Pressing a tool leaves the cursor in the text, so it is still there when a sheet closes. */
const keepCursor = (event: MouseEvent) => event.preventDefault();

/** Where the post's own limit is passed, in the text's UTF-16 positions. */
function ownOverflow(text: string): number | null {
  const all = [...text];
  return all.length > POST_TEXT_LIMIT ? all.slice(0, POST_TEXT_LIMIT).join("").length : null;
}

/** The text, always as tall as what it says; the part that is too long is marked inside it. */
export function PostBoxField({ text, networkText, channels, selected, problems, noteId, open, closed, onClose, children }: {
  text: string;
  /** Being written in: the open and the small box have different space around the text. */
  open: boolean;
  /** Closed with ×: one line of the text. */
  closed?: boolean;
  /** Whether the chosen networks' limits count (a post for everyone). */
  networkText: boolean;
  channels: BufferChannel[]; selected: string[]; problems: Record<string, CrosspostProblem[]>;
  noteId: string;
  /** The box is open: closing keeps the text as it is. */
  onClose?: () => void;
  children: ReactNode;
}) {
  const host = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const field = host.current?.querySelector("textarea");
    if (!field) return;
    const fit = () => {
      field.style.minHeight = "0";
      field.style.height = "0";
      const needed = field.value && !closed ? field.scrollHeight : 0;
      field.style.height = "";
      field.style.minHeight = needed ? `${needed}px` : "";
    };
    fit();
    let width = field.clientWidth;
    const resize = new ResizeObserver(() => {
      if (field.clientWidth === width) return;
      width = field.clientWidth;
      fit();
    });
    resize.observe(field);
    return () => resize.disconnect();
  }, [text, !!onClose, open, closed]);
  if (!REFINED) return <>{children}</>;
  const network = networkText ? textOverflow(channels, selected, problems) : null;
  const own = ownOverflow(text);
  const from = network && (own === null || network.from <= own) ? network.from : own;
  return <div ref={host} className="post-box-text" data-closable={onClose ? "" : undefined}>
    <OverLimitField text={text} from={from} noteId={noteId}>{children}</OverLimitField>
    {onClose && <RoundButton icon="x" label={t("composer.closeKeepsDraft")} size={36} iconSize={17} className="post-box-close" onClick={onClose} />}
  </div>;
}

/** What a closed box still holds besides its text; a tap opens it again. */
export function PostBoxKept({ media, audio, poll, linked, onOpen }: { media: number; audio: boolean; poll: boolean; linked: boolean; onOpen: () => void }) {
  const items: [LucideName, string][] = [];
  if (media) items.push(["image", t("composer.a11yAttachments")]);
  if (audio) items.push(["mic", t("composer.a11yAttachments")]);
  if (poll) items.push(["chart-column", t("posts.pollPoll")]);
  if (linked) items.push(["link", t("composer.a11yAttachments")]);
  if (!items.length) return null;
  return <button type="button" className="post-box-kept" aria-label={[...new Set(items.map(([, label]) => label))].join(", ")} onClick={onOpen}>
    {items.map(([icon]) => <span key={icon}><Lucide name={icon} size={18} />{icon === "image" && media > 1 ? media : null}</span>)}
  </button>;
}

/** One quiet line about the post (place, time, linked event) with its own ×. */
export function PostBoxLine({ icon, text, detail, label, removeLabel, disabled, onOpen, onRemove, kind }: {
  icon: LucideName; text: string; detail?: string; label: string; removeLabel: string; disabled?: boolean; kind: string;
  onOpen: () => void; onRemove: () => void;
}) {
  return <div className="post-box-line" data-line={kind}>
    <button type="button" className="post-box-line-open" aria-label={label} disabled={disabled} onMouseDown={keepCursor} onClick={onOpen}>
      <Lucide name={icon} size={17} />
      <span dir="auto">{text}{detail && <small> · {detail}</small>}</span>
    </button>
    <button type="button" className="post-box-line-remove" aria-label={removeLabel} disabled={disabled} onMouseDown={keepCursor} onClick={onRemove}>
      <Lucide name="x" size={15} />
    </button>
  </div>;
}

interface NetworkProps {
  channels: BufferChannel[]; selected: string[]; problems: Record<string, CrosspostProblem[]>; mode: CrosspostMode;
}

const blockedOn = (channel: BufferChannel, { problems, mode }: Pick<NetworkProps, "problems" | "mode">) =>
  (mode === "queue" && isDirect(channel.service)) || (problems[channel.id] ?? []).some((problem) => problem.level === "block" && problem.constraint !== "text");

/** Which of my other profiles also get this post: a tap turns one on or off for this post only. */
export function PostBoxNetworks({ id, channels, selected, problems, mode, disabled, onToggle }: NetworkProps & {
  id: string; disabled?: boolean; onToggle: (channelId: string, on: boolean) => void;
}) {
  const [tapped, setTapped] = useState("");
  const shown = channels.find((channel) => channel.id === tapped);
  const link = shown && networkProfileUrl(shown);
  const name = shown && (channelHandle(shown) ?? channelName(shown));
  const overflow = textOverflow(channels, selected, problems);
  const notes = channels.flatMap((channel) => {
    const blocked = blockedOn(channel, { problems, mode });
    if (!selected.includes(channel.id)) return [];
    const texts = (problems[channel.id] ?? []).filter((problem) => blocked ? problem.level === "block" : true).map((problem) =>
      problem.constraint === "text" && problem.over_by
        ? t("crosspost.overBy", { account: overflow?.channel.id === channel.id ? overflowAccount(channel) : serviceName(channel.service), count: problem.over_by })
        : problem.text);
    if (mode === "queue" && isDirect(channel.service)) texts.push(`${serviceName(channel.service)}: ${t("crosspost.requiredNow")}`);
    return texts.map((text) => ({ channel: channel.id, text }));
  });
  return <div className="post-box-networks" data-component="PostBoxNetworks">
    <div className="post-box-network-row" role="group" aria-label={t("crosspost.alsoVia")}>
      {channels.map((channel) => {
        const blocked = blockedOn(channel, { problems, mode });
        const on = selected.includes(channel.id) && !blocked;
        const wrong = selected.includes(channel.id) && notes.some((note) => note.channel === channel.id);
        return <button key={channel.id} type="button" role="switch" className="post-box-network" data-channel={channel.id} aria-checked={on} disabled={disabled}
          aria-label={t("crosspost.channelRow", { name: [channelName(channel), channelHandle(channel)].filter(Boolean).join(" "), service: serviceName(channel.service) })}
          aria-describedby={wrong ? `${id}-notes` : undefined} data-wrong={wrong || undefined} onMouseDown={keepCursor}
          onClick={() => { setTapped(channel.id); onToggle(channel.id, !selected.includes(channel.id)); }}>
          <CrosspostPlatformIcon service={channel.service} />
        </button>;
      })}
      {shown && (link
        ? <a className="post-box-username" href={link} target="_blank" rel="noopener noreferrer" aria-label={t("composer.openProfile", { name: name!, service: serviceName(shown.service) })}>
          <span dir="auto">{name}</span><Lucide name="external-link" size={15} /></a>
        : <span className="post-box-username"><span dir="auto">{name}</span></span>)}
    </div>
    {notes.length > 0 && <ul id={`${id}-notes`} className="post-box-notes" role="status">
      {notes.map((note, index) => <li key={index} data-note-for={note.channel}>{note.text}</li>)}
    </ul>}
  </div>;
}

export interface PostBoxAudience { value: PublishAudience; label: string; paused?: boolean }
/** Filled heart, the bottom bar's filled people, globe (boards `aud` and S4PhAudience). */
export function ReachIcon({ value, size }: { value: PublishAudience; size: number }) {
  if (value === "met") return <Icon name="people" width={size} height={size} />;
  return <Lucide name={value === "close" ? "heart" : "globe"} size={size} filled={value === "close"} />;
}
/** Close friends, Met, Everyone: from the smallest circle to the largest. */
export const byReach = (audiences: PostBoxAudience[]) => (["close", "met", "public"] as const).flatMap((value) => audiences.filter((item) => item.value === value));

/** The bottom row: +, microphone, who can see it, the place and Post. */
export function PostBoxTools({ open, audiences, audience, onAudience, onAudienceSheet, onAdd, onMic, micActive, placeLabel, placeImage, onPlace, compact, submit, disabled, micDisabled, children }: {
  /** Being written in: slightly smaller buttons, so Post fits beside them. */
  open: boolean;
  audiences: PostBoxAudience[]; audience: PublishAudience; onAudience: (value: PublishAudience) => void; onAudienceSheet: () => void;
  onAdd: () => void; onMic: () => void; micActive: boolean; micDisabled?: boolean;
  placeLabel?: string; placeImage?: string; onPlace: () => void;
  /** The chosen profiles while the box is closed: only their icons. */
  compact?: BufferChannel[];
  submit?: ({ label: string } & ButtonHTMLAttributes<HTMLButtonElement>) | null;
  disabled?: boolean;
  /** The hidden file inputs. */
  children?: ReactNode;
}) {
  const row = useRef<HTMLDivElement>(null);
  // Post always stays in the row. Where the three audience buttons don't fit beside it (a small
  // phone, large text, a long word), they become one button that opens "Who can see it?".
  const fit = () => {
    const element = row.current;
    if (!element) return;
    element.dataset.fit = "full";
    if (element.scrollWidth > element.clientWidth) element.dataset.fit = "tight";
    if (element.scrollWidth > element.clientWidth) element.dataset.fit = "small";
    if (element.scrollWidth > element.clientWidth) element.dataset.fit = "wrap";
  };
  useLayoutEffect(fit);
  useEffect(() => {
    if (!row.current) return;
    let width = 0;
    const resize = new ResizeObserver(([entry]) => {
      if (entry.contentRect.width === width) return;
      width = entry.contentRect.width;
      fit();
    });
    resize.observe(row.current);
    void document.fonts?.ready.then(fit);
    return () => resize.disconnect();
  }, []);
  const size = open ? 40 : 42;
  const current = audiences.find(({ value }) => value === audience);
  const names = compact?.map((channel) => `${channelName(channel)} (${serviceName(channel.service)})`).join(", ");
  return <div ref={row} className="post-box-tools" role="group" aria-label={t("composer.a11yTools")} data-open={open || undefined}>
    {children}
    <RoundButton icon="plus" label={t("composer.addToPost")} size={size} iconSize={21} aria-haspopup="dialog" disabled={disabled} onMouseDown={keepCursor} onClick={onAdd} />
    <RoundButton icon="mic" label={t("composer.recordAudio")} size={size} iconSize={19} aria-expanded={micActive} disabled={disabled || micDisabled} onMouseDown={keepCursor} onClick={onMic} />
    <span className="post-box-space">
      {!!compact?.length && <span className="post-box-compact" role="img" aria-label={t("crosspost.alsoViaCompact", { names: names! })}>
        {compact.map((channel) => <CrosspostPlatformIcon key={channel.id} service={channel.service} />)}
      </span>}
    </span>
    <span className="post-box-audience" role="group" aria-label={t("posts.audienceLegend")}>
      {byReach(audiences).map(({ value, label, paused }) => <button key={value} type="button" aria-pressed={audience === value} aria-label={label} title={label}
        disabled={disabled} onMouseDown={keepCursor} onClick={() => { if (paused) onAudienceSheet(); else onAudience(value); }}>
        <ReachIcon value={value} size={value === "met" ? 20 : 18} />
      </button>)}
    </span>
    <button type="button" className="round-button raised post-box-audience-one" data-component="RoundButton" style={{ width: size, height: size }} aria-haspopup="dialog" disabled={disabled}
      aria-label={t("composer.a11yAudience", { audience: current?.label ?? "" })} title={current?.label} onMouseDown={keepCursor} onClick={onAudienceSheet}><ReachIcon value={audience} size={19} /></button>
    <button type="button" className="post-box-place" data-chosen={placeLabel ? "" : undefined} style={{ width: size, height: size }} aria-haspopup="dialog" disabled={disabled}
      aria-label={placeLabel ? t("composer.a11yChangeLocation", { place: placeLabel }) : t("composer.a11yAddLocation")}
      title={placeLabel ?? t("composer.a11yAddLocation")} onMouseDown={keepCursor} onClick={onPlace}>
      {placeImage ? <img src={placeImage} alt="" /> : <MapArt />}
    </button>
    {submit && (({ label, ...button }) => <button type="submit" {...button} className="post-box-submit">{label}</button>)(submit)}
  </div>;
}

export interface PostBoxTile { icon: LucideName; label: string; disabled?: boolean; run: () => void }

/** "Add to your post": eight large tiles; anything else is a quiet line below. */
export function PostBoxAddSheet({ tiles, more = [], onClose }: { tiles: PostBoxTile[]; more?: PostBoxTile[]; onClose: () => void }) {
  // Close first: the next sheet or the file chooser then starts from the text again.
  const pick = (tile: PostBoxTile) => { onClose(); tile.run(); };
  return <BottomSheet className="post-box-add" heading={t("composer.addToPost")} tint="#6b3a26" onClose={onClose} data-component="PostBoxAddSheet">
    <div className="post-box-tiles">
      {tiles.map((tile) => <button key={tile.icon} type="button" disabled={tile.disabled} onClick={() => pick(tile)}><Lucide name={tile.icon} size={27} /><span>{tile.label}</span></button>)}
    </div>
    {more.map((tile) => <button key={tile.icon} type="button" className="post-box-more" disabled={tile.disabled} onClick={() => pick(tile)}><Lucide name={tile.icon} size={18} />{tile.label}</button>)}
  </BottomSheet>;
}

/** Three large choices in a sheet; the chosen one is filled. */
export function PostBoxChoices({ label, choices }: { label: string; choices: { key: string; icon: ReactNode; label: string; on: boolean; disabled?: boolean; choose: () => void }[] }) {
  return <div className="post-box-choices" role="group" aria-label={label}>
    {choices.map((choice) => <button key={choice.key} type="button" aria-pressed={choice.on} disabled={choice.disabled} onClick={choice.choose}>
      {choice.icon}<span>{choice.label}</span>
    </button>)}
  </div>;
}

export const timeLine = (at: string) => t("schedule.scheduledFor", { when: scheduleLabel(at) });
