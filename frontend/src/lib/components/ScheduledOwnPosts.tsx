/**
 * "Your scheduled post" (owner, 23 Dec 2026): directly under the composer and above "Your latest
 * post", and at the top of the Posts tab of your own profile (only you see it). Only the next
 * scheduled post, in the same compact card as the latest post, with a clock and "Today at 19:30"
 * instead of age and place; "Show all (n)" next to the heading lists all, soonest first. A card
 * opens the post as it will look (PostCard, photos included) with Edit, Change time, Post now and
 * Delete. Nothing scheduled: no section. Native: ScheduledOwnPosts.swift.
 */
import { useId, useState } from "react";
import { t } from "#lib/i18n";
import { formatDateTime, formatTime } from "#lib/i18n/format";
import { demo } from "#lib/demo";
import { avatarSrc } from "#lib/media";
import { postMedia } from "#lib/demo-post-store";
import { deleteScheduledPost, moveScheduledPost, postScheduledNow, useScheduledPosts, type ScheduledPost } from "#lib/scheduled-posts";
import { friendlyError } from "#lib/backend/errors";
import PostCard from "./PostCard";
import PostSheet from "./PostSheet";
import { gridImageSrc, hasPostMedia } from "./PostGrid";
import { PostScheduleTime } from "./PostScheduleSheet";
import "./SectionList.css";
import "./LatestOwnPost.css";
import "./ScheduledOwnPosts.css";

const DAY = 86_400_000;
const startOfDay = (date: Date) => new Date(date.getFullYear(), date.getMonth(), date.getDate()).getTime();

/** "Today at 19:30", "Tomorrow at 09:00", "Fri, 27 Dec at 15:00" (this device's time zone). */
export function scheduledWhen(at: string, now = new Date()): string {
  const when = new Date(at);
  const days = Math.round((startOfDay(when) - startOfDay(now)) / DAY);
  const time = formatTime(at);
  if (days === 0) return t("schedule.whenToday", { time });
  if (days === 1) return t("schedule.whenTomorrow", { time });
  return t("schedule.whenDay", { day: formatDateTime(at, { weekday: "short", day: "numeric", month: "short" }), time });
}

function Clock() {
  return <svg className="scheduled-own-clock" width="12" height="12" viewBox="0 0 16 16" aria-hidden="true">
    <circle cx="8" cy="8" r="6.5" fill="none" stroke="currentColor" strokeWidth="1.5" />
    <path d="M8 4.5V8l2.5 1.6" fill="none" stroke="currentColor" strokeWidth="1.5" strokeLinecap="round" />
  </svg>;
}

function ScheduledRow({ item, onOpen }: { item: ScheduledPost; onOpen: () => void }) {
  const post = item.post;
  const media = !!post && hasPostMedia(post);
  const text = item.text.trim() || (media ? t("posts.latestPhoto") : "");
  const when = scheduledWhen(item.at);
  return <div className="latest-own-row scheduled-own-row" data-scheduled-post={item.id} data-has-media={media || undefined} data-component="ScheduledOwnPosts">
    <img className="latest-own-avatar" src={avatarSrc(demo.me)} alt="" width={47} height={47} />
    <button type="button" className="latest-own-open" onClick={onOpen}
      aria-label={t("schedule.a11yOpenScheduled", { text, when })}>
      <span className="latest-own-body">
        <span className="latest-own-text">{text}</span>
        <small className="latest-own-meta scheduled-own-meta"><Clock />{when}</small>
      </span>
      {media && post ? <span className="latest-own-thumb" data-latest-thumb>
        <img src={gridImageSrc(post)} alt="" width={47} height={47} loading="lazy" decoding="async" />
      </span> : null}
    </button>
  </div>;
}

