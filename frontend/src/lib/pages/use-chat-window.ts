import { useLayoutEffect, useRef, useState } from "react";
import { flushSync } from "react-dom";
import { chatEntries } from "#lib/calls/call-card";
import type { ChatBackend } from "#lib/backend/types";
import type { Conversation, Message } from "#lib/types";


type Page = { chat: string; first: number; rows?: Message[]; older: boolean; newer: boolean };
type Position = { id: string; offset: number } | { id: string; center: true } | { bottom: true };

export function transcriptRow(list: HTMLElement, id: string) {
  return list.querySelector<HTMLElement>(`[data-message-id="${CSS.escape(id)}"]`);
}

/** Anchor to an actual message, including while images are changing the row heights. */
export function readingPosition(list: HTMLElement) {
  const top = list.getBoundingClientRect().top;
  for (const row of list.querySelectorAll<HTMLElement>("[data-message-id]")) {
    const rect = row.getBoundingClientRect();
    if (rect.bottom > top) return { id: row.dataset.messageId!, offset: rect.top - top };
  }
}

/** Move a bounded strip of rows through either the demo fixture or the device's encrypted journal. */
export function useChatWindow(chat: Conversation | undefined, api: ChatBackend | undefined,
  refs: { messagesElement?: HTMLElement }) {
  // The journal keeps a 40-message tail; a phone needs far fewer mounted rich rows.
  const initialSize = Math.max(12, Math.ceil(window.innerHeight / 72) + 4);
  const [minimum, setMinimum] = useState<{ chatId: string; size: number }>();
  const size = Math.max(initialSize, minimum?.chatId === chat?.id ? minimum?.size ?? 0 : 0);
  const step = Math.max(4, Math.floor(size / 3));
  const [page, setPage] = useState<Page>();
  const [loading, setLoading] = useState(false);
  const position = useRef<Position | undefined>(undefined);
  const generation = useRef(0);
  const busy = useRef(false);
  const pageApi = chat?.request ? undefined : api?.page;
  const current = page?.chat === chat?.id ? page : undefined;
  const total = chat?.messages.length ?? 0;
  const tail = Math.max(0, total - size);
  const first = Math.min(tail, current?.first ?? tail);
  const rows = current?.rows ?? chat?.messages.slice(first, first + size) ?? [];
  const older = current?.rows ? current.older : first > 0 || !!chat?.hasOlder;
  const newer = current?.rows ? current.newer || current.rows.at(-1)?.id !== chat?.messages.at(-1)?.id : first < tail;
  useLayoutEffect(() => {
    generation.current++;
    busy.current = false;
    position.current = undefined;
    setLoading(false);
    setPage(undefined);
    return () => { generation.current++; };
  }, [chat?.id]);

  function latest() {
    generation.current++;
    busy.current = false;
    setLoading(false);
    position.current = { bottom: true };
    if (current) setPage(undefined);
    else if (refs.messagesElement) {
      refs.messagesElement.scrollTop = refs.messagesElement.scrollHeight;
      position.current = undefined;
    }
  }

  async function reveal(id: string, offset?: number) {
    if (!chat) return;
    const target: Position = offset === undefined ? { id, center: true } : { id, offset };
    const list = refs.messagesElement;
    const node = list && transcriptRow(list, id);
    if (node && list) {
      if ("center" in target) node.scrollIntoView({ block: "center", behavior: "instant" });
      else list.scrollTop += node.getBoundingClientRect().top - list.getBoundingClientRect().top - target.offset;
      return true;
    }
    const token = ++generation.current;
    busy.current = false;
    setLoading(false);
    const index = chat.messages.findIndex(row => row.id === id);
    if (index >= 0 && !pageApi) {
      position.current = target;
      setPage({ chat: chat.id, first: Math.max(0, Math.min(tail, index - step)), older: false, newer: false });
      return true;
    } else if (pageApi) {
      let result = await pageApi(chat.id, { around: id, limit: size });
      const hit = result.find(message => message.id === id);
      if (token !== generation.current || !hit) return;
      let displayId = hit.messageSummary?.target ?? id;
      if (hit.call || hit.callSummary || hit.callTranscript) {
        const related = await pageApi(chat.id, { related: [id], limit: 200 });
        for (const entry of chatEntries(related)) {
          if (entry.kind === "call" && [entry.card.started, entry.card.ended, entry.card.summary, entry.card.transcript]
              .some(part => part?.id === id)) displayId = entry.card.id;
        }
      }
      if (displayId !== id) result = await pageApi(chat.id, { around: displayId, limit: size });
      if (token !== generation.current || !result.some(message => message.id === displayId)) return;
      position.current = { ...target, id: displayId };
      setPage({ chat: chat.id, first: 0, rows: result, older: true, newer: result.at(-1)?.id !== chat.messages.at(-1)?.id });
      return true;
    }
  }

  /** Draw the page in the same step as noting the reading place: a scroll in between would be undone. */
  function show(next: Page | undefined, anchor: Position | undefined, minimumSize?: number) {
    position.current = anchor;
    flushSync(() => {
      if (minimumSize && chat) setMinimum({ chatId: chat.id, size: minimumSize });
      setPage(next);
    });
  }

  async function refresh() {
    if (!chat || !pageApi || !current?.rows?.length) return;
    const token = generation.current;
    const list = refs.messagesElement;
    const anchor = list && readingPosition(list);
    const around = anchor?.id ?? current.rows[Math.floor(current.rows.length / 2)].id;
    const result = await pageApi(chat.id, { around, limit: size });
    if (token !== generation.current) return;
    // An empty read is not proof the chat is empty: only an empty chat goes back to the newest rows.
    if (!result.length) { if (!chat.messages.length) latest(); return; }
    if (JSON.stringify(result) === JSON.stringify(current.rows)) return;
    show({ ...current, rows: result, newer: result.at(-1)?.id !== chat.messages.at(-1)?.id }, list && readingPosition(list));
  }

  async function advance(direction: "older" | "newer", fillViewport = false) {
    const list = refs.messagesElement;
    if (!chat || !list || busy.current || !(direction === "older" ? older : newer) || !rows.length) return;
    busy.current = true;
    const token = ++generation.current;
    const timer = window.setTimeout(() => { if (token === generation.current) setLoading(true); }, 450);
    try {
      const back = direction === "older";
      let next: Page;
      let grown: number | undefined;
      if (pageApi) {
        const edge = back ? rows[0] : rows.at(-1)!;
        const batch = await pageApi(chat.id, { [back ? "before" : "after"]: edge.id, limit: step });
        if (token !== generation.current) return;
        const merged = back ? [...batch, ...rows] : [...rows, ...batch];
        const capacity = fillViewport ? Math.min(200, size + batch.length) : size;
        if (capacity > size) grown = capacity;
        next = { chat: chat.id, first: 0, rows: back ? merged.slice(0, capacity) : merged.slice(-capacity),
          // A short batch ends the history only because the read itself succeeded (a failed read throws).
          older: back ? batch.length >= step : older || merged.length > capacity,
          newer: back ? newer || merged.length > capacity : batch.length === step && merged.at(-1)?.id !== chat.messages.at(-1)?.id };
      } else {
        next = { chat: chat.id, first: back ? Math.max(0, first - step) : Math.min(tail, first + step),
          older: false, newer: false };
      }
      const anchor = readingPosition(list);
      const nextRows = next.rows ?? chat.messages.slice(next.first, next.first + size);
      // The user may have reversed direction while a local page was being decrypted.
      if (anchor && !nextRows.some(message => message.id === anchor.id)) return;
      // Drawing can ask for the next page at once (a tall window that isn't filled yet).
      busy.current = false;
      show(!back && next.rows?.at(-1)?.id === chat.messages.at(-1)?.id ? undefined : next, anchor, grown);
    } finally {
      clearTimeout(timer);
      if (token === generation.current) {
        busy.current = false;
        setLoading(false);
      }
    }
  }

  // Several compact system lines can fit where one media row would. Keep enough real rows
  // to make scrolling possible even on tall windows or a page of folded call packets.
  useLayoutEffect(() => {
    const list = refs.messagesElement;
    if (!chat || !list || !older || !list.clientHeight || list.scrollHeight > list.clientHeight + 1) return;
    if (total > size && !current?.rows) {
      setMinimum({ chatId: chat.id, size: Math.min(total, size + step) });
    } else if (pageApi && rows.length) {
      void advance("older", true).catch(() => {});
    }
  }, [chat?.id, rows[0]?.id, rows.at(-1)?.id, size, older, total]);

  useLayoutEffect(() => {
    const list = refs.messagesElement;
    const target = position.current;
    if (!target || !list) return;
    position.current = undefined;
    if ("bottom" in target) { list.scrollTop = list.scrollHeight; return; }
    const row = transcriptRow(list, target.id);
    if (!row) return;
    if ("center" in target) row.scrollIntoView({ block: "center", behavior: "instant" });
    else list.scrollTop += row.getBoundingClientRect().top - list.getBoundingClientRect().top - target.offset;
  }, [page]);
  return { rows, older, newer, advance, latest, reveal, refresh, loading };
}
