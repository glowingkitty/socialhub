/**
 * A file larger than the plan allows in chats (Guest and Plus): the sheet asks before anything is
 * sent; a video can go as a smaller version. Native: SocialHubKit `FileLimit.swift`.
 */
import type { ChatItem } from "./chat-media";
import { chatFileLimitText } from "./chat-files";
import { knownPlanLimits } from "./plan-limits";
import { processPostVideo, smallerVideo, VideoCanceled } from "./post-video";
import { observable } from "./store";

export interface FileLimitQuestion {
  video: boolean;
  /** Bytes it has now. */
  size: number;
  /** About what the smaller version will have; none: it can't be made small enough and still look good. */
  smaller?: number;
  answer: (smaller: boolean) => void;
}
export const fileLimit = observable<{ question: FileLimitQuestion | null }>({ question: null });

/** The items as they may be sent; rejects with `VideoCanceled` when somebody decides not to. */
export async function fitToPlan(items: ChatItem[]): Promise<ChatItem[]> {
  const { fileBytes: limit, free } = await knownPlanLimits();
  if (!limit) return items;
  const out: ChatItem[] = [];
  for (const item of items) {
    const size = item.file.size;
    if (size <= limit) { out.push(item); continue; }
    if (!free) throw new Error(chatFileLimitText(size, limit));
    const video = item.kind === "video";
    const target = Math.round(limit * 0.9);
    const smaller = video && smallerVideo(target, item.duration) ? target : undefined;
    const yes = await new Promise<boolean>((answer) => { fileLimit.question = { video, size, smaller, answer }; });
    fileLimit.question = null;
    if (!yes || !smaller) throw new VideoCanceled();
    const made = await processPostVideo(item.file, { maxBytes: target });
    if (made.file.size > limit) throw new Error(chatFileLimitText(made.file.size, limit));
    out.push({ ...item, file: made.file });
  }
  return out;
}