function ScheduledDetail({ item, others, onClose }: { item: ScheduledPost; others: ScheduledPost[]; onClose: () => void }) {
  const [mode, setMode] = useState<"view" | "edit" | "time" | "delete">("view");
  const [text, setText] = useState(item.text);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const ids = useId();
  async function run(action: () => Promise<void>, close = true) {
    if (busy) return;
    setBusy(true); setError("");
    try { await action(); if (close) onClose(); else setMode("view"); }
    catch (failure) { setError(friendlyError(failure, t("schedule.saveError"))); }
    finally { setBusy(false); }
  }
  const nearby = others.map((other) => ({ id: other.id, at: other.at, text: other.text,
    thumbnail: other.post && hasPostMedia(other.post) ? gridImageSrc(other.post) : undefined }));
  return <PostSheet label={t("schedule.scheduledPost")} closeLabel={t("schedule.closeScheduled")} onClose={onClose}>
    <div className="scheduled-own-detail" data-scheduled-detail={item.id}>
      <p className="scheduled-own-when"><Clock />{scheduledWhen(item.at)}</p>
      {item.post ? <PostCard post={{ ...item.post, text: mode === "edit" ? text : item.post.text }} onAuthor={() => undefined} />
        : <p className="scheduled-own-text">{item.text}</p>}
      {mode === "edit" && <div className="scheduled-own-edit">
        <label htmlFor={`${ids}-text`} className="sr-only">{t("schedule.editText")}</label>
        <textarea id={`${ids}-text`} value={text} rows={5} onChange={(event) => setText(event.currentTarget.value)} />
        <div className="scheduled-own-actions">
          <button type="button" className="button" onClick={() => { setText(item.text); setMode("view"); }}>{t("common.cancel")}</button>
          <button type="button" className="button primary" disabled={busy || !text.trim()}
            onClick={() => void run(() => moveScheduledPost(item, item.at, text.trim()), false)}>{t("schedule.saveText")}</button>
        </div>
      </div>}
      {mode === "time" && <PostScheduleTime at={item.at} bufferNames={[]} nearby={nearby} self={item.id}
        setLabel={t("schedule.saveTime")}
        onSetTime={(at) => void run(() => moveScheduledPost(item, at), false)} onClose={() => undefined} />}
      {mode === "delete" && <div className="scheduled-own-confirm" role="alert">
        <p>{t("schedule.deleteConfirm")}</p>
        <div className="scheduled-own-actions">
          <button type="button" className="button" onClick={() => setMode("view")}>{t("common.cancel")}</button>
          <button type="button" className="button danger" disabled={busy} onClick={() => void run(() => deleteScheduledPost(item))}>{t("schedule.deleteScheduled")}</button>
        </div>
      </div>}
      {mode === "view" && <div className="scheduled-own-actions" data-scheduled-actions>
        <button type="button" className="button" onClick={() => setMode("edit")}>{t("schedule.editPost")}</button>
        <button type="button" className="button" onClick={() => setMode("time")}>{t("schedule.changeTimeButton")}</button>
        <button type="button" className="button primary" disabled={busy} onClick={() => void run(() => postScheduledNow(item))}>{t("schedule.postNow")}</button>
        <button type="button" className="button danger" onClick={() => setMode("delete")}>{t("schedule.deleteScheduled")}</button>
      </div>}
      {error && <p role="alert" className="scheduled-own-error">{error}</p>}
    </div>
  </PostSheet>;
}

export default function ScheduledOwnPosts({ enabled = true }: { enabled?: boolean }) {
  const { items } = useScheduledPosts(enabled);
  const id = useId();
  const [open, setOpen] = useState<string | null>(null);
  const [all, setAll] = useState(false);
  if (!enabled || !items.length) return null;
  const opened = items.find((item) => item.id === open);
  return <section className="latest-own-post scheduled-own-post" aria-labelledby={id} data-scheduled-own data-component="ScheduledOwnPosts">
    <header className="group-heading latest-own-heading scheduled-own-heading">
      <h2 id={id} className="group-title">{t("schedule.yourScheduledPost")}</h2>
      {items.length > 1 && <button type="button" className="text-button" onClick={() => setAll(true)} data-scheduled-all>
        {t("schedule.showAll", { count: items.length })}
      </button>}
    </header>
    <ScheduledRow item={items[0]} onOpen={() => setOpen(items[0].id)} />
    {all && items.length > 1 && !opened && <PostSheet label={t("schedule.allScheduled")} closeLabel={t("schedule.closeScheduled")} onClose={() => setAll(false)}>
      <div className="scheduled-own-list" data-scheduled-list>
        {items.map((item) => <ScheduledRow key={item.id} item={item} onOpen={() => setOpen(item.id)} />)}
      </div>
    </PostSheet>}
    {opened && <ScheduledDetail key={opened.id} item={opened} others={items.filter((item) => item.id !== opened.id)}
      onClose={() => setOpen(null)} />}
  </section>;
}

/** For tests: whether a post has media ready (thumbnail on the card). */
export const scheduledHasMedia = (item: ScheduledPost) => !!item.post && postMedia(item.post).length > 0;
