import { useId, useState } from "react";
import MessageSchedule from "./MessageSchedule";
import { t } from "#lib/i18n";
import type { MessageSchedules } from "#lib/scheduled-messages";
import { clampScheduleTime, defaultScheduleTime, joinLocal, splitLocal } from "#lib/post-schedule";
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
}

/**
 * The one schedule sheet of the post composer (docs/specs/posting.md "Scheduling"): opened by the
 * clock button, by press-and-hold on Post and by "Scheduled posts" in the + menu. On top
 * "Schedule this post" with date and time, below it "Upcoming" with the scheduled posts (edit,
 * cancel). Setting a time doesn't post yet: the time shows as a card above Post, which becomes
 * "Schedule". Apple counterpart: PostScheduleSheet.swift.
 */
export default function PostScheduleSheet({ schedules, canSchedule, at, bufferNames, onSetTime, onClose }: PostScheduleSheetProps) {
  const ids = useId();
  const [value, setValue] = useState(() => splitLocal(at ? new Date(at) : defaultScheduleTime(new Date())));
  const [error, setError] = useState("");
  const now = new Date();
  const limits = { min: splitLocal(now).date, max: splitLocal(new Date(now.getTime() + 30 * 86_400_000)).date };

  function set() {
    const chosen = joinLocal(value);
    if (!chosen || !clampScheduleTime(chosen, new Date())) {
      setError(t("schedule.dateRange"));
      return;
    }
    onSetTime(chosen.toISOString());
    onClose();
  }

  const top = canSchedule ? <div className="post-schedule-time" data-component="PostScheduleSheet">
    <div className="post-schedule-fields">
      <label htmlFor={`${ids}-date`}>{t("schedule.date")}
        <input id={`${ids}-date`} type="date" value={value.date} min={limits.min} max={limits.max} required
          onChange={(event) => { setError(""); setValue({ ...value, date: event.currentTarget.value }); }} />
      </label>
      <label htmlFor={`${ids}-time`}>{t("schedule.time")}
        <input id={`${ids}-time`} type="time" value={value.time} step={300} required
          onChange={(event) => { setError(""); setValue({ ...value, time: event.currentTarget.value }); }} />
      </label>
    </div>
    {bufferNames.length > 0 && <p className="post-schedule-buffer">{t("schedule.bufferSameTime", { names: bufferNames.join(", ") })}</p>}
    {error && <p role="alert">{error}</p>}
    <button type="button" className="button primary" onClick={set}>{t("schedule.setTime")}</button>
  </div> : undefined;

  return <MessageSchedule kind="post" schedules={schedules} compose={false} canCompose={false}
    onCompose={async () => undefined} onClose={onClose} top={top} />;
}
