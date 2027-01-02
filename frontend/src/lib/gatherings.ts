/**
 * Events and projects in the UI (docs/specs/events-projects.md): wording shared by the
 * composers and pages, date/time helpers, the mapping from core views to `EventItem`/`Project`,
 * and the browser-local fixture implementation used by the demo.
 *
 * Production logic (encryption, signatures, validation, calendar files for real events) lives
 * in the shared Rust core; the fixture path below only keeps the demo usable without a server.
 */
import { language, t, type MessageKey, type MessageParams } from "./i18n";
import { locale } from "./i18n/format";
import { demo, saveDemo } from "./demo";
import { showFixtureMedia, forgetRemoteMedia, type PostMediaView } from "./demo-post-store";
import type { PreparedPostMedia } from "./demo-post-media";
import { similarEvents } from "./similar-events";
import { placeProblem } from "./event-space";
import type { EventAttendee, EventsBackend, ItemMedia, ItemNotice, ProjectsBackend, PublishResult } from "./backend/types";
import type { AddressVisibility, ConferenceSummary, EventArea, ImportedChange, EventBody, EventItem, ItemAudience, ListingSource, Project, ProjectBody, RsvpStatus, SignupApproval, SignupQuestion, WhoCanJoin } from "./types";

// ---- wording (the Apple app uses the same copy) ---------------------------------------------

/** A message key without placeholders (data tables of keys; `t(key)` needs no values). */
export type PlainKey = { [K in MessageKey]: MessageParams[K] extends undefined ? K : never }[MessageKey];

/** Audience choices: value, label key, hint key (`t()` them when rendering). */
export const EVENT_AUDIENCES: [ItemAudience, PlainKey, PlainKey][] = [
  ["public", "events.audienceEveryone", "events.audiencePublicHint"],
  ["met", "events.audienceMet", "events.audienceMetHint"],
  ["close", "events.audienceClose", "events.audienceCloseHint"],
  ["invited", "events.audienceInvited", "events.audienceInvitedHint"],
];
export const PROJECT_AUDIENCES = EVENT_AUDIENCES.filter(([value]) => value !== "invited");
export const AUDIENCE_BADGE: Record<ItemAudience, PlainKey> = {
  public: "events.badgePublic",
  met: "events.audienceMet",
  close: "events.audienceClose",
  invited: "events.badgeInvited",
};
export const RSVP_LABELS = {
  join: "events.rsvpJoin", leave: "events.rsvpLeave", interested: "events.rsvpInterested", notGoing: "events.rsvpNotGoing",
  ask: "events.rsvpAsk", pending: "events.rsvpPending", declined: "events.rsvpDeclined",
} as const satisfies Record<string, PlainKey>;
export const NOTICE_TEXT: Record<ItemNotice["kind"], (title: string, count?: number) => string> = {
  rush: (title, count) => t("events.noticeRush", { title, count: count ?? 1 }),
  invited: (title) => t("events.noticeInvited", { title }),
  changed: (title) => t("events.noticeChanged", { title }),
  cancelled: (title) => t("events.noticeCancelled", { title }),
  signup: (title) => t("events.noticeSignup", { title }),
  accepted: (title) => t("events.noticeAccepted", { title }),
  declined: (title) => t("events.noticeDeclined", { title }),
};

// ---- address and sign-ups (docs/specs/events-projects.md "Address and sign-ups") --------------

/** The area circle's radius (the server's `AREA_RADIUS_M`). */
export const AREA_RADIUS_M = 500;
/** Who sees the address: value, label key, hint key. */
export const ADDRESS_CHOICES: [AddressVisibility, PlainKey, PlainKey][] = [
  ["attendees", "events.addressAttendees", "events.addressAttendeesHint"],
  ["everyone", "events.addressEveryone", "events.addressEveryoneHint"],
];
export const MAX_QUESTIONS = 10;
export const MAX_QUESTION = 200;
export const MAX_ANSWER = 1000;
export const APPROVAL_TEXT: Record<SignupApproval, PlainKey> = { pending: "events.approvalPending", accepted: "events.approvalAccepted", declined: "events.approvalDeclined" };

