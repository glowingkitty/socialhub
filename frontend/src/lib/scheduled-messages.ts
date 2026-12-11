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
  const saved = localStorage.getItem(storageKey);
  if (saved) rows.push(...JSON.parse(saved));
} catch {
  // Demo storage can be unavailable in private browsing.
}

function saveDemoRows() {
  try {
    localStorage.setItem(storageKey, JSON.stringify(rows));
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

export function demoPostSchedules() {
  return demoSchedules("demo-posts");
}
