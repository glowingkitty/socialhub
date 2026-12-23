import { useEffect, useId, useRef, useState, type KeyboardEvent, type RefObject } from "react";
import { backend } from "#lib/backend";
import { demo } from "#lib/demo";
import { itemProjects } from "#lib/gatherings";
import { insertMention, mentionCandidates, mentionQuery, mentionsInText, type MentionCandidate } from "#lib/chat-mentions";
import type { MessageMention } from "#lib/types";
import MentionPicker from "./MentionPicker";

/**
 * "@" mentions for a text field, with the same list and rules as posts and chats
 * (docs/specs/chat-mentions.md): spaces, events and projects. Apple counterpart:
 * MentionSuggestions.swift. Returns the field handlers, the picker to render under the field and
 * the mentions still named in the text.
 */
export function useMentions(text: string, setText: (text: string) => void, field: RefObject<HTMLTextAreaElement | null>, initial: MessageMention[] = []) {
  const listId = useId();
  const [query, setQuery] = useState<{ start: number; caret: number; query: string } | null>(null);
  const [active, setActive] = useState(0);
  const [chosen, setChosen] = useState<MessageMention[]>(initial);
  const loaded = useRef(false);
  useEffect(() => {
    // Search this device's lists; load them once if this session hasn't yet.
    if (!query || loaded.current) return;
    loaded.current = true;
    if (!demo.spaces.length) void backend().spaces?.refresh().catch(() => undefined);
    if (!demo.events.length) void backend().events?.refresh().catch(() => undefined);
    void backend().projects?.of("me").catch(() => undefined);
  }, [query]);
  const named = mentionsInText(text, chosen);
  const free = (kind: MessageMention["kind"], id: string) => !named.some((m) => m.kind === kind && m.id === id);
  const results = query ? mentionCandidates(query.query, {
    spaces: demo.spaces.filter(({ id }) => free("space", id)),
    events: demo.events.filter(({ id }) => free("event", id)),
    projects: [...demo.projects, ...itemProjects.values()].filter(({ id }) => free("project", id)),
    meId: demo.me.id,
  }) : null;
  const rows: MentionCandidate[] = results ? [...results.spaces, ...results.events, ...results.projects] : [];

  function track(target: HTMLTextAreaElement) {
    const caret = target.selectionStart ?? target.value.length;
    const found = target.selectionStart === target.selectionEnd ? mentionQuery(target.value, caret, chosen.map((m) => m.name)) : null;
    setQuery((current) => {
      if (!found) return null;
      if (current?.start !== found.start || current.query !== found.query) setActive(0);
      return { ...found, caret };
    });
  }
  function pick(candidate: MentionCandidate) {
    if (!query) return;
    const next = insertMention(text, query.start, query.caret, candidate.mention.name);
    setText(next.text);
    setChosen([...chosen.filter((m) => !(m.kind === candidate.mention.kind && m.id === candidate.mention.id)), candidate.mention]);
    setQuery(null);
    requestAnimationFrame(() => {
      field.current?.focus();
      field.current?.setSelectionRange(next.caret, next.caret);
    });
  }
  function onKeyDown(event: KeyboardEvent<HTMLTextAreaElement>) {
    if (!query || event.nativeEvent.isComposing) return;
    if (event.key === "Escape") { event.preventDefault(); event.stopPropagation(); setQuery(null); return; }
    if (rows.length && (event.key === "ArrowDown" || event.key === "ArrowUp")) {
      event.preventDefault();
      setActive((active + (event.key === "ArrowDown" ? 1 : -1) + rows.length) % rows.length);
      return;
    }
    if (rows.length && (event.key === "Tab" || (event.key === "Enter" && !event.shiftKey))) {
      event.preventDefault();
      pick(rows[Math.min(active, rows.length - 1)]);
    }
  }
  const picker = results && query
    ? <MentionPicker id={listId} query={query.query} spaces={results.spaces} events={results.events} projects={results.projects}
      active={Math.min(active, Math.max(0, rows.length - 1))} onPick={pick} onHover={setActive} />
    : null;
  return {
    named,
    picker,
    fieldProps: {
      onKeyDown,
      onSelect: (event: { currentTarget: HTMLTextAreaElement }) => track(event.currentTarget),
      onBlur: () => setTimeout(() => setQuery(null), 150),
      "aria-controls": query ? listId : undefined,
    },
    track,
  };
}
