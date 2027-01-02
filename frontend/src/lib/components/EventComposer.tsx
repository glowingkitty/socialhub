import { publishes, upgradeFromError } from "#lib/upgrade";
import { LiveUpgradeSheet } from "./UpgradeSheet";
import BottomSheet from "./BottomSheet";
import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import AudienceIcon, { isAudienceKind } from "./AudienceIcon";
import Modal from "#lib/Modal";
import { backend } from "#lib/backend";
import { REAL_BACKEND } from "#lib/backend/mode";
import { useGuestAccount } from "#lib/backend/guest";
import { askAt } from "#lib/notification-ask-flow";
import type { ItemMedia, PublishProgress } from "#lib/backend/types";
import { demo, notify } from "#lib/demo";
import { placeAt } from "#lib/event-space";
import { REFINED } from "#lib/refined";
import EventSheet from "./EventSheet";
import EventSpacePicker from "./EventSpacePicker";
import { useStore } from "#lib/store";
import type { AddressVisibility, EventBody, EventItem, EventSignup, ItemAudience, SignupQuestion, SpaceItem, WhoCanJoin } from "#lib/types";
import {
  ADDRESS_CHOICES, EVENT_AUDIENCES, MAX_QUESTION, MAX_QUESTIONS, fromRfc3339, itemError, localTimeZone, questionId, toRfc3339, validHttps,
} from "#lib/gatherings";
import { t, tRich, useLanguage } from "#lib/i18n";
import { LegalDialog } from "#lib/legal/LegalDocument";
import { pictureSrc } from "#lib/media";
import { postMedia } from "#lib/demo-post-store";
import { SIMILAR_DISMISS, SIMILAR_HEADING, SIMILAR_HINT, shouldSearchSimilar, showSimilar, similarInTime, type SimilarQuery } from "#lib/similar-events";
import type { Post } from "#lib/types";
import TagEditor, { useTags } from "./TagEditor";
import ItemMediaField from "./ItemMediaField";
import "./ItemComposer.css";

interface Props {
  /** Edit this event (a new revision); otherwise create one. */
  event?: EventItem;
  onClose: () => void;
  /** A new event at this space (the space's page): the space is chosen already. */
  spaceId?: string;
  onSaved?: (id: string) => void;
  /** "Is it one of these?": open an existing event instead (defaults to `onSaved`). */
  onOpenExisting?: (id: string) => void;
  /** Component previews: no saving, no address search. `similar`: suggestions to show. */
  preview?: { step?: number; online?: boolean; external?: boolean; audience?: ItemAudience; error?: string; similar?: EventItem[]; title?: string; signup?: EventSignup; addressFor?: AddressVisibility };
  /**
   * A new event from a shared link (docs/specs/share-extension.md): an external event with the
   * link, and the title, start, place and description where known. Nothing is saved before the
   * person saves; they check every field.
   */
  prefill?: EventPrefill;
}

export interface EventPrefill {
  externalUrl: string;
  title?: string;
  description?: string;
  /** RFC 3339. */
  startsAt?: string;
  endsAt?: string;
  place?: string;
  online?: boolean;
  /** The note shown on top (which fields came from where). */
  note?: string;
}

const URL_PLACEHOLDER = "https://"; // i18n-ignore: URL scheme

const tomorrow = () => {
  const d = new Date(Date.now() + 86_400_000);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};

function progressText(progress: PublishProgress | null) {
  if (!progress) return "";
  if (progress.stage === "uploading") {
    const percent = progress.total ? Math.round((progress.done / progress.total) * 100) : 0;
    return progress.files > 1 ? t("events.progressUploadingFile", { file: progress.file, files: progress.files, percent }) : t("events.progressUploadingCover", { percent });
  }
  if (progress.stage === "checking") return t("events.progressChecking");
  return t("events.progressSavingEvent");
}

