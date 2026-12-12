/**
 * Space and event mentions in chats (docs/specs/chat-mentions.md).
 *
 * Typing "@" in a chat's composer opens a picker of spaces and events. It searches only what this
 * device already has (the spaces and events lists), so nothing about the chat reaches the server.
 * The chosen item becomes "@Name" in the text plus a snapshot (id, name, date or area) that travels
 * inside the encrypted message. Apple counterpart: SocialHubKit `ChatMentions`.
 */
import { t } from "./i18n";
import { foldSearch } from "./search-text";
import { metres } from "./gathering-geo";
import type { EventItem, GeoPoint, MessageMention, Project, SpaceItem } from "./types";

/** At most this many mentions per message (the core drops the rest). */
export const MAX_MENTIONS = 10;
/** Results per section in the picker. */
export const PICKER_LIMIT = 6;

export interface MentionCandidate {
  mention: MessageMention;
  /** Saved (spaces, events), going or interested (events) or been there (spaces). */
  mine: boolean;
  /** Events that have ended. */
  past: boolean;
  /** Why it is first: "Saved", "Going", "Interested", "Been there". */
  badge?: string;
  /** Under the name: date and venue (events) or category and area (spaces). */
  detail: string;
}

/** The "@query" being typed right before the caret, or null. "@" starts a word; the query may
 * hold spaces (names do) but no line break, and ends at 40 characters. */
