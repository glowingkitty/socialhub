import { privatePrefs } from "./secure-store";
import { releaseDemoPostSchedules } from "./demo";
import { editLocalSchedule, storeLocalPost } from "./demo-post-store";
import type { PreparedPostAudio } from "./post-audio";
import type { PreparedPostMedia } from "./demo-post-media";
import type { Post } from "./types";
import { changed } from "./store";
import type { LinkPreview } from "./types";

export interface ScheduledMessage {
  id: string;
  chat_id: string;
  due_at: string;
  revision: number;
  status: "scheduled" | "waiting_for_sender" | "sent" | "sent_late" | "failed";
  body?: { text: string; reply_to?: string; mentions?: unknown[]; link_preview?: LinkPreview };
}

export interface MessageSchedules {
  items: readonly ScheduledMessage[];
  save: (args: { id?: string; revision?: number; text: string; due_at: string; reply_to?: string; mentions?: unknown[]; link_preview?: LinkPreview }) => Promise<unknown>;
  cancel: (id: string) => Promise<void>;
}

const rows: ScheduledMessage[] = [];
const storageKey = "socialhub.demo.scheduled-messages";

try {
  const saved = privatePrefs.get(storageKey);
  if (saved) rows.push(...JSON.parse(saved));
} catch {
  // Demo storage can be unavailable in private browsing.
}

function saveDemoRows() {
  try {
    privatePrefs.set(storageKey, JSON.stringify(rows));
  } catch {
    // The current page still has the fixture state.
  }
  changed();
}

export function demoSchedules(chat: string): MessageSchedules {
  return {
    items: rows.filter((item) => item.chat_id === chat),
    async save({ id, revision, text, due_at, reply_to, mentions, link_preview }) {
      const row = { id: id ?? crypto.randomUUID(), chat_id: chat, status: "scheduled" as const,
        due_at, revision: (revision ?? 0) + 1, body: { text, reply_to, mentions, link_preview } };
      const index = rows.findIndex((item) => item.id === id);
      if (index >= 0) rows.splice(index, 1, row);
      else rows.push(row);
      saveDemoRows();
    },
    async cancel(id) {
      const index = rows.findIndex((item) => item.id === id);
      if (index >= 0) rows.splice(index, 1);
      saveDemoRows();
    },
  };
}

let scheduleTimer: ReturnType<typeof setTimeout>;
function watchDemoPostSchedules() {
  clearTimeout(scheduleTimer);
  const due = rows.filter((row) => row.chat_id === "demo-posts" && row.status === "scheduled")
    .sort((a, b) => Date.parse(a.due_at) - Date.parse(b.due_at))[0];
  if (!due) return;
  scheduleTimer = setTimeout(async () => {
    const now = Date.now();
    const ready = rows.filter((row) => row.chat_id === "demo-posts" && row.status === "scheduled" && Date.parse(row.due_at) <= now);
    if (ready.length) {
      await releaseDemoPostSchedules().catch(() => undefined);
      ready.forEach((row) => { row.status = "sent"; });
      saveDemoRows();
    }
    watchDemoPostSchedules();
  }, Math.max(0, Math.min(2_147_483_647, Date.parse(due.due_at) - Date.now())));
}

export function demoPostSchedules() {
  const schedules = demoSchedules("demo-posts");
  return {
    items: schedules.items.filter((row) => row.status !== "sent"),
    async save(changes: Parameters<MessageSchedules["save"]>[0] & {
      post?: Post; media?: PreparedPostMedia[]; audio?: PreparedPostAudio;
    }) {
      const { post, media, audio, ...schedule } = changes;
      if (post) await storeLocalPost({ ...post, localDemo: true, createdAt: schedule.due_at }, media ?? [], audio, schedule.due_at);
      else if (schedule.id) await editLocalSchedule(schedule.id, schedule);
      await schedules.save(schedule);
      watchDemoPostSchedules();
    },
    async cancel(id: string) {
      await editLocalSchedule(id);
      await schedules.cancel(id);
      watchDemoPostSchedules();
    },
  };
}

watchDemoPostSchedules();