/** An event's sign-up questions (empty when it has no form). */
export const questionsOf = (event: Pick<EventItem, "body">): SignupQuestion[] => event.body?.signup?.questions ?? [];
/** Signing up opens the form (questions) or asks the host (approval). */
export const needsSignupForm = (event: Pick<EventItem, "body">) => questionsOf(event).length > 0;
/** Whether your sign-up to this event waits for the host right now. */
export const joinWaits = (id: string) => demo.events.find((event) => event.id === id)?.rsvp?.approval === "pending";
export const needsApproval = (event: Pick<EventItem, "body">) => !!event.body?.signup?.approval;
/** A fresh question id (letters and digits, unique within the form). */
export function questionId(existing: SignupQuestion[]): string {
  let n = existing.length + 1;
  while (existing.some((q) => q.id === `q${n}`)) n++;
  return `q${n}`;
}
/** Required questions answered, nothing too long (the core checks again before sealing). */
export function checkAnswers(questions: SignupQuestion[], answers: Record<string, string>): string | null {
  for (const q of questions) {
    const a = (answers[q.id] ?? "").trim();
    if (q.required && !a) return "answers_required";
    if (a.length > MAX_ANSWER) return "answer_too_long";
  }
  return null;
}

const ITEM_ERRORS: [RegExp, PlainKey][] = [
  [/address_required/, "events.errorAddressRequired"],
  [/space_required/, "events.errorSpaceRequired"],
  [/online_link_required/, "events.errorOnlineLinkRequired"],
  [/invalid_event_place/, "events.errorInvalidPlace"],
  [/invalid_event_time/, "events.errorInvalidTime"],
  [/invalid_external_link|invalid_link/, "events.errorInvalidLink"],
  [/title_required/, "events.errorTitleRequired"],
  [/invites_required/, "events.errorInvitesRequired"],
  [/invite_not_connected/, "events.errorInviteNotConnected"],
  [/audience_change_not_allowed/, "events.errorAudienceChange"],
  [/event_rate_limited/, "events.errorEventRateLimited"],
  [/project_rate_limited/, "events.errorProjectRateLimited"],
  [/item_edit_rate_limited/, "events.errorEditRateLimited"],
  [/guest_event_limit/, "events.errorGuestEventLimit"],
  [/rsvp_rate_limited/, "events.errorRsvpRateLimited"],
  [/public_posting_paused/, "events.errorPublicPaused"],
  [/account_suspended/, "events.errorSuspended"],
  [/account_required/, "events.errorAccountRequired"],
  [/event_over/, "events.errorEventOver"],
  [/item_not_editable/, "events.errorNotEditable"],
  [/too_many_media/, "events.errorTooManyMedia"],
  [/host_only/, "events.errorHostOnly"],
  [/answers_required/, "events.errorAnswersRequired"],
  [/answer_too_long/, "events.errorAnswerTooLong"],
  [/event_plus_only/, "events.errorPlusOnly"],
  [/signup_declined/, "events.errorSignupDeclined"],
  [/address_choice_public_only/, "events.errorAddressChoicePublic"],
  [/question_required|invalid_signup/, "events.errorQuestionRequired"],
  [/too_many_questions/, "events.errorTooManyQuestions"],
  [/no_signup/, "events.errorNoSignup"],
  [/transport_failed/, "events.errorTransport"],
];
export function itemError(error: unknown, fallback?: string): string {
  const message = error instanceof Error ? error.message : String(error);
  for (const [pattern, key] of ITEM_ERRORS) if (pattern.test(message)) return t(key);
  return fallback ?? t("events.errorGeneric");
}

// ---- dates ------------------------------------------------------------------------------------

