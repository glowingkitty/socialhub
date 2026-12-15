/**
 * One call card per call in the chat (Marco, 13 Dec 2026; docs/specs/voice-transcription.md "The
 * call card"). A call still arrives as several end-to-end encrypted messages (the "started" line,
 * the line with its length, the transcript, the AI summary); the chat shows them as ONE card:
 * header (voice or video, start time, duration), then the summary, "Summarising…", a two-line
 * preview of the transcript, or nothing, and "Show full transcript". Missed, cancelled, declined,
 * busy and failed calls keep their own compact line. Presentation only: nothing is sent or
 * changed. Apple: `CallCards` in SocialHubKit (same rules, shared vectors).
 */
import type { Message } from "#lib/types";

/** A connected call shown as one card, placed where its first message is. */
export interface CallCard {
  /** Stable key: the first message's id. */
  id: string;
  media: "audio" | "video";
  group: boolean;
  /** This account called (the card sits on your side, like the call line did). */
  outgoing: boolean;
  /** When the call started (ms since epoch), when known. */
  startedAt: number | null;
  /** The call's length, once it ended (the line with its length). */
  seconds: number | null;
  /** The messages folded into this card. */
  started?: Message;
  ended?: Message;
  transcript?: Message;
  summary?: Message;
  /** When the transcript arrived (ms), for "Summarising…". */
  transcriptAt: number | null;
}
export type ChatEntry = { kind: "message"; message: Message } | { kind: "call"; card: CallCard };

/** How long after the transcript a summary is still expected (it usually comes within seconds). */
export const SUMMARY_WAIT_MS = 120_000;
/** Transcript lines in the preview when no summary will come. */
export const PREVIEW_LINES = 2;

const ms = (m: Message) => (m.sentAt ? Date.parse(m.sentAt) : NaN);
const known = (n: number) => (Number.isFinite(n) ? n : null);
const connected = (m: Message) => m.call?.outcome === "started" || m.call?.outcome === "completed";

/** The chat's entries: messages, with each connected call's messages folded into one card. */
export function chatEntries(messages: Message[]): ChatEntry[] {
  const entries: ChatEntry[] = [];
  const cards: CallCard[] = [];
  const identified = new Map<string, CallCard>();
  const newCard = (m: Message, media: "audio" | "video", group: boolean) => {
    const card: CallCard = { id: m.id, media, group, outgoing: !!m.call?.outgoing, startedAt: null, seconds: null, transcriptAt: null };
    const callId = m.call?.id ?? m.callTranscript?.call;
    if (callId) identified.set(callId, card);
    cards.push(card);
    entries.push({ kind: "call", card });
    return card;
  };
  for (const m of messages) {
    if (m.call && connected(m)) {
      const group = !!m.call.group;
      // A call that is still open (started, not ended) of the same kind takes this line.
      const open = m.call.id ? identified.get(m.call.id) : [...cards].reverse().find((c) => !c.ended && c.media === m.call!.media && c.group === group && (c.started || c.transcript));
      if (m.call.outcome === "started") {
        const card = open && !open.ended ? open : newCard(m, m.call.media, group);
        card.started ??= m;
        card.startedAt ??= known(ms(m));
      } else {
        const card = open?.started ? open : newCard(m, m.call.media, group);
        card.ended = m;
        card.seconds = m.call.seconds;
        card.startedAt = card.started ? card.startedAt : known(ms(m) - m.call.seconds * 1000);
      }
    } else if (m.callTranscript) {
      const t = m.callTranscript;
      // The latest call of this kind without a transcript; else a card of its own.
      const card = (t.call ? identified.get(t.call) : undefined) ?? [...cards].reverse().find((c) => !c.transcript && c.media === t.media && !c.started?.call?.id && !c.ended?.call?.id) ?? newCard(m, t.media, false);
      if (t.call) identified.set(t.call, card);
      card.transcript = m;
      card.transcriptAt = known(ms(m));
      if (card.startedAt === null && t.sections.length) card.startedAt = Math.min(...t.sections.map((s) => s.startedAt));
    } else if (m.callSummary) {
      if (m.callSummary.model === "apple") continue;
      const call = m.callSummary.call;
      // Its call's card; a second summary of the same call (two devices raced) is not shown.
      const match = cards.find((c) => c.transcript?.callTranscript?.call === call);
      // "Summarize again" replaces it for everyone (the latest wins).
      if (match) {
        if (!match.summary || m.callSummary.again) match.summary = m;
        continue;
      }
      // Else the latest card with a transcript and no summary. A summary never shows on its own (Marco, 14 Dec 2026):
      // with no call to join (its transcript deleted, or an old standalone one) it is hidden.
      const card = [...cards].reverse().find((c) => !c.summary && !!c.transcript);
      if (card) card.summary = m;
    } else if (m.messageSummary) {
      // A shared AI summary shows on its message, never on its own.
      continue;
    } else {
      entries.push({ kind: "message", message: m });
    }
  }
  return entries;
}

export type CallCardBody = "summary" | "summarising" | "preview" | "details";

/** What the card shows under its header at `now`. */
export function callCardBody(card: CallCard, now: number): CallCardBody {
  if (card.summary) return "summary";
  const transcript = card.transcript?.callTranscript;
  if (!transcript || !transcript.sections.some((s) => s.lines.some((l) => l.text.trim()))) return "details";
  // Made in a browser: no summary will come from this call's device (docs "Browser transcription").
  if (!transcript.rough && card.transcriptAt !== null && now - card.transcriptAt < SUMMARY_WAIT_MS) return "summarising";
  return "preview";
}

/** The card's header as parts: the kind ("Voice call"), the start time and the duration. */
export function callCardHeaderParts(card: CallCard, time: string | null, title: (video: boolean, group: boolean) => string, duration: (seconds: number) => string) {
  return [title(card.media === "video", card.group), time, card.seconds === null ? null : duration(card.seconds)].filter((p): p is string => !!p);
}
