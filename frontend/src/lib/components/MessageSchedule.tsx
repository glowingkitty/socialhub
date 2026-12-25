import { useId, useState, type ComponentProps, type ReactNode } from "react";
import BottomSheet from "./BottomSheet";
import { t } from "#lib/i18n";
import { formatDateTime } from "#lib/i18n/format";
import type { MessageSchedules, ScheduledMessage } from "#lib/scheduled-messages";
import "./MessageSchedule.css";

interface Props {
  schedules: MessageSchedules;
  kind?: "message" | "post";
  compose: boolean;
  canCompose: boolean;
  onCompose: (dueAt: string) => Promise<unknown>;
  onClose: () => void;
  /** Posts: "Schedule this post" with its date and time above the list (PostScheduleSheet). */
  top?: ReactNode;
  /** The refined design's sheet around the list: picture, colour, note and main button. */
  sheet?: Pick<ComponentProps<typeof BottomSheet>, "heading" | "picture" | "tint" | "note" | "footer">;
}

const day = 86_400_000;

function localDateTime(date: Date) {
  const local = new Date(date.getTime() - date.getTimezoneOffset() * 60_000);
  return local.toISOString().slice(0, 16);
}

function showDate(value: string) {
  return formatDateTime(value, { dateStyle: "medium", timeStyle: "short" });
}