export function localTimeZone(): string {
  try {
    return Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC";
  } catch {
    return "UTC";
  }
}
const pad = (n: number) => String(Math.abs(n)).padStart(2, "0");
/** `YYYY-MM-DD` + `HH:MM` in this browser's time zone → RFC 3339 with the local offset. */
export function toRfc3339(date: string, time: string): string {
  const local = new Date(`${date}T${time}:00`);
  if (Number.isNaN(local.getTime())) return "";
  const offset = -local.getTimezoneOffset();
  const sign = offset >= 0 ? "+" : "-";
  return `${date}T${time}:00${sign}${pad(Math.trunc(offset / 60))}:${pad(offset % 60)}`;
}
/** The time of day of an instant, as reminders show it. */
export const eventTimeText = (at: number) => new Date(at).toLocaleTimeString(language() === "en" ? "en-GB" : locale(), { hour: "2-digit", minute: "2-digit" });
/** RFC 3339 → the local `YYYY-MM-DD` and `HH:MM` the date/time inputs show. */
export function fromRfc3339(value: string | undefined): { date: string; time: string } {
  const d = value ? new Date(value) : new Date(NaN);
  if (Number.isNaN(d.getTime())) return { date: "", time: "" };
  return { date: `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`, time: `${pad(d.getHours())}:${pad(d.getMinutes())}` };
}
/** English keeps its day-month order ("Sat 14 Dec", "19:00"); other languages use their own. */
const dateLocale = () => (language() === "en" ? "en-GB" : locale());
const DAY_MS = 86_400_000;
/** Midnight to midnight, in the event's own time zone when it has one: whole days, so no clock times. */
function wholeDays(startsAt: string, endsAt: string, timeZone?: string): boolean {
  const clock = new Intl.DateTimeFormat("en-GB", { hour: "2-digit", minute: "2-digit", hourCycle: "h23", timeZone });
  return Date.parse(endsAt) > Date.parse(startsAt) && [startsAt, endsAt].every((at) => clock.format(new Date(at)) === "00:00");
}
/** "Sat 14 Dec"; an event over several days "27–30 Dec" (an end at midnight belongs to the day before). */
export function eventDateLabel(startsAt: string, endsAt?: string, timeZone?: string) {
  const start = new Date(startsAt), end = new Date(endsAt ? Date.parse(endsAt) - 1 : startsAt);
  if (endsAt && end.getTime() - start.getTime() >= DAY_MS)
    return new Intl.DateTimeFormat(dateLocale(), { month: "short", day: "numeric", timeZone: wholeDays(startsAt, endsAt, timeZone) ? timeZone : undefined }).formatRange(start, end);
  return start.toLocaleDateString(dateLocale(), { weekday: "short", month: "short", day: "numeric", timeZone: endsAt && wholeDays(startsAt, endsAt, timeZone) ? timeZone : undefined });
}
/** "19:00–22:00", past midnight "22:00 – Sun 6 Dec 02:00", over days "Fri 18:00 – Sun 14:00", and nothing for whole days. */
export function eventTimeLabel(startsAt: string, endsAt: string, timeZone?: string) {
  if (wholeDays(startsAt, endsAt, timeZone)) return "";
  const time = (value: string) => new Date(value).toLocaleTimeString(dateLocale(), { hour: "2-digit", minute: "2-digit" });
  const weekday = (value: string) => new Date(value).toLocaleDateString(dateLocale(), { weekday: "short" });
  if (Date.parse(endsAt) - 1 - Date.parse(startsAt) >= DAY_MS) return `${weekday(startsAt)} ${time(startsAt)} – ${weekday(endsAt)} ${time(endsAt)}`;
  const sameDay = new Date(startsAt).toDateString() === new Date(endsAt).toDateString();
  return sameDay ? `${time(startsAt)}–${time(endsAt)}` : `${time(startsAt)} – ${eventDateLabel(endsAt)} ${time(endsAt)}`;
}