/**
 * Create or edit an event: title, description, start and end (in this device's time zone), a
 * cover photo or video, and a physical address (required unless the event is online, which
 * first gently suggests meeting in person). An external event keeps the link the person pasted
 * (never opened). Who sees it: everyone (default), people you've met, close friends or
 * invited connections; private events are end-to-end encrypted. A public event's address goes
 * to people who sign up only (default for new events; everyone else sees an area circle) or to
 * everyone. Sign-ups can need the host's approval and answer a form of custom text questions.
 * Apple: EventComposer.swift.
 */
/** One suggestion's cover: the stored cover of a real event, or a sample event's picture. */
function similarCover(item: EventItem) {
  return item.cover ? postMedia({ id: item.id } as Post)[0]?.thumbnail : item.image ? pictureSrc(`event/${item.id}`, item.image) : undefined;
}

/**
 * A Free account can't create events (docs/specs/subscriptions.md): the upgrade sheet opens
 * instead of the form. Decided once when it opens; editing stays open to everyone.
 */
export default function EventComposer(props: Props) {
  const [upgrade] = useState(() => !props.event && !props.preview && !publishes());
  if (upgrade) return <LiveUpgradeSheet request={{ kind: "plan", reason: "event" }} onClose={props.onClose} />;
  return <EventComposerForm {...props} />;
}

/** The refined sheet's pages; today's form shows three steps instead. */
export type EventFormPage = "main" | "when" | "where" | "signup" | "tags" | "ticket" | "invite";
export type EventForm = ReturnType<typeof useEventForm>;