export default function MessageSchedule({ kind = "message", schedules, compose, canCompose, onCompose, onClose, top, sheet }: Props) {
  const titleId = useId();
  const post = kind === "post";
  const listLabel = t(post ? "schedule.posts" : "schedule.messages");
  const newLabel = t(post ? "schedule.newPost" : "schedule.newMessage");
  const [mode, setMode] = useState<"list" | "new" | "edit">(compose ? "new" : "list");
  const [edit, setEdit] = useState<ScheduledMessage | null>(null);
  const [cancel, setCancel] = useState<ScheduledMessage | null>(null);
  const [text, setText] = useState("");
  const [date, setDate] = useState(() => localDateTime(new Date(Date.now() + 3_600_000)));
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const items = schedules.items
    .filter((item) => item.status !== "sent")
    .slice()
    .sort((a, b) => Date.parse(a.due_at) - Date.parse(b.due_at));

  function openEdit(item: ScheduledMessage) {
    setEdit(item);
    setText(item.body?.text ?? "");
    setDate(Date.parse(item.due_at) > Date.now() ? localDateTime(new Date(item.due_at))
      : localDateTime(new Date(Date.now() + 3_600_000)));
    setError("");
    setMode("edit");
  }

  async function save() {
    const due = new Date(date);
    const now = Date.now();
    if (!(due.getTime() > now && due.getTime() <= now + 30 * day)) {
      setError(t("schedule.dateRange"));
      return;
    }
    setBusy(true);
    setError("");
    try {
      if (mode === "new") await onCompose(due.toISOString());
      else if (edit) await schedules.save({
        id: edit.id, revision: edit.revision, due_at: due.toISOString(), text: text.trim(),
        reply_to: edit.body?.reply_to,
        mentions: text === edit.body?.text ? edit.body?.mentions : undefined,
        link_preview: text === edit.body?.text ? edit.body?.link_preview : undefined,
      });
      setMode("list");
    } catch (failure) {
      setError(/scheduled_day_full/.test(String(failure)) ? t("schedule.dayFullError")
        : /scheduled_too_fast/.test(String(failure)) ? t("schedule.tooFast")
        : /scheduled_waiting_full/.test(String(failure)) ? t("schedule.waitingFull")
        : /429/.test(String(failure)) ? t("schedule.rateLimited")
        : /scheduled_post_has_buffer_jobs/.test(String(failure)) ? t("schedule.bufferManage")
        : /scheduled_post_not_approved/.test(String(failure)) ? t("schedule.postNotApproved")
        : t("schedule.saveError"));
    } finally {
      setBusy(false);
    }
  }

  async function cancelItem(item: ScheduledMessage) {
    setBusy(true);
    setError("");
    try {
      await schedules.cancel(item.id);
      setCancel(null);
    } catch (failure) {
      setError(t(/scheduled_post_has_buffer_jobs/.test(String(failure)) ? "schedule.bufferManage" : "schedule.cancelError"));
    } finally {
      setBusy(false);
    }
  }

  const content = <>
      {mode === "list" ? <>
        {top}
        {top && !(sheet && !items.length) && <h3 className="message-schedule-upcoming">{t("schedule.upcoming")}</h3>}
        {items.length > 0 ? <ul>
          {items.map((item) => (
            <li key={item.id} data-schedule={item.id}>
              {item.body?.text && <p>{item.body.text}</p>}
              <time dateTime={item.due_at}>{showDate(item.due_at)}</time>
              {item.status === "waiting_for_sender" && <small>{t("schedule.waiting")}</small>}
              {item.status === "sent_late" && <small>{t("schedule.late")}</small>}
              {item.status === "failed" && <small>{t(post ? "schedule.postNotApproved" : "schedule.failed")}</small>}
              {(item.status === "scheduled" || item.status === "waiting_for_sender" ||
                (post && item.status === "failed")) &&
                <div className="message-schedule-actions">
                  {cancel?.id === item.id ? <>
                    <button className="button outline" type="button" disabled={busy} onClick={() => setCancel(null)}>{t("schedule.keep")}</button>
                    <button className="button outline" type="button" disabled={busy} onClick={() => void cancelItem(item)}>{t("schedule.confirmCancel")}</button>
                  </> : <>
                    {item.status !== "failed" && <button className="button outline" type="button"
                      disabled={busy || !item.body} onClick={() => openEdit(item)}>{t("schedule.edit")}</button>}
                    <button className="button outline" type="button" disabled={busy} onClick={() => setCancel(item)}>{t("schedule.cancel")}</button>
                  </>}
                </div>}
            </li>
          ))}
        </ul> : sheet && top ? null : <p>{t(post ? "schedule.emptyPosts" : "schedule.emptyMessages")}</p>}
        <div className="message-schedule-actions">
          {canCompose && <button type="button" className="button primary" onClick={() => { setError(""); setMode("new"); }}>{newLabel}</button>}
        </div>
      </> : <div className="message-schedule-editor" onKeyDown={(event) => {
        if (event.key === "Enter" && event.target instanceof HTMLInputElement) event.preventDefault();
      }}>
        {mode === "edit" && <div className="message-schedule-text">
          <label htmlFor={titleId + "-text"}>{t(post ? "schedule.postText" : "schedule.message")}</label>
          <textarea id={titleId + "-text"} value={text} onChange={(event) => setText(event.currentTarget.value)}
            rows={3} disabled={busy} required={!post} />
        </div>}
        <label>{t("schedule.dateTime")}<input type="datetime-local" value={date}
          min={localDateTime(new Date())} max={localDateTime(new Date(Date.now() + 30 * day))}
          onChange={(event) => setDate(event.currentTarget.value)} required disabled={busy} /></label>
        <div className="message-schedule-actions">
          <button type="button" className="button outline" disabled={busy} onClick={() => { setError(""); setMode("list"); }}>{listLabel}</button>
          <button type="button" className="button primary" onClick={() => void save()}
            disabled={busy || (mode === "edit" && !post && !text.trim())}>
            {mode === "edit" ? t("common.save") : t("schedule.action")}
          </button>
        </div>
      </div>}
      {error && <p role="alert">{error}</p>}
    </>;
  const heading = mode === "new" ? newLabel : mode === "edit" ? t("schedule.edit") : top ? t("schedule.sheetTitle") : listLabel;
  return <BottomSheet className="message-schedule" heading={heading} {...(mode === "list" ? sheet : { tint: sheet?.tint })} closeDisabled={busy} onClose={onClose}
    data-component="MessageSchedule">{content}</BottomSheet>;
}
