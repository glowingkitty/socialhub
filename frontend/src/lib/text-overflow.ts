/**
 * The part of a post that is too long for a Buffer account (owner, 23 Dec 2026): marked inside
 * the text field while typing, with "Bluesky: 88 characters too many". The counting is the core's
 * (`crosspost::overflow_start`, per network: Bluesky counts visible characters, links count as the
 * network counts them), so the mark matches what would really be refused.
 */
import { channelName, serviceName, type BufferChannel, type CrosspostProblem } from "./crosspost";

export interface TextOverflow { from: number; overBy: number; channel: BufferChannel; limit: number }

/** The earliest point where one of the chosen accounts stops accepting the text. */
export function textOverflow(channels: BufferChannel[], selected: string[], problems: Record<string, CrosspostProblem[]>): TextOverflow | null {
  let best: TextOverflow | null = null;
  for (const channel of channels) {
    if (!selected.includes(channel.id)) continue;
    const issue = problems[channel.id]?.find((problem) => problem.constraint === "text" && typeof problem.over_from === "number");
    if (!issue || typeof issue.over_from !== "number") continue;
    const candidate = { from: issue.over_from, overBy: issue.over_by ?? 0, channel, limit: issue.limit ?? 0 };
    if (!best || candidate.from < best.from || (candidate.from === best.from && candidate.overBy > best.overBy)) best = candidate;
  }
  return best;
}

/** "Bluesky (ada.example.org)" for the line under the field. */
export function overflowAccount(channel: BufferChannel): string {
  const name = channelName(channel);
  const service = serviceName(channel.service);
  return name === service ? service : `${service} (${name})`;
}