/** The host name shown next to an external link ("Tickets / details on lu.ma"); never fetched. */
export function linkHost(url: string): string | null {
  try {
    const host = new URL(url).hostname;
    return host.replace(/^www\./, "") || null;
  } catch {
    return null;
  }
}
export const externalLabel = (host: string | null) => host ? t("events.externalLinkOn", { host }) : t("events.externalLink");
export const validHttps = (url: string) => /^https:\/\/[^\s]{3,}$/.test(url.trim()) && url.length <= 2000;

// ---- core views → UI items ---------------------------------------------------------------------

/** One event or project as the shared core returns it (`events`, `event_get`, `author_items`). */
export interface CoreItemView {
  id: string;
  kind?: "event" | "project";
  author?: string;
  author_id?: string;
  listing_source?: ListingSource;
  author_key?: string;
  created_at?: string;
  body_access?: string;
  visibility?: "public" | "private";
  audience_kind?: "met" | "close" | "invited" | null;
  item?: (EventBody & ProjectBody & Record<string, unknown>) | null;
  space_id?: string | null;
  space_photos?: import("./types").SpacePhoto[] | null;
  card_cover?: "thumb" | "poster" | "full" | null;
  media?: { index: number; mime: string; size: number; preview: boolean; feed?: boolean; poster?: boolean }[] | null;
  labels?: { index: number; ai: boolean }[] | null;
  /** A community listing this account joined (its private, synced list). */
  joined?: boolean;
  /** Interested: private, kept in the encrypted preferences, never sent to the server. */
  interested?: boolean;
  who_can_join?: WhoCanJoin;
  rsvp?: { going: number; interested: number; mine: RsvpStatus | null; connections_going: { id: string; username: string }[]; approval?: SignupApproval | null; pending?: number; may_ask_again?: boolean } | null;
  /** Signed-out catalog: the area circle of a hidden address (signed in, the core puts it into `item.place.area`). */
  area?: EventArea | null;
  invitees?: string[] | null;
  imported?: { feed_kind?: string; revision?: number; cancelled?: boolean; change?: ImportedChange | null; page_url?: string } | null;
  conference?: ConferenceWire | null;
  revision?: number;
  status?: string | null;
  moderation?: { reason?: string } | null;
}

/** The conference summary as the server sends it (snake_case). */
export interface ConferenceWire {
  id: string; name: string; short_name: string; parent_event_id: string; ticket_required?: boolean; timezone: string;
  starts_on: string; ends_on: string; session_count?: number;
  source: { name: string; url: string; licence?: string; attribution: string };
}
export function toConference(wire: ConferenceWire): ConferenceSummary {
  return {
    id: wire.id, name: wire.name, shortName: wire.short_name, parentEventId: wire.parent_event_id,
    ticketRequired: wire.ticket_required === true, timezone: wire.timezone, startsOn: wire.starts_on, endsOn: wire.ends_on,
    sessionCount: wire.session_count ?? 0, source: wire.source,
  };
}

export function audienceOf(view: CoreItemView): ItemAudience {
  if (view.visibility === "public") return "public";
  return view.audience_kind === "close" ? "close" : view.audience_kind === "invited" ? "invited" : "met";
}

