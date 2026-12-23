/**
 * Your own scheduled posts for the Posts screen and your profile (owner, 23 Dec 2026): "Your
 * scheduled post" shows the next one as a compact card, "Show all (n)" lists them soonest first,
 * and a card opens the post as it will look, with edit, change time, post now and delete. Once
 * published it moves to "Your latest post". Native: ScheduledPosts.swift.
 */
import { useEffect, useSyncExternalStore } from "react";
import { REAL_BACKEND } from "./backend/mode";
import { backend } from "./backend";
import { demoPostSchedules, type MessageSchedules } from "./scheduled-messages";
import { loadScheduledLocalPosts } from "./demo-post-store";
import { changed, subscribeStore } from "./store";
import type { Post } from "./types";

export interface ScheduledPost { id: string; at: string; revision: number; text: string; post: Post | null }

interface State { items: ScheduledPost[]; schedules: MessageSchedules | null; loaded: boolean }
let state: State = { items: [], schedules: null, loaded: false };
const listeners = new Set<() => void>();
let loading: Promise<void> | null = null;
let again = false;
let dueTimer: ReturnType<typeof setTimeout> | undefined;

function publish(next: State) {
  state = next;
  listeners.forEach((listener) => listener());
  clearTimeout(dueTimer);
  // When the next one goes out it moves to "Your latest post": look again then.
  const next_ = next.items[0];
  if (next_) dueTimer = setTimeout(() => void reloadScheduledPosts(), Math.min(2_147_483_647, Math.max(1000, Date.parse(next_.at) - Date.now() + 1500)));
}

async function load(): Promise<State> {
  const posts = backend().posts;
  const schedules = REAL_BACKEND ? await posts.schedules?.() ?? null : demoPostSchedules();
  if (!schedules) return { items: [], schedules: null, loaded: true };
  const now = Date.now();
  const waiting = schedules.items.filter((row) => row.status === "scheduled" && Date.parse(row.due_at) > now)
    .sort((a, b) => Date.parse(a.due_at) - Date.parse(b.due_at));
  const local = REAL_BACKEND ? [] : await loadScheduledLocalPosts().catch(() => []);
  const items = await Promise.all(waiting.map(async (row) => ({
    id: row.id, at: row.due_at, revision: row.revision, text: row.body?.text ?? "",
    post: REAL_BACKEND ? await posts.get?.(row.id).catch(() => null) ?? null : local.find(({ post }) => post.id === row.id)?.post ?? null,
  })));
  return { items, schedules, loaded: true };
}

/** Look again (after scheduling, editing, cancelling or posting now). */
export function reloadScheduledPosts(): Promise<void> {
  if (loading) { again = true; return loading; }
  loading = load().then(publish, () => undefined).finally(() => {
    loading = null;
    if (again) { again = false; void reloadScheduledPosts(); }
  });
  return loading;
}

let storeTimer: ReturnType<typeof setTimeout> | undefined;
let watching = 0;
let unwatch: (() => void) | undefined;

export function useScheduledPosts(enabled = true): State {
  const value = useSyncExternalStore((listener) => { listeners.add(listener); return () => listeners.delete(listener); }, () => state, () => state);
  useEffect(() => {
    if (!enabled) return;
    if (watching++ === 0) {
      void reloadScheduledPosts();
      // A post scheduled from the composer (or another device's change seen in a refresh).
      unwatch = subscribeStore(() => {
        clearTimeout(storeTimer);
        storeTimer = setTimeout(() => void reloadScheduledPosts(), 1500);
      });
    }
    return () => { if (--watching === 0) { unwatch?.(); clearTimeout(storeTimer); } };
  }, [enabled]);
  return value;
}

/** "Post now": published at once (its Buffer accounts get it now too). */
export async function postScheduledNow(item: ScheduledPost): Promise<void> {
  const posts = backend().posts;
  if (REAL_BACKEND) {
    if (!posts.publishNow) throw new Error("unavailable");
    await posts.publishNow(item.id);
    await posts.refresh?.().catch(() => undefined);
  } else {
    await demoPostSchedules().save({ id: item.id, revision: item.revision, text: item.text, due_at: new Date(Date.now() + 1000).toISOString() });
  }
  await reloadScheduledPosts();
  changed();
}

export async function moveScheduledPost(item: ScheduledPost, at: string, text = item.text): Promise<void> {
  const schedules = state.schedules;
  if (!schedules) throw new Error("unavailable");
  await schedules.save({ id: item.id, revision: item.revision, text, due_at: at });
  await reloadScheduledPosts();
}

export async function deleteScheduledPost(item: ScheduledPost): Promise<void> {
  const schedules = state.schedules;
  if (!schedules) throw new Error("unavailable");
  await schedules.cancel(item.id);
  await reloadScheduledPosts();
}