/** The event form's fields, checks and saving, shared by today's form and the refined sheet. */
function useEventForm({ event, onClose, onSaved, onOpenExisting, preview, prefill, spaceId }: Props) {
  const [page, setPage] = useState<EventFormPage>("main");
  useStore();
  useLanguage();
  const guestAccount = useGuestAccount();
  const compact = !!prefill && !event;
  const [step, setStep] = useState(preview?.step ?? 0);
  const body = event?.body;
  const start = fromRfc3339(body?.starts_at ?? event?.startsAt ?? prefill?.startsAt);
  const end = fromRfc3339(body?.ends_at ?? event?.endsAt ?? prefill?.endsAt);
  const [title, setTitle] = useState(body?.title ?? event?.title ?? preview?.title ?? prefill?.title ?? "");
  const [text, setText] = useState(body?.text ?? event?.description ?? prefill?.description ?? "");
  const [startDate, setStartDate] = useState(start.date || tomorrow());
  const [parent, setParent] = useState(body?.parent_event_id ?? "");
  const [ticket, setTicket] = useState(body?.ticket_required === true || event?.ticketRequired === true);
  const parentEvents = demo.events.filter((item) => item.id !== event?.id && !item.parentEventId
    && (item.own || item.hostId === demo.me.id) && item.body);
  const [startTime, setStartTime] = useState(start.time || "18:00");
  const [endDate, setEndDate] = useState(end.date || start.date || tomorrow());
  const [endTime, setEndTime] = useState(end.time || "20:00");
  const [online, setOnline] = useState(preview?.online ?? (!!body?.online || !!prefill?.online));
  const [space, setSpace] = useState<SpaceItem | null>(() => {
    const id = body?.place?.space_id ?? event?.spaceId ?? spaceId;
    const known = id ? demo.spaces.find((item) => item.id === id) : undefined;
    if (known) return known;
    // Editing: the event's own place stays its space even when the list doesn't have it right now.
    const place = body?.place;
    if (id && place?.address) {
      return { id, title: place.label || place.address, address: place.address, x: 0, y: 0,
        ...(place.lat_e6 !== undefined && place.lon_e6 !== undefined ? { latitude: place.lat_e6 / 1e6, longitude: place.lon_e6 / 1e6 } : {}) } as SpaceItem;
    }
    return null;
  });
  const tags = useTags(body?.interests ?? event?.interests ?? [], title, text);
  const [onlineUrl, setOnlineUrl] = useState(body?.online?.url ?? prefill?.externalUrl ?? "");
  const [external, setExternal] = useState(preview?.external ?? !!(body?.external ?? event?.externalUrl ?? prefill?.externalUrl));
  const [externalUrl, setExternalUrl] = useState(body?.external?.url ?? event?.externalUrl ?? prefill?.externalUrl ?? "");
  const [audience, setAudience] = useState<ItemAudience>(preview?.audience ?? event?.audience ?? (compact ? "close" : "public"));
  // New events keep the address for people who sign up; existing ones keep their choice.
  const [addressFor, setAddressFor] = useState<AddressVisibility>(preview?.addressFor ?? (event ? body?.place?.visibility ?? "everyone" : "attendees"));
  const signup = preview?.signup ?? body?.signup;
  const [who, setWho] = useState<WhoCanJoin>(event?.whoCanJoin ?? "everyone");
  const [approval, setApproval] = useState(!!signup?.approval);
  const [questions, setQuestions] = useState<SignupQuestion[]>(signup?.questions ?? []);
  const [invitees, setInvitees] = useState<string[]>(event?.invitees ?? []);
  const [media, setMedia] = useState<ItemMedia[]>(event?.cover ? [{ keep: 0 }] : []);
  const [busy, setBusy] = useState(false);
  const [saving, setSaving] = useState(false);
  const [progress, setProgress] = useState<PublishProgress | null>(null);
  const [error, setError] = useState(preview?.error ?? "");
  // "Is it one of these?": asked once when publishing a new event for everyone, never while typing.
  const [similar, setSimilar] = useState<EventItem[]>(preview?.similar ?? []);
  /** What was last compared: publishing the same again goes ahead. */
  const compared = useRef("");
  const compareRun = useRef(0);
  const zone = body?.timezone && event ? body.timezone : localTimeZone();
  // The live build keeps the sample people in the store: they have no account to invite.
  const connections = demo.people.filter((person) => person.connected && !person.dummy && (!REAL_BACKEND || person.id.startsWith("acct:")));
  const editing = !!event;

  // Opened straight from Events nobody has loaded the spaces yet, and an event needs one.
  useEffect(() => { if (!preview) void backend().spaces?.refresh().catch(() => undefined); }, [!!preview]);
  // Another audience, or closing the form, stops a publish that still waits for the comparison,
  // and what it found is gone.
  useEffect(() => {
    if (!preview) setSimilar([]);
    return () => { compareRun.current += 1; };
  }, [audience]);

  function openExisting(item: EventItem) {
    if (preview) return;
    if (!demo.events.some((entry) => entry.id === item.id)) demo.events = [...demo.events, item];
    onClose();
    (onOpenExisting ?? onSaved)?.(item.id);
  }

  /** Say what is missing, on the page where it is filled in. */
  function fail(text: string, where: EventFormPage) {
    setError(text);
    setPage(where);
  }
  const stepped = !REFINED && !compact && !editing;

  /** Whether to publish now: false while existing events are shown, or when the person changed who can see it meanwhile. */
  async function compare(draft: EventBody) {
    const { similar: search } = backend().events ?? {};
    if (editing || compact || audience !== "public" || !search || !shouldSearchSimilar(draft.title)) return true;
    const { lat_e6, lon_e6 } = draft.place ?? {};
    const query: SimilarQuery = { title: draft.title, startsAt: draft.starts_at,
      ...(lat_e6 !== undefined && lon_e6 !== undefined ? { point: { lat_e6, lon_e6 } } : {}) };
    const key = JSON.stringify(query);
    if (key === compared.current) return true;
    const run = ++compareRun.current;
    const found = await similarInTime(() => search(query));
    if (run !== compareRun.current) return false;
    compared.current = key;
    setSimilar(found);
    return !found.length;
  }

  async function submit(e: FormEvent) {
    e.preventDefault();
    if (!title.trim() || saving || busy) return;
    setError("");
    const starts_at = toRfc3339(startDate, startTime), ends_at = toRfc3339(endDate, endTime);
    if (!starts_at || !ends_at || !(new Date(ends_at) > new Date(starts_at))) return fail(itemError("invalid_event_time"), "when");
    if (stepped && step === 0) { setStep(1); return; }
    if (!online && !space) return fail(itemError("space_required"), "where");
    if (online && !validHttps(onlineUrl)) return fail(itemError("online_link_required"), "where");
    if (external && !validHttps(externalUrl)) return fail(itemError("invalid_external_link"), "ticket");
    if (stepped && step === 1) { setStep(2); return; }
    if (preview) return;
    if (guestAccount) { guestAccount("signup"); return; }
    const events = backend().events;
    if (!events) { setError(itemError("account_required")); return; }
    if (audience === "invited" && !invitees.length) return fail(itemError("invites_required"), "invite");
    if (questions.some((q) => !q.text.trim())) return fail(itemError("question_required"), "signup");
    const form = questions.map((q) => ({ id: q.id, text: q.text.trim(), required: q.required }));
    const draft: EventBody = {
      title: title.trim(), text: text.trim(), starts_at, ends_at, timezone: zone,
      ...(parent ? { parent_event_id: parent } : {}),
      ...(ticket ? { ticket_required: true } : {}),
      ...(online ? { online: { url: onlineUrl.trim() } } : { place: { ...placeAt(space!), ...(audience === "public" ? { visibility: addressFor } : {}) } }),
      // Private events are open to their audience; the choice is for public ones, and only sent when it changes.
      ...(audience === "public" && who !== (event?.whoCanJoin ?? "everyone") ? { who_can_join: who } : {}),
      ...(approval || form.length ? { signup: { approval, questions: form } } : {}),
      ...(external ? { external: { url: externalUrl.trim() } } : {}),
      ...(tags.tags.length ? { interests: tags.tags } : {}),
    };
    if (draft.place) {
      if (!draft.place.label) delete draft.place.label;
      if (!draft.place.space_id) delete draft.place.space_id;
      if (!draft.place.osm_id) delete draft.place.osm_id;
      if (draft.place.lat_e6 === undefined) delete draft.place.lat_e6;
      if (draft.place.lon_e6 === undefined) delete draft.place.lon_e6;
    }
    setSaving(true);
    try {
      if (!(await compare(draft))) return;
      const result = await events.save({ body: draft, audience, invitees: audience === "invited" ? invitees : [], media, id: event?.id }, setProgress);
      if (result.status === "blocked") {
        setError(result.reason ? t("events.eventBlockedReason", { reason: result.reason }) : t("events.eventBlocked"));
        return;
      }
      notify(result.status === "held"
        ? t("events.eventHeld")
        : result.status === "pending_moderation"
          ? t("events.eventPending")
          : editing ? t("events.eventUpdated") : t("events.eventCreated"));
      onSaved?.(result.id);
      onClose();
      // The first event created asks for notifications in context (docs/specs/notification-permission.md).
      if (!editing) askAt("event");
    } catch (failure) {
      // 402 plan_required / plan_horizon: the upgrade sheet opens over the form; the draft stays.
      // Editing an event to start further ahead than the plan allows also gets plan_horizon.
      if (upgradeFromError(failure, "event")) return;
      setError(itemError(failure));
    } finally {
      setSaving(false);
      setProgress(null);
    }
  }

  return {
    page, setPage, event, editing, compact, note: prefill?.note, step, setStep, title, setTitle, text, setText, startDate, setStartDate, startTime, setStartTime, endDate, setEndDate, endTime, setEndTime,
    zone, parent, setParent, parentEvents, ticket, setTicket, online, setOnline, onlineUrl, setOnlineUrl, space, setSpace, tags, external, setExternal, externalUrl, setExternalUrl,
    audience, setAudience, invitees, setInvitees, connections, addressFor, setAddressFor, who, setWho, approval, setApproval, questions, setQuestions, media, setMedia, busy, setBusy, saving,
    status: progressText(progress), error, setError, similar, openExisting, submit,
  };
}

