import { useId, useState } from "react";
import MessageSchedule from "./MessageSchedule";
import { t } from "#lib/i18n";
import { REFINED } from "#lib/refined";
import { MainButton } from "./ActionRow";
import Lucide from "./Lucide";
import { PostBoxChoices } from "./PostBox";
import { SkyArt } from "./SheetArt";
import type { MessageSchedules } from "#lib/scheduled-messages";
import { clampScheduleTime, dayFull, defaultScheduleTime, joinLocal, scheduleCollision, scheduleLabel, splitLocal, suggestedTimes, type NearbyPost } from "#lib/post-schedule";
import { formatTime } from "#lib/i18n/format";
import "./PostScheduleSheet.css";

export interface PostScheduleSheetProps {
  schedules: MessageSchedules;
  /** A draft to schedule: "Schedule this post" with date and time above the list. Without: only the list. */
  canSchedule: boolean;
  /** The time chosen earlier for this draft (ISO), if any. */
  at: string | null;
  /** The Buffer accounts this post also goes to; Buffer is scheduled for the same time. */
  bufferNames: string[];
  onSetTime: (at: string) => void;
  onClose: () => void;
  /** Your own posts: scheduled, and published today (compared on this device). */
  nearby?: NearbyPost[];
  /** The post being moved: it never collides with itself. */
  self?: string;
  /** This post's audience and Buffer accounts, to say when the other one goes elsewhere. */
  audience?: string;
  channels?: string[];
  /** The plan's posts a day for this audience; a full day is said when the date is picked. */
  dayLimit?: number | null;
  onOpenPost?: (id: string) => void;
}

/** Where a nearby post goes, when that differs from this one. */
function elsewhere(other: NearbyPost, audience?: string, channels: string[] = []): string | null {
  const sameAudience = !other.audience || !audience || other.audience === audience;
  const theirs = [...(other.channels ?? [])].sort().join(",");
  const sameChannels = other.channels === undefined || theirs === [...channels].sort().join(",");
  if (sameAudience && sameChannels) return null;
  if (sameAudience) return t("schedule.collisionChannels");
  return other.audience === "public" ? t("schedule.collisionPublic") : other.audience === "close" ? t("schedule.collisionClose") : t("schedule.collisionMet");
}

/**
 * The one schedule sheet of the post composer (docs/specs/posting.md "Scheduling"): opened by the
 * clock button, by press-and-hold on Post and by "Scheduled posts" in the + menu. On top
 * "Schedule this post" with date and time, below it "Upcoming" with the scheduled posts (edit,
 * cancel). Setting a time doesn't post yet: the time shows as a card above Post, which becomes
 * "Schedule". Apple counterpart: PostScheduleSheet.swift.
 */