/** `person` maps an account id and username to the UI's person id and shown name. */
export function toEventItem(view: CoreItemView, ownId: string | undefined, person: (id: string, username: string) => { id: string; name: string }, hostPerson?: string): EventItem | null {
  const body = view.item;
  if (view.body_access !== "available" || !body || typeof body.starts_at !== "string") return null;
  // A place only attendees see: everyone else gets the area circle instead of the address.
  const hidden = body.place?.visibility === "attendees" && !body.place.address;
  const area = hidden ? body.place?.area ?? view.area ?? undefined : undefined;
  const lat = hidden ? area?.lat_e6 : body.place?.lat_e6, lon = hidden ? area?.lon_e6 : body.place?.lon_e6;
  const cover = view.media?.[0];
  const status = view.status && view.status !== "published" && view.status !== "development_fixture" ? view.status as EventItem["status"] : undefined;
  const own = !!view.author_id && view.author_id === ownId;
  return {
    id: view.id,
    parentEventId: body.parent_event_id,
    live: true,
    title: body.title,
    description: body.text,
    startsAt: body.starts_at,
    endsAt: body.ends_at,
    date: eventDateLabel(body.starts_at, body.ends_at, view.conference?.timezone),
    time: eventTimeLabel(body.starts_at, body.ends_at, view.conference?.timezone),
    externalUrl: body.external?.url,
    venue: hidden ? "" : body.place?.label ?? "",
    address: hidden ? "" : body.place?.address ?? "",
    ...(typeof lat === "number" && typeof lon === "number" ? { latitude: lat / 1e6, longitude: lon / 1e6 } : {}),
    ...(hidden ? { addressHidden: true } : {}),
    ...(area ? { area: { latitude: area.lat_e6 / 1e6, longitude: area.lon_e6 / 1e6, radiusM: area.radius_m } } : {}),
    listingSource: view.listing_source,
    hostId: hostPerson,
    host: own || view.listing_source ? (body.speakers?.length ? body.speakers.join(", ") : undefined) : view.author,
    ...((body.ticket_required ?? view.conference?.ticket_required) === true ? { ticketRequired: true } : {}),
    ...(typeof body.room === "string" && body.room ? { room: body.room } : {}),
    ...(body.cancelled === true || view.imported?.cancelled === true ? { cancelled: true } : {}),
    ...(view.imported ? { imported: {
      feedKind: view.imported.feed_kind === "self_organised" ? "self_organised" as const : "official" as const,
      revision: view.imported.revision ?? 0,
      change: view.imported.change ?? null,
      cancelled: view.imported.cancelled === true || body.cancelled === true,
      pageUrl: view.imported.page_url ?? view.listing_source?.url,
    } } : {}),
    ...(view.conference ? { conference: toConference(view.conference) } : {}),
    spaceId: view.space_id ?? "",
    photos: view.space_photos ?? undefined,
    image: "",
    category: "",
    ...(view.who_can_join ? { whoCanJoin: view.who_can_join } : {}),
    attendees: [],
    going: view.rsvp?.mine === "going" || view.joined === true,
    interested: view.interested === true || view.rsvp?.mine === "interested",
    x: 0,
    y: 0,
    body: body as EventBody,
    audience: audienceOf(view),
    invitees: view.invitees ?? undefined,
    own,
    revision: view.revision ?? 0,
    rsvp: view.listing_source ? undefined : {
      going: view.rsvp?.going ?? 0,
      interested: view.rsvp?.interested ?? 0,
      mine: view.rsvp?.mine ?? null,
      connectionsGoing: (view.rsvp?.connections_going ?? []).map((p) => person(p.id, p.username)),
      approval: view.rsvp?.may_ask_again ? null : view.rsvp?.approval ?? null,
      pending: view.rsvp?.pending ?? 0,
    },
    ...(cover ? { cover: cover.mime.startsWith("video/") ? "video" as const : "image" as const } : {}),
    ...((view.labels ?? []).some((l) => l?.ai) ? { ai: true } : {}),
    ...(status ? { status, moderationReason: view.moderation?.reason || undefined } : {}),
    interests: body.interests ?? [],
  };
}

