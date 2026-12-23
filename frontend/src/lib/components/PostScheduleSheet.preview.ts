// i18n-ignore-file: preview fixture (post texts are content)
import type { PostScheduleSheetProps } from "./PostScheduleSheet";
import type { ScheduledMessage } from "#lib/scheduled-messages";

const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const day = 86_400_000;
const item = (id: string, days: number, text: string): ScheduledMessage =>
  ({ id, chat_id: "", due_at: new Date(Date.now() + days * day).toISOString(), revision: 1, status: "scheduled", body: { text } });
const schedules = {
  items: [item("a", 4, "Day 1 at Congress: come say hi at the hardware table!"), item("b", 5, "Soldering workshop tonight, bring your own kit.")],
  save: async (args: unknown) => { action({ action: "save", args }); },
  cancel: async (id: string) => { action({ action: "cancel", id }); },
};
const base: PostScheduleSheetProps = {
  schedules, canSchedule: true, at: null, bufferNames: ["Ada on Mastodon", "Ada’s studio", "ada.example.org"],
  onSetTime: (at) => action({ action: "setTime", at }), onClose: () => action({ action: "close" }),
};
export default base;
export const variants = {
  /** An empty draft: only the list. */
  listOnly: { ...base, canSchedule: false },
  noBuffer: { ...base, bufferNames: [] },
  /** The chosen time is 30 minutes after another post; one more nearby; it goes to Met only. */
  collision: { ...base, at: new Date(Date.parse(schedules.items[0].due_at) + 30 * 60_000).toISOString(),
    nearby: [
      { id: "a", at: schedules.items[0].due_at, text: "Day 1 at Congress: come say hi at the hardware table!", audience: "met" },
      { id: "x", at: new Date(Date.parse(schedules.items[0].due_at) + 90 * 60_000).toISOString(), text: "Talk starts" },
    ],
    audience: "public", onOpenPost: (id: string) => action({ action: "openPost", id }) },
  sameMinute: { ...base, at: schedules.items[0].due_at, nearby: [{ id: "a", at: schedules.items[0].due_at, text: "Day 1 at Congress: come say hi at the hardware table!" }] },
  dayFull: { ...base, at: schedules.items[0].due_at, dayLimit: 1,
    nearby: [{ id: "a", at: new Date(Date.parse(schedules.items[0].due_at) - 6 * 3600_000).toISOString(), text: "Morning" }] },
};