export default function PostScheduleSheet({ schedules, canSchedule, at, bufferNames, onSetTime, onClose, nearby = [], self, audience, channels, dayLimit, onOpenPost }: PostScheduleSheetProps) {
  const ids = useId();
  const suggested = suggestedTimes(new Date());
  const [value, setValue] = useState(() => splitLocal(at ? new Date(at) : REFINED ? suggested.tonight ?? suggested.tomorrow : defaultScheduleTime(new Date())));
  /** Refined: date and time fields only after "Pick a time" (or when the time is no suggestion). */
  const [picking, setPicking] = useState(false);
  const [error, setError] = useState("");
  const now = new Date();
  const limits = { min: splitLocal(now).date, max: splitLocal(new Date(now.getTime() + 30 * 86_400_000)).date };

  const chosen = joinLocal(value);
  const collision = chosen ? scheduleCollision(chosen, nearby, now, self) : null;
  const full = chosen ? dayFull(chosen, nearby, dayLimit, self) : false;

  function set() {
    const chosen = joinLocal(value);
    if (!chosen || !clampScheduleTime(chosen, new Date())) {
      setError(t("schedule.dateRange"));
      return;
    }
    onSetTime(chosen.toISOString());
    onClose();
  }

  const same = (time: Date | null) => !!time && joinLocal(value)?.getTime() === time.getTime();
  const tonight = !picking && same(suggested.tonight);
  const tomorrow = !picking && same(suggested.tomorrow);
  const fields = !REFINED || !(tonight || tomorrow);
  const choose = (time: Date) => { setError(""); setPicking(false); setValue(splitLocal(time)); };

  const top = canSchedule ? <div className="post-schedule-time" data-component="PostScheduleSheet">
    {REFINED && <PostBoxChoices label={t("schedule.postLater")} choices={[
      ...(suggested.tonight ? [{ key: "tonight", icon: <Lucide name="sunset" size={28} />, label: t("schedule.tonight"), on: tonight, choose: () => choose(suggested.tonight!) }] : []),
      { key: "tomorrow", icon: <Lucide name="sunrise" size={28} />, label: t("schedule.tomorrow"), on: tomorrow, choose: () => choose(suggested.tomorrow) },
      { key: "pick", icon: <Lucide name="calendar-clock" size={28} />, label: t("schedule.pickTime"), on: fields, choose: () => setPicking(true) },
    ]} />}
    {fields && <div className="post-schedule-fields">
      <label htmlFor={`${ids}-date`}>{t("schedule.date")}
        <input id={`${ids}-date`} type="date" value={value.date} min={limits.min} max={limits.max} required
          onChange={(event) => { setError(""); setValue({ ...value, date: event.currentTarget.value }); }} />
      </label>
      <label htmlFor={`${ids}-time`}>{t("schedule.time")}
        <input id={`${ids}-time`} type="time" value={value.time} step={300} required
          onChange={(event) => { setError(""); setValue({ ...value, time: event.currentTarget.value }); }} />
      </label>
    </div>}
    {full && <p className="post-schedule-day-full" role="status" data-day-full>{t("schedule.dayFull", { limit: dayLimit ?? 0 })}</p>}
    {collision && <div className="post-schedule-collision" role="status" data-collision={collision.sameMinute ? "same" : "near"}>
      <button type="button" className="post-schedule-collision-post" onClick={() => onOpenPost?.(collision.closest.id)}
        aria-label={t("schedule.collisionOpen", { text: collision.closest.text })}>
        {collision.closest.thumbnail ? <img src={collision.closest.thumbnail} alt="" width={36} height={36} /> : null}
        <span>
          <strong>{collision.sameMinute ? t("schedule.collisionSame") : t("schedule.collisionNear", { minutes: collision.apartMinutes })}</strong>
          <span className="post-schedule-collision-text">{collision.closest.text}</span>
          <small>{[scheduleLabel(collision.closest.at), collision.others ? t("schedule.collisionMore", { count: collision.others }) : null,
            elsewhere(collision.closest, audience, channels)].filter(Boolean).join(" · ")}</small>
        </span>
      </button>
      {collision.suggestion && <button type="button" className="text-button" onClick={() => setValue(splitLocal(collision.suggestion!))}>
        {t("schedule.collisionUse", { time: formatTime(collision.suggestion.toISOString()) })}
      </button>}
    </div>}
    {bufferNames.length > 0 && <p className="post-schedule-buffer">{t("schedule.bufferSameTime", { names: bufferNames.join(", ") })}</p>}
    {error && <p role="alert">{error}</p>}
    {!REFINED && <button type="button" className="button primary" onClick={set}>{t("schedule.setTime")}</button>}
  </div> : undefined;

  return <MessageSchedule kind="post" schedules={schedules} compose={false} canCompose={false}
    onCompose={async () => undefined} onClose={onClose} top={top} sheet={REFINED ? {
      heading: t(canSchedule ? "schedule.postLater" : "schedule.posts"), picture: <SkyArt />, tint: "#7d4468",
      note: !canSchedule || !chosen ? undefined : tonight ? t("schedule.tonightAt", { time: formatTime(chosen.toISOString()) })
        : tomorrow ? t("schedule.tomorrowAt", { time: formatTime(chosen.toISOString()) }) : scheduleLabel(chosen.toISOString()),
      footer: canSchedule ? <MainButton icon="clock" label={t("schedule.setTime")} onClick={set} /> : undefined,
    } : undefined} />;
}