export function toProject(view: CoreItemView, ownId: string | undefined, memberId: string): Project | null {
  const body = view.item;
  if (view.body_access !== "available" || !body || typeof body.title !== "string") return null;
  const status = view.status && view.status !== "published" && view.status !== "development_fixture" ? view.status as Project["status"] : undefined;
  return {
    id: view.id,
    title: body.title,
    description: body.text ?? "",
    image: "",
    memberIds: [memberId],
    spaceId: "",
    body: { title: body.title, text: body.text ?? "", ...(body.links ? { links: body.links } : {}), ...(body.interests ? { interests: body.interests } : {}) },
    audience: audienceOf(view) === "close" ? "close" : audienceOf(view) === "public" ? "public" : "met",
    ownerId: memberId,
    own: view.author_id === ownId,
    links: body.links ?? [],
    interests: body.interests ?? [],
    mediaCount: view.media?.length ?? 0,
    ...((view.labels ?? []).some((l) => l?.ai) ? { ai: true } : {}),
    ...(status ? { status, moderationReason: view.moderation?.reason || undefined } : {}),
  };
}

/** Projects shown in this session (real: fetched per profile; fixtures: created here). */
export const itemProjects = new Map<string, Project>();

// ---- the browser-local demo ---------------------------------------------------------------------

function views(media: PreparedPostMedia[]): PostMediaView[] {
  return media.map(({ kind, file, thumbnail, feed, poster, width, height, duration }) => ({
    kind,
    source: URL.createObjectURL(file),
    feed: URL.createObjectURL(feed ?? thumbnail),
    thumbnail: URL.createObjectURL(thumbnail),
    ...(poster ? { poster: URL.createObjectURL(poster) } : {}),
    width,
    height,
    duration,
  }));
}
const prepared = (media: ItemMedia[]) => media.filter((m): m is PreparedPostMedia => !("keep" in m));

/** The demo's own copy of the server rules (the real build gets them from the core). */
function checkEvent(body: EventBody) {
  if (!body.title.trim()) throw new Error("title_required");
  if (!body.place && !body.online) throw new Error("address_required");
  if (body.place && body.place.address.trim().length < 3) throw new Error("address_required");
  if (placeProblem(body, (id) => demo.spaces.some((space) => space.id === id))) throw new Error("space_required");
  for (const q of body.signup?.questions ?? []) if (!q.text.trim() || q.text.length > MAX_QUESTION) throw new Error("question_required");
  if ((body.signup?.questions?.length ?? 0) > MAX_QUESTIONS) throw new Error("too_many_questions");
  if (body.online && !validHttps(body.online.url)) throw new Error("online_link_required");
  if (body.external && !validHttps(body.external.url)) throw new Error("invalid_external_link");
  const start = new Date(body.starts_at), end = new Date(body.ends_at);
  if (!(end > start) || end.getTime() < Date.now()) throw new Error("invalid_event_time");
}

export function demoIcs(item: EventItem): string {
  const utc = (value: string) => new Date(value).toISOString().replace(/[-:]/g, "").replace(/\.\d{3}/, "");
  const text = (value: string) => value.replace(/\\/g, "\\\\").replace(/;/g, "\\;").replace(/,/g, "\\,").replace(/\n/g, "\\n");
  const start = item.startsAt ?? new Date().toISOString();
  const end = item.endsAt ?? start;
  return [
    "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//SocialHub//Events demo//EN", "BEGIN:VEVENT",
    `UID:${item.id}@socialhub.events`, `DTSTAMP:${utc(new Date().toISOString())}`, `DTSTART:${utc(start)}`, `DTEND:${utc(end)}`,
    `SUMMARY:${text(item.title)}`, `DESCRIPTION:${text(item.description)}`, `LOCATION:${text(item.address || item.body?.online?.url || "")}`,
    "END:VEVENT", "END:VCALENDAR", "",
  ].join("\r\n");
}

/**
 * The calendar file for a going or an interested answer: interested is tentative and free, so it
 * doesn't block time; the sequence goes up, so importing it again updates the same entry (same UID)
 * instead of adding a second one.
 */
