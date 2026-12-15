import { useEffect, useMemo, useState } from "react";
import type { ChatBackend } from "#lib/backend/types";
import { chatEntries, type CallCard, type ChatEntry } from "#lib/calls/call-card";
import { sharedSummaries } from "#lib/message-summary";
import type { Conversation, Message } from "#lib/types";

function callMessages(message: Message) {
  return !!(message.call || message.callTranscript || message.callSummary);
}

function callParts(card: CallCard) {
  return [card.started, card.ended, card.transcript, card.summary].filter((m): m is Message => !!m);
}

/** Fixture history is already in memory. Index only secondary records, yielding between chunks. */
async function fixtureCompanions(messages: Message[], signal: AbortSignal) {
  const relevant: Message[] = [];
  for (let first = 0; first < messages.length; first += 256) {
    await new Promise<void>(resolve => setTimeout(resolve, 0));
    if (signal.aborted) return [];
    for (const message of messages.slice(first, first + 256)) {
      if (callMessages(message) || message.messageSummary) relevant.push(message);
    }
  }
  return relevant;
}

export function useChatPresentation(chat: Conversation | undefined, rows: Message[], api: ChatBackend | undefined) {
  const [records, setRecords] = useState<{ key: string; messages: Message[] }>();
  const live = chat?.request ? undefined : api?.page;
  const ids = rows.map(row => row.id);
  const key = chat && rows.length ? JSON.stringify(live ? [chat.id, ids] : [chat.id, chat.messages.length]) : "";
  useEffect(() => {
    if (!chat || !key || (!live && chat.messages.length <= rows.length)) return;
    const controller = new AbortController();
    const read = live ? live(chat.id, { related: ids, limit: 200 }) : fixtureCompanions(chat.messages, controller.signal);
    void read.then(messages => {
      if (!controller.signal.aborted) setRecords({ key, messages });
    }).catch(() => {});
    return () => controller.abort();
  }, [key, live, chat?.messages, chat?.listSequence]);
  const related = records?.key === key ? records.messages : undefined;
  const byMessage = useMemo(() => {
    const byId = new Map<string, CallCard>();
    if (!related) return byId;
    // The core's related query returns every call constituent, including the queried row.
    for (const entry of chatEntries(related.filter(callMessages))) {
      if (entry.kind === "call") for (const message of callParts(entry.card)) byId.set(message.id, entry.card);
    }
    return byId;
  }, [related]);
  const shown = new Set(ids);
  const entries = chatEntries(rows).flatMap((entry): ChatEntry[] => {
    if (entry.kind === "message") return [entry];
    const card = byMessage.get(entry.card.id);
    // Keep the original card in chat order. Later packets contribute details to that same card.
    if (!card) return [entry];
    return shown.has(card.id) && entry.card.id === card.id ? [{ kind: "call", card }] : [];
  });
  const summaries = useMemo(() => sharedSummaries(related ?? []), [related]);
  return { entries, summaries: related ? summaries : sharedSummaries(rows), byMessage };
}