export function mentionQuery(text: string, caret: number, picked: string[] = []): { start: number; query: string } | null {
  const before = text.slice(0, caret);
  const at = before.lastIndexOf("@");
  if (at < 0 || (at > 0 && !/\s|[(“"']/.test(before[at - 1]))) return null;
  const query = before.slice(at + 1);
  if (query.length > 40 || /[\n@]/.test(query) || /^\s/.test(query) || /\s{2}$/.test(query)) return null;
  // Typing on after a picked "@Name " is ordinary text again.
  if (picked.some((name) => query.length > name.length && query.startsWith(name))) return null;
  return { start: at, query };
}

/** Replaces the "@query" with "@Name " and returns the new text and caret. */
export function insertMention(text: string, start: number, caret: number, name: string): { text: string; caret: number } {
  const inserted = `@${name} `;
  const after = text.slice(caret).replace(/^ /, "");
  return { text: text.slice(0, start) + inserted + after, caret: start + inserted.length };
}

/** The chosen mentions still named in the text, without duplicates. */
export function mentionsInText(text: string, chosen: MessageMention[]): MessageMention[] {
  const kept: MessageMention[] = [];
  for (const mention of chosen) {
    if (!text.includes(`@${mention.name}`)) continue;
    if (kept.some((m) => m.kind === mention.kind && m.id === mention.id)) continue;
    kept.push(mention);
    if (kept.length === MAX_MENTIONS) break;
  }
  return kept;
}

/** 0 = name starts with it, 1 = a word in the name does, 2 = the name contains it, 3 = another
 * field (venue, area, category) does, null = no match. An empty query matches everything at 0. */
function matchRank(query: string, name: string, others: (string | undefined)[]): number | null {
  const needle = foldSearch(query.trim());
  if (!needle) return 0;
  const folded = foldSearch(name);
  if (folded.startsWith(needle)) return 0;
  if (folded.split(/[\s\-–·,/&]+/).some((word) => word.startsWith(needle))) return 1;
  if (folded.includes(needle)) return 2;
  return others.some((field) => field && foldSearch(field).includes(needle)) ? 3 : null;
}

function eventEnd(event: EventItem): number | undefined {
  const end = event.endsAt ?? event.startsAt;
  if (!end) return undefined;
  const at = Date.parse(end);
  return Number.isNaN(at) ? undefined : at + (event.endsAt ? 0 : 3 * 60 * 60 * 1000);
}

/** "Fri, 11 Dec, 18:00" from an ISO start, or the item's own labels. */
export function mentionDate(startsAt: string | undefined, fallback?: string): string {
  if (!startsAt) return fallback ?? "";
  const at = new Date(startsAt);
  if (Number.isNaN(at.getTime())) return fallback ?? "";
  if (/^\d{4}-\d{2}-\d{2}$/.test(startsAt))
    return at.toLocaleDateString("en-GB", { weekday: "short", day: "numeric", month: "short", timeZone: "UTC" });
  return `${at.toLocaleDateString("en-GB", { weekday: "short", day: "numeric", month: "short" })}, ${at.toLocaleTimeString("en-GB", { hour: "2-digit", minute: "2-digit" })}`;
}

function spaceArea(space: SpaceItem): string | undefined {
  // "Studio courtyard, Neukölln, Berlin" → "Neukölln, Berlin"; real spaces have a city.
  const parts = space.address.split(",").map((part) => part.trim()).filter(Boolean);
  return (parts.length >= 2 ? parts.slice(-2).join(", ") : space.city ?? parts[0]) || undefined;
}

function eventArea(event: EventItem): string | undefined {
  return event.venue || event.address.split(",").slice(-1)[0]?.trim() || undefined;
}

/** The snapshot sent for a space. */
export function spaceMention(space: SpaceItem): MessageMention {
  const area = spaceArea(space);
  return { kind: "space", id: space.id, name: space.title.trim(), ...(area ? { area } : {}) };
}

/** Sample events carry only labels ("Fri, Oct 23", "18:00–21:00"): their start this year. */
function labelStart(event: EventItem): string | undefined {
  const time = /^\d{1,2}:\d{2}/.exec(event.time)?.[0];
  const at = Date.parse(`${event.date} ${new Date().getFullYear()}${time ? ` ${time}` : ""}`);
  return Number.isNaN(at) ? undefined : new Date(at).toISOString();
}

/** The snapshot sent for an event. */
export function eventMention(event: EventItem): MessageMention {
  const area = eventArea(event);
  const startsAt = event.startsAt ?? labelStart(event);
  return { kind: "event", id: event.id, name: event.title.trim(), ...(startsAt ? { startsAt } : {}), ...(area ? { area } : {}) };
}

/** What a mention card shows under the name: the date (events) or the area (spaces). */
export function mentionDetail(mention: MessageMention): string {
  if (mention.kind === "space") return mention.area ?? t("places.gatheringSpace");
  return [mentionDate(mention.startsAt), mention.area].filter(Boolean).join(" · ") || (mention.kind === "project" ? "Project" : "Event");
}

interface Ranked { candidate: MentionCandidate; tier: number; match: number; distance: number; when: number; name: string }

function order(a: Ranked, b: Ranked) {
  return a.tier - b.tier || a.match - b.match || a.distance - b.distance || a.when - b.when || a.name.localeCompare(b.name);
}

/**
 * The picker's results for a query, per section: first what is yours (saved, going or
 * interested, been there), then the rest by how well the name matches and by distance from
 * `here`; events by date. Past events come last in their section.
 */
export function projectMention(project: Project): MessageMention {
  return { kind: "project", id: project.id, name: project.title.trim(),
    startsAt: project.body?.starts_at, area: project.body?.location };
}

export function mentionCandidates(
  query: string,
  data: { spaces: SpaceItem[]; events: EventItem[]; projects?: Project[]; meId: string; here?: GeoPoint; now?: number; limit?: number },
): { spaces: MentionCandidate[]; events: MentionCandidate[]; projects: MentionCandidate[] } {
  const now = data.now ?? Date.now();
  // Before anything is typed, fewer per section so both sections show at once.
  const limit = data.limit ?? (query.trim() ? PICKER_LIMIT : 3);
  const distance = (point: { latitude?: number; longitude?: number }) =>
    data.here && typeof point.latitude === "number" && typeof point.longitude === "number"
      ? metres(data.here, { latitude: point.latitude, longitude: point.longitude })
      : Number.MAX_SAFE_INTEGER;
  const seen = new Set<string>();
  const spaces: Ranked[] = [];
  for (const space of data.spaces) {
    if (space.dummy || !space.title.trim() || seen.has(`s:${space.id}`)) continue;
    const match = matchRank(query, space.title, [space.category, space.address, space.city]);
    if (match === null) continue;
    seen.add(`s:${space.id}`);
    const been = space.visitors.includes(data.meId);
    const mine = space.saved || been;
    const mention = spaceMention(space);
    spaces.push({
      candidate: { mention, mine, past: false, badge: space.saved ? "Saved" : been ? "Been there" : undefined, detail: [space.category, mention.area].filter(Boolean).join(" · ") },
      tier: mine ? 0 : 1, match, distance: distance(space), when: 0, name: space.title,
    });
  }
  const events: Ranked[] = [];
  for (const event of data.events) {
    if (event.dummy || !event.title.trim() || seen.has(`e:${event.id}`)) continue;
    const match = matchRank(query, event.title, [event.venue, event.category, event.address]);
    if (match === null) continue;
    seen.add(`e:${event.id}`);
    const end = eventEnd(event);
    const past = end !== undefined && end < now;
    const status = event.rsvp?.mine ?? (event.going ? "going" : null);
    const mine = !past && !!status;
    const mention = eventMention(event);
    const start = event.startsAt ? Date.parse(event.startsAt) : NaN;
    events.push({
      candidate: {
        mention, mine, past,
        badge: mine ? (status === "interested" ? "Interested" : "Going") : past ? "Ended" : undefined,
        detail: [mentionDate(mention.startsAt, [event.date, event.time.split("–")[0]].filter(Boolean).join(", ")), event.venue].filter(Boolean).join(" · "),
      },
      tier: past ? 2 : mine ? 0 : 1, match, distance: distance(event),
      when: Number.isNaN(start) ? 0 : past ? -start : start, name: event.title,
    });
  }
  const projects: Ranked[] = [];
  for (const project of data.projects ?? []) {
    if (!project.title.trim() || seen.has(`p:${project.id}`) || (project.status && project.status !== "published")) continue;
    const match = matchRank(query, project.title, project.interests ?? []);
    if (match === null) continue;
    seen.add(`p:${project.id}`);
    const mine = project.own || project.ownerId === data.meId || project.memberIds.includes(data.meId);
    const mention = projectMention(project);
    projects.push({
      candidate: { mention, mine, past: false, detail: mentionDetail(mention) },
      tier: mine ? 0 : 1, match, distance: 0, when: 0, name: project.title,
    });
  }
  return {
    projects: projects.sort(order).slice(0, limit).map((entry) => entry.candidate),
    spaces: spaces.sort(order).slice(0, limit).map((entry) => entry.candidate),
    events: events.sort(order).slice(0, limit).map((entry) => entry.candidate),
  };
}

/** Message text split into plain runs and "@Name" mentions, for the bubble. */
export function mentionParts(text: string, mentions: MessageMention[] | undefined): ({ text: string; mention?: MessageMention })[] {
  if (!mentions?.length) return [{ text }];
  const parts: { text: string; mention?: MessageMention }[] = [];
  // Longest names first, so "@Garden Café" wins over "@Garden".
  const sorted = [...mentions].sort((a, b) => b.name.length - a.name.length);
  let rest = text;
  while (rest) {
    let best: { index: number; mention: MessageMention } | undefined;
    for (const mention of sorted) {
      const index = rest.indexOf(`@${mention.name}`);
      if (index >= 0 && (!best || index < best.index)) best = { index, mention };
    }
    if (!best) {
      parts.push({ text: rest });
      break;
    }
    if (best.index) parts.push({ text: rest.slice(0, best.index) });
    parts.push({ text: `@${best.mention.name}`, mention: best.mention });
    rest = rest.slice(best.index + best.mention.name.length + 1);
  }
  return parts;
}