export function withAvailability(ics: string, status: "going" | "interested", now = Date.now()): string {
  const lines = ics.split(/\r?\n/).filter((line) => !/^(STATUS|TRANSP|SEQUENCE):/.test(line));
  const end = lines.indexOf("END:VEVENT");
  if (end < 0) return ics;
  lines.splice(end, 0,
    status === "interested" ? "STATUS:TENTATIVE" : "STATUS:CONFIRMED",
    status === "interested" ? "TRANSP:TRANSPARENT" : "TRANSP:OPAQUE",
    `SEQUENCE:${Math.floor(now / 60000)}`);
  return lines.join("\r\n");
}

export function fileName(title: string) {
  return `${title.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, "-").replace(/^-|-$/g, "").slice(0, 60) || "event"}.ics`;
}

export const fixtureEvents: EventsBackend = {
  async refresh() {},
  async similar(query) { return similarEvents(demo.events, query); },
  async save({ body, audience, invitees, media, id }): Promise<PublishResult> {
    checkEvent(body);
    const existing = id ? demo.events.find((e) => e.id === id) : undefined;
    const eventId = existing?.id ?? crypto.randomUUID();
    const fresh = prepared(media);
    if (fresh.length) showFixtureMedia(eventId, views(fresh));
    else if (!media.length && existing) forgetRemoteMedia(eventId);
    const item: EventItem = {
      ...(existing ?? { attendees: [], going: false, spaceId: "", category: "", image: "", x: 0, y: 0, venue: "" }),
      id: eventId,
      hostId: "me",
      host: undefined,
      title: body.title.trim(),
      description: body.text,
      startsAt: body.starts_at,
      endsAt: body.ends_at,
      date: eventDateLabel(body.starts_at, body.ends_at),
      time: eventTimeLabel(body.starts_at, body.ends_at),
      address: body.place?.address ?? "",
      venue: body.place?.label ?? "",
      spaceId: body.place?.space_id ?? "",
      externalUrl: body.external?.url,
      ticketRequired: body.ticket_required === true,
      ...(body.place?.lat_e6 !== undefined && body.place.lon_e6 !== undefined ? { latitude: body.place.lat_e6 / 1e6, longitude: body.place.lon_e6 / 1e6 } : { latitude: undefined, longitude: undefined }),
      image: existing && !fresh.length && media.length ? existing.image : "",
      body,
      audience,
      invitees,
      own: true,
      whoCanJoin: body.who_can_join ?? existing?.whoCanJoin,
      revision: existing ? (existing.revision ?? 0) + 1 : 0,
      rsvp: existing?.rsvp ?? { going: 0, interested: 0, mine: null, connectionsGoing: [] },
      cover: fresh[0]?.kind ?? (media.length ? existing?.cover : undefined),
      interests: body.interests ?? [],
    };
    if (existing) Object.assign(existing, item);
    else demo.events.unshift(item);
    saveDemo();
    return { id: eventId, status: "published" };
  },
  async remove(id) {
    demo.events = demo.events.filter((e) => e.id !== id);
    forgetRemoteMedia(id);
    saveDemo();
  },
  async signup(id, answers) {
    const item = demo.events.find((e) => e.id === id);
    if (!item) return;
    const problem = checkAnswers(questionsOf(item), answers);
    if (problem) throw new Error(problem);
    await fixtureEvents.rsvp(id, "going");
    // The demo has no host on the other side: an approval sign-up stays waiting.
    if (needsApproval(item) && item.rsvp) {
      item.rsvp.going--;
      item.going = false;
      item.rsvp.approval = "pending";
      saveDemo();
    }
  },
  async decide() {},
  async decideAll(id, _people, _decision, who) {
    return who ? fixtureEvents.joining!.set(id, who) : fixtureEvents.joining!.get(id);
  },
  joining: {
    async get(id) { return { who: demo.events.find((e) => e.id === id)?.whoCanJoin ?? "everyone", waiting: 0, rushUntil: null }; },
    async set(id, who) {
      const item = demo.events.find((e) => e.id === id);
      if (item) { item.whoCanJoin = who; saveDemo(); }
      return { who, waiting: 0, rushUntil: null };
    },
  },
  async rsvp(id, status) {
    const item = demo.events.find((e) => e.id === id);
    if (!item) return;
    if (item.rsvp?.approval === "pending") {
      item.rsvp.going++;
      item.rsvp.approval = null;
    }
    const rsvp = item.rsvp ?? { going: item.attendees.length + (item.going ? 1 : 0), interested: 0, mine: item.going ? "going" as const : null, connectionsGoing: item.attendees.map((person) => ({ id: person, name: "" })) };
    if (rsvp.mine === "going") rsvp.going--;
    if (rsvp.mine === "interested") rsvp.interested--;
    rsvp.mine = status;
    if (status === "going") rsvp.going++;
    if (status === "interested") rsvp.interested++;
    item.rsvp = rsvp;
    item.going = status === "going";
    // Going, not going and leaving replace "interested" (it is private and separate).
    if (status !== "interested") item.interested = false;
    saveDemo();
  },
  async interest(id, interested) {
    const item = demo.events.find((e) => e.id === id);
    if (!item) return;
    if (interested && item.going) {
      item.going = false;
      if (item.rsvp?.mine === "going") { item.rsvp.going--; item.rsvp.mine = null; }
      if (item.listingSource) demo.joinedListings = (demo.joinedListings ?? []).filter((known) => known !== id);
    }
    item.interested = interested;
    saveDemo();
  },
  async attendees(id): Promise<EventAttendee[]> {
    const item = demo.events.find((e) => e.id === id);
    return item?.rsvp?.mine === "going" ? [{ id: "me", name: demo.me.name, status: "going" }] : [];
  },
  async ics(id) {
    const item = demo.events.find((e) => e.id === id);
    if (!item) throw new Error("unavailable");
    return { ics: demoIcs(item), filename: fileName(item.title) };
  },
  async notices() { return []; },
  async seen() {},
  linkHost,
  async report(id) {
    demo.events = demo.events.filter((e) => e.id !== id);
    saveDemo();
  },
};

