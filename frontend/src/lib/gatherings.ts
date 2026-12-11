/**
 * Events and projects in the UI (docs/specs/events-projects.md): wording shared by the
 * composers and pages, date/time helpers, the mapping from core views to `EventItem`/`Project`,
 * and the browser-local fixture implementation used by the demo.
 *
 * Production logic (encryption, signatures, validation, calendar files for real events) lives
 * in the shared Rust core; the fixture path below only keeps the demo usable without a server.
 */
import { demo, saveDemo } from "./demo";
import { showFixtureMedia, forgetRemoteMedia, type PostMediaView } from "./demo-post-store";
import type { PreparedPostMedia } from "./demo-post-media";
import { similarEvents } from "./similar-events";
import type { EventAttendee, EventsBackend, ItemMedia, ItemNotice, ProjectsBackend, PublishResult } from "./backend/types";
import type { AddressVisibility, EventArea, EventBody, EventItem, ItemAudience, ListingSource, Project, ProjectBody, RsvpStatus, SignupApproval, SignupQuestion } from "./types";

// ---- wording (the Apple app uses the same copy) ---------------------------------------------

export const EVENT_AUDIENCES: [ItemAudience, string, string][] = [
  ["public", "Everyone", "Public: anyone can find it, also on the map."],
  ["met", "People you’ve met", "End-to-end encrypted: only people you’ve met in person."],
  ["close", "Close friends", "End-to-end encrypted: only your close friends."],
  ["invited", "Only people I invite", "End-to-end encrypted: only the people you pick."],
];
export const PROJECT_AUDIENCES = EVENT_AUDIENCES.filter(([value]) => value !== "invited");
export const AUDIENCE_BADGE: Record<ItemAudience, string> = {
  public: "Public",
  met: "People you’ve met",
  close: "Close friends",
  invited: "Invited only",
};
export const ONLINE_NUDGE_TITLE = "Events work noticeably better in person";
export const ONLINE_NUDGE =
  "People who meet face to face get to know each other far better. Could this happen somewhere you can all meet? If it really has to be online, add the link people use to join.";
export const EXTERNAL_HINT = "Add the link to the event page. SocialHub never opens or copies that page: you enter the details here yourself.";
export const RSVP_LABELS = {
  join: "Join event", leave: "Going · Leave event", interested: "Interested", notGoing: "Not going",
  ask: "Ask to join", pending: "Waiting for the host · Withdraw", declined: "The host declined your sign-up.",
};
export const NOTICE_TEXT: Record<ItemNotice["kind"], (title: string) => string> = {
  invited: (title) => `You’re invited to ${title}.`,
  changed: (title) => `${title} has changed. Check the time and place.`,
  cancelled: (title) => `${title} was cancelled.`,
  signup: (title) => `Someone asked to join ${title}.`,
  accepted: (title) => `You’re in! The host accepted your sign-up for ${title}.`,
  declined: (title) => `The host declined your sign-up for ${title}.`,
};

// ---- address and sign-ups (docs/specs/events-projects.md "Address and sign-ups") --------------

/** The area circle's radius (the server's `AREA_RADIUS_M`). */
export const AREA_RADIUS_M = 500;
export const ADDRESS_CHOICE_LEGEND = "Who sees the address";
export const ADDRESS_CHOICES: [AddressVisibility, string, string][] = [
  ["attendees", "Only people who sign up", "Everyone else sees an area of about 500 m on the map, not the exact place."],
  ["everyone", "Show it to everyone", "Anyone who can see the event sees the address."],
];
export const ADDRESS_PRIVATE_HINT = "Only the people who can see this event see the address.";
export const ADDRESS_HIDDEN = "The exact address is shown to people who sign up.";
export const ADDRESS_PENDING = "You’ll see the exact address once the host accepts your sign-up.";
export const ADDRESS_AREA = "Somewhere in this area";
export const SIGNUP_LEGEND = "Sign-ups";
export const APPROVAL_LABEL = "Approve each sign-up";
export const APPROVAL_HINT = "People who sign up wait until you accept them.";
export const QUESTIONS_LABEL = "Questions for people who sign up (optional)";
export const QUESTIONS_HINT = "Only you see the answers. They’re deleted 30 days after the event.";
export const ADD_QUESTION = "Add a question";
export const REQUIRED_LABEL = "Required";
export const SIGNUP_FORM_HINT = "Only the host sees your answers.";
export const MAX_QUESTIONS = 10;
export const MAX_QUESTION = 200;
export const MAX_ANSWER = 1000;
export const HOST_LIST_HINT = "Only you as the host see this list and the answers.";
export const APPROVAL_TEXT: Record<SignupApproval, string> = { pending: "Waiting for you", accepted: "Accepted", declined: "Declined" };

/** An event's sign-up questions (empty when it has no form). */
export const questionsOf = (event: Pick<EventItem, "body">): SignupQuestion[] => event.body?.signup?.questions ?? [];
/** Signing up opens the form (questions) or asks the host (approval). */
export const needsSignupForm = (event: Pick<EventItem, "body">) => questionsOf(event).length > 0;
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