function EventComposerForm(props: Props) {
  const form = useEventForm(props);
  return REFINED ? <EventSheet form={form} onClose={props.onClose} preview={!!props.preview} /> : <EventSteps {...props} form={form} />;
}

function EventSteps({ form, event, onClose, preview, prefill }: Props & { form: EventForm }) {
  const id = useId();
  const [guidelines, setGuidelines] = useState(false);
  const {
    editing, compact, step, setStep, title, setTitle, text, setText, startDate, setStartDate, startTime, setStartTime, endDate, setEndDate, endTime, setEndTime, zone, parent, setParent, parentEvents,
    ticket, setTicket, online, setOnline, onlineUrl, setOnlineUrl, space, setSpace, tags, external, setExternal, externalUrl, setExternalUrl, audience, setAudience, invitees, setInvitees, connections,
    addressFor, setAddressFor, approval, setApproval, questions, setQuestions, media, setMedia, busy, setBusy, saving, status, error, setError, similar, openExisting, submit,
  } = form;
  const Presentation = editing ? Modal : BottomSheet;
  return (
    <Presentation className={editing ? "item-composer" : "item-composer item-compose-sheet"} aria-label={editing ? t("events.editEvent") : t("events.createEvent")} onClose={onClose} data-component="EventComposer">
      <form onSubmit={submit} aria-label={editing ? t("events.editEvent") : t("events.createEvent")} noValidate>
        <header className="item-composer-header">
          <h2>{editing ? t("events.editEvent") : compact ? t("events.createEvent") : t("events.composerHeading")}</h2>
          <button type="button" className="item-composer-close" aria-label={t("common.close")} onClick={onClose}>×</button>
        </header>
        {!compact && !editing && <progress className="item-compose-progress" aria-label={t("events.creationProgress")} max={3} value={step + 1} />}
        {prefill?.note && step === 0 ? <p className="item-compose-note" role="note" data-testid="event-prefill-note">{prefill.note}</p> : null}
        <div className="item-compose-step" hidden={!compact && !editing && step !== 0}>
          <label>{t("events.fieldName")}
            <input required maxLength={200} value={title} onChange={(e) => setTitle(e.currentTarget.value)} />
          </label>
          <label>{t("events.fieldDescription")}
            <textarea maxLength={4000} rows={3} value={text} onChange={(e) => setText(e.currentTarget.value)} />
          </label>
          {!compact && (parentEvents.length > 0 || parent) && <label>{t("events.parentPicker")}
            <select value={parent} onChange={(event) => setParent(event.currentTarget.value)}>
              <option value="">{t("events.standalone")}</option>
              {parent && !parentEvents.some((event) => event.id === parent) && <option value={parent}>{t("events.currentConference")}</option>}
              {parentEvents.map((event) => <option value={event.id} key={event.id}>{event.title}</option>)}
            </select>
          </label>}
          <fieldset className="item-times">
            <legend>{t("events.when")}</legend>
            <label>{t("events.startDate")}<input type="date" required value={startDate} onChange={(e) => { setStartDate(e.currentTarget.value); if (endDate < e.currentTarget.value) setEndDate(e.currentTarget.value); }} /></label>
            <label>{t("events.startTime")}<input type="time" required value={startTime} onChange={(e) => setStartTime(e.currentTarget.value)} /></label>
            <label>{t("events.endDate")}<input type="date" required value={endDate} onChange={(e) => setEndDate(e.currentTarget.value)} /></label>
            <label>{t("events.endTime")}<input type="time" required value={endTime} onChange={(e) => setEndTime(e.currentTarget.value)} /></label>
            <small className="item-hint">{t("events.timesAreIn", { zone: zone.replace(/_/g, " ") })}</small>
          </fieldset>
        </div>
        <div className="item-compose-step" hidden={!compact && !editing && step !== 1}>
          {!compact && <ItemMediaField max={1} value={media} onChange={setMedia} itemId={event?.id} label={t("events.addCover")} disabled={saving} preview={!!preview} onBusy={setBusy} />}
          <fieldset className="item-where">
            <legend>{t("events.where")}</legend>
            <div className="item-choice" role="radiogroup" aria-label={t("events.where")}>
              <label><input type="radio" name={`${id}-where`} checked={!online} onChange={() => setOnline(false)} />{t("events.atAddress")}</label>
              <label><input type="radio" name={`${id}-where`} checked={online} onChange={() => setOnline(true)} />{t("events.online")}</label>
            </div>
            {online ? (
              <>
                <div className="item-nudge" role="note" aria-label={t("events.onlineNudgeTitle")}>
                  <strong>{t("events.onlineNudgeTitle")}</strong>
                  <p>{t("events.onlineNudge")}</p>
                  <button type="button" className="button outline" onClick={() => setOnline(false)}>{t("events.meetInPerson")}</button>
                </div>
                <label>{t("events.onlineLink")}
                  <input type="url" inputMode="url" placeholder={URL_PLACEHOLDER} value={onlineUrl} onChange={(e) => setOnlineUrl(e.currentTarget.value)} />
                </label>
              </>
            ) : (
              <>
                <EventSpacePicker value={space} onChange={(chosen) => { setSpace(chosen); setError(""); }} />
              </>
            )}
          </fieldset>
          {!compact && <label className="item-check">
            <input type="checkbox" checked={ticket} onChange={(e) => setTicket(e.currentTarget.checked)} />
            {t("events.ticketRequiredCheck")}
          </label>}
          {!compact && <label className="item-check">
            <input type="checkbox" checked={external} onChange={(e) => setExternal(e.currentTarget.checked)} />
            {t("events.externalCheck")}
          </label>}
          {external ? (
            <>
              <label>{t("events.externalPageLink")}
                <input type="url" inputMode="url" placeholder={URL_PLACEHOLDER} value={externalUrl} readOnly={compact} onChange={(e) => setExternalUrl(e.currentTarget.value)} />
              </label>
              <small className="item-hint">{t("events.externalHint")}</small>
            </>
          ) : null}
          {!compact && <TagEditor {...tags} gathering />}
        </div>
        <div className="item-compose-step" hidden={!compact && !editing && step !== 2}>
          {!online && (audience === "public" ? (
                  <div className="item-address-choice" role="radiogroup" aria-label={t("events.addressChoiceLegend")} data-testid="address-choice">
                    <strong>{t("events.addressChoiceLegend")}</strong>
                    {ADDRESS_CHOICES.map(([value, label, hint]) => (
                      <label key={value} className="item-audience-option">
                        <input type="radio" name={`${id}-address`} value={value} checked={addressFor === value} onChange={() => setAddressFor(value)} />
                        <span><strong>{t(label)}</strong><small>{t(hint)}</small></span>
                      </label>
                    ))}
                  </div>
                ) : <small className="item-hint">{t("events.addressPrivateHint")}</small>)}
          {!compact && <fieldset className="item-signup" data-testid="signup-settings">
            <legend>{t("events.signupLegend")}</legend>
            <label className="item-check">
              <input type="checkbox" checked={approval} onChange={(e) => setApproval(e.currentTarget.checked)} />
              {t("events.approvalLabel")}
            </label>
            <small className="item-hint">{t("events.approvalHint")}</small>
            <strong className="item-subhead">{t("events.questionsLabel")}</strong>
            {questions.map((q, index) => (
              <div key={q.id} className="item-question" role="group" aria-label={t("events.questionNumber", { number: index + 1 })}>
                <input aria-label={t("events.questionNumber", { number: index + 1 })} maxLength={MAX_QUESTION} value={q.text} placeholder={t("events.questionPlaceholder")}
                  onChange={(e) => { const value = e.currentTarget.value; setQuestions((list) => list.map((x) => (x.id === q.id ? { ...x, text: value } : x))); }} />
                <label className="item-check">
                  <input type="checkbox" checked={q.required}
                    onChange={(e) => { const value = e.currentTarget.checked; setQuestions((list) => list.map((x) => (x.id === q.id ? { ...x, required: value } : x))); }} />
                  {t("events.required")}
                </label>
                <button type="button" className="button outline" aria-label={t("events.removeQuestion", { number: index + 1 })}
                  onClick={() => setQuestions((list) => list.filter((x) => x.id !== q.id))}>{t("common.remove")}</button>
              </div>
            ))}
            {questions.length < MAX_QUESTIONS ? (
              <button type="button" className="button outline item-add-question"
                onClick={() => setQuestions((list) => [...list, { id: questionId(list), text: "", required: true }])}>{t("events.addQuestion")}</button>
            ) : null}
            {questions.length ? <small className="item-hint">{t("events.questionsHint")}</small> : null}
          </fieldset>}
          <fieldset className="item-audience">
            <legend>{t("events.whoCanSee")}</legend>
            {EVENT_AUDIENCES.filter(([value]) => !compact || value !== "invited").map(([value, label, hint]) => (
              <label key={value} className="item-audience-option">
                <input type="radio" name={`${id}-audience`} value={value} checked={audience === value} disabled={editing && audience !== value}
                  onChange={() => setAudience(value)} />
                <span><strong>{isAudienceKind(value) ? <AudienceIcon kind={value} size={16} /> : null} {t(label)}</strong><small>{t(hint)}</small></span>
              </label>
            ))}
            {editing ? <small className="item-hint">{t("events.audienceFixed")}</small> : null}
            {audience === "invited" ? (
              <div className="item-invitees" role="group" aria-label={t("events.invite")}>
                {connections.length ? connections.map((person) => (
                  <label key={person.id} className="item-check">
                    <input type="checkbox" checked={invitees.includes(person.id)}
                      onChange={(e) => setInvitees(e.currentTarget.checked ? [...invitees, person.id] : invitees.filter((x) => x !== person.id))} />
                    {person.name}
                  </label>
                )) : <p className="item-hint">{t("events.connectFirst")}</p>}
              </div>
            ) : null}
          </fieldset>
        </div>
        {similar.length ? (
          <section ref={showSimilar} tabIndex={-1} className="item-similar" aria-label={t(SIMILAR_HEADING)} data-testid="event-similar">
            <strong>{t(SIMILAR_HEADING)}</strong>
            <small>{t(SIMILAR_HINT)}</small>
            <ul>
              {similar.map((item) => {
                const cover = similarCover(item);
                const where = item.body?.online ? t("events.online") : [item.venue, item.address].filter(Boolean).filter((v, i, all) => all.indexOf(v) === i).join(", ");
                return (
                  <li key={item.id}>
                    <button type="button" onClick={() => openExisting(item)} aria-label={t("events.openTitle", { title: item.title })}>
                      {cover ? <img src={cover} alt="" /> : <span className="item-similar-mark" aria-hidden="true" />}
                      <span>
                        <strong>{item.title}</strong>
                        <small>{[item.date, item.time].filter(Boolean).join(" · ")}</small>
                        {where ? <small>{where}</small> : null}
                      </span>
                    </button>
                  </li>
                );
              })}
            </ul>
            <button type="submit" className="button outline" disabled={saving || busy}>{t(SIMILAR_DISMISS)}</button>
          </section>
        ) : null}
        {status ? <p className="item-status" role="status">{status}</p> : null}
        {error ? <p className="item-field-error" role="alert">{error}</p> : null}
        <footer className="item-composer-actions">
          <small>
            {audience === "public"
              ? tRich("events.publicChecked", { link: (chunks) => <a href="/legal/guidelines" onClick={(e) => { e.preventDefault(); setGuidelines(true); }}>{chunks}</a> })
              : t("events.privateEncrypted")}
          </small>
          <button type="button" className="button" onClick={!compact && !editing && step > 0 ? () => { setError(""); setStep(step - 1); } : onClose} disabled={saving}>
            {!compact && !editing && step > 0 ? t("common.back") : t("common.cancel")}
          </button>
          <button type="submit" className="button primary" disabled={saving || busy || !title.trim()}>
            {!compact && !editing && step < 2 ? t("common.continue") : saving ? t("events.saving") : editing ? t("events.saveChanges") : t("events.createEvent")}
          </button>
        </footer>
      </form>
      {guidelines ? <LegalDialog doc="guidelines" onClose={() => setGuidelines(false)} /> : null}
    </Presentation>
  );
}