export const fixtureProjects: ProjectsBackend = {
  async of(personId) {
    return demo.projects.filter((p) => p.memberIds.includes(personId) || (personId === "me" && p.own));
  },
  async save({ body, audience, media, id }) {
    if (!body.title.trim()) throw new Error("title_required");
    if ((body.links ?? []).some((l) => !validHttps(l.url))) throw new Error("invalid_link");
    const existing = id ? demo.projects.find((p) => p.id === id) : undefined;
    const projectId = existing?.id ?? crypto.randomUUID();
    const fresh = prepared(media);
    if (fresh.length) showFixtureMedia(projectId, views(fresh));
    const project: Project = {
      ...(existing ?? { memberIds: ["me"], spaceId: "", image: "" }),
      id: projectId,
      title: body.title.trim(),
      description: body.text,
      body,
      audience: audience === "invited" ? "met" : audience,
      own: true,
      ownerId: "me",
      links: body.links ?? [],
      interests: body.interests ?? [],
      mediaCount: media.length,
      image: existing && !fresh.length && media.length ? existing.image : "",
    };
    if (existing) Object.assign(existing, project);
    else demo.projects.unshift(project);
    saveDemo();
    return { id: projectId, status: "published" };
  },
  async remove(id) {
    demo.projects = demo.projects.filter((p) => p.id !== id);
    forgetRemoteMedia(id);
    saveDemo();
  },
  async report(id) {
    demo.projects = demo.projects.filter((p) => p.id !== id);
    saveDemo();
  },
};

/** Offer a calendar file for download (a Blob URL; nothing leaves the device). */
export function downloadIcs({ ics, filename }: { ics: string; filename: string }) {
  const url = URL.createObjectURL(new Blob([ics], { type: "text/calendar;charset=utf-8" }));
  const a = document.createElement("a");
  a.href = url;
  a.download = filename;
  a.rel = "noopener";
  document.body.append(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 10_000);
}