const ITEM_ERRORS: [RegExp, string][] = [
  [/address_required/, "Add the address where you’ll meet. Events are about meeting in person."],
  [/online_link_required/, "Add the link people use to join online (starting with https://)."],
  [/invalid_event_place/, "Choose either an address or an online link."],
  [/invalid_parent_event/, "Choose one of your events as the conference."],
  [/invalid_event_time/, "Check the times: the event has to end after it starts, and it can’t be over already."],
  [/invalid_external_link|invalid_link/, "Links have to start with https://."],
  [/title_required/, "Give it a title."],
  [/invites_required/, "Choose at least one person to invite."],
  [/invite_not_connected/, "You can only invite people you’re connected with."],
  [/audience_change_not_allowed/, "Who can see it can’t be changed after it was created. Delete it and create it again."],
  [/event_rate_limited/, "You’ve created a lot of events recently. Try again later. Your draft is still here."],
  [/project_rate_limited/, "You’ve created a lot of projects recently. Try again later. Your draft is still here."],
  [/item_edit_rate_limited/, "You’ve made a lot of changes recently. Try again in a few minutes."],
  [/rsvp_rate_limited/, "That was a lot of answers at once. Try again in a moment."],
  [/public_posting_paused/, "Public posting is paused for your account. Choose People you’ve met or Close friends, or try later. Your draft is still here."],
  [/account_suspended/, "Your account is suspended, so you can’t create anything right now."],
  [/account_required/, "Create an account to create events and projects or to answer invitations."],
  [/event_over/, "This event is already over."],
  [/item_not_editable/, "This can’t be changed while it’s being checked. Try again in a moment."],
  [/too_many_media/, "Events have one cover photo or video."],
  [/host_only/, "Only the host sees who is coming."],
  [/answers_required/, "Answer the required questions."],
  [/answer_too_long/, "Answers can be at most 1,000 characters."],
  [/signup_declined/, "The host declined your sign-up for this event."],
  [/address_choice_public_only/, "Only public events can hide the address."],
  [/question_required|invalid_signup/, "Each question needs some text."],
  [/too_many_questions/, "An event can have at most 10 questions."],
  [/no_signup/, "This sign-up is no longer there."],
  [/transport_failed/, "The server can’t be reached. Check your connection."],
];
export function itemError(error: unknown, fallback = "Something went wrong. Try again."): string {
  const message = error instanceof Error ? error.message : String(error);
  for (const [pattern, text] of ITEM_ERRORS) if (pattern.test(message)) return text;
  return fallback;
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
/** RFC 3339 → the local `YYYY-MM-DD` and `HH:MM` the date/time inputs show. */
export function fromRfc3339(value: string | undefined): { date: string; time: string } {
  const d = value ? new Date(value) : new Date(NaN);
  if (Number.isNaN(d.getTime())) return { date: "", time: "" };
  return { date: `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`, time: `${pad(d.getHours())}:${pad(d.getMinutes())}` };
}
export function eventDateLabel(startsAt: string) {
  return new Date(startsAt).toLocaleDateString("en-GB", { weekday: "short", month: "short", day: "numeric" });
}
export function eventTimeLabel(startsAt: string, endsAt: string) {
  const time = (value: string) => new Date(value).toLocaleTimeString("en-GB", { hour: "2-digit", minute: "2-digit" });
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
export const externalLabel = (host: string | null) => host ? `Tickets / details on ${host}` : "Tickets / details";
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
  card_cover?: "thumb" | "poster" | "full" | null;
  media?: { index: number; mime: string; size: number; preview: boolean; feed?: boolean; poster?: boolean }[] | null;
  labels?: { index: number; ai: boolean }[] | null;
  rsvp?: { going: number; interested: number; mine: RsvpStatus | null; connections_going: { id: string; username: string }[]; approval?: SignupApproval | null; pending?: number } | null;
  /** Signed-out catalog: the area circle of a hidden address (signed in, the core puts it into `item.place.area`). */
  area?: EventArea | null;
  invitees?: string[] | null;
  revision?: number;
  status?: string | null;
  moderation?: { reason?: string } | null;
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
    date: eventDateLabel(body.starts_at),
    time: eventTimeLabel(body.starts_at, body.ends_at),
    externalUrl: body.external?.url,
    venue: hidden ? "" : body.place?.label ?? "",
    address: hidden ? "" : body.place?.address ?? "",
    ...(typeof lat === "number" && typeof lon === "number" ? { latitude: lat / 1e6, longitude: lon / 1e6 } : {}),
    ...(hidden ? { addressHidden: true } : {}),
    ...(area ? { area: { latitude: area.lat_e6 / 1e6, longitude: area.lon_e6 / 1e6, radiusM: area.radius_m } } : {}),
    listingSource: view.listing_source,
    hostId: hostPerson,
    host: own || view.listing_source ? undefined : view.author,
    spaceId: "",
    image: "",
    category: "",
    attendees: [],
    going: view.rsvp?.mine === "going",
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
      approval: view.rsvp?.approval ?? null,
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
  for (const q of body.signup?.questions ?? []) if (!q.text.trim() || q.text.length > MAX_QUESTION) throw new Error("question_required");
  if ((body.signup?.questions?.length ?? 0) > MAX_QUESTIONS) throw new Error("too_many_questions");
  if (body.online && !validHttps(body.online.url)) throw new Error("online_link_required");
  if (body.external && !validHttps(body.external.url)) throw new Error("invalid_external_link");
  const start = new Date(body.starts_at), end = new Date(body.ends_at);
  if (!(end > start) || end.getTime() < Date.now()) throw new Error("invalid_event_time");
}

function demoIcs(item: EventItem): string {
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
      date: eventDateLabel(body.starts_at),
      time: eventTimeLabel(body.starts_at, body.ends_at),
      address: body.place?.address ?? "",
      venue: body.place?.label ?? "",
      externalUrl: body.external?.url,
      ...(body.place?.lat_e6 !== undefined && body.place.lon_e6 !== undefined ? { latitude: body.place.lat_e6 / 1e6, longitude: body.place.lon_e6 / 1e6 } : { latitude: undefined, longitude: undefined }),
      image: existing && !fresh.length && media.length ? existing.image : "",
      body,
      audience,
      invitees,
      own: true,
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
