import { publishes, upgradeFromError } from "#lib/upgrade";
import { LiveUpgradeSheet } from "./UpgradeSheet";
import BottomSheet from "./BottomSheet";
import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import AudienceIcon, { isAudienceKind } from "./AudienceIcon";
import Modal from "#lib/Modal";
import { backend } from "#lib/backend";
import { useGuestAccount } from "#lib/backend/guest";
import { askAt } from "#lib/notification-ask-flow";
import type { ItemMedia, PublishProgress } from "#lib/backend/types";
import { demo, notify } from "#lib/demo";
import { searchPlaces } from "#lib/places";
import { useStore } from "#lib/store";
import type { AddressVisibility, EventBody, EventItem, EventSignup, ItemAudience, MeetingPlace, SignupQuestion } from "#lib/types";
import {
  ADDRESS_CHOICES, EVENT_AUDIENCES, MAX_QUESTION, MAX_QUESTIONS, fromRfc3339, itemError, localTimeZone, questionId, toRfc3339, validHttps,
} from "#lib/gatherings";
import { t, tRich, useLanguage } from "#lib/i18n";
import { LegalDialog } from "#lib/legal/LegalDocument";
import { pictureSrc } from "#lib/media";
import { postMedia } from "#lib/demo-post-store";
import { SIMILAR_DEBOUNCE_MS, SIMILAR_DISMISS, SIMILAR_HEADING, SIMILAR_HINT, shouldSearchSimilar } from "#lib/similar-events";
import type { Post } from "#lib/types";
import TagEditor, { useTags } from "./TagEditor";
import ItemMediaField from "./ItemMediaField";
import "./ItemComposer.css";

interface Props {
  /** Edit this event (a new revision); otherwise create one. */
  event?: EventItem;
  onClose: () => void;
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

function EventComposerForm({ event, onClose, onSaved, onOpenExisting, preview, prefill }: Props) {
  useStore();
  useLanguage();
  const id = useId();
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
  const parentEvents = demo.events.filter((item) => item.id !== event?.id && !item.parentEventId
    && (item.own || item.hostId === demo.me.id) && item.body);
  const [startTime, setStartTime] = useState(start.time || "18:00");
  const [endDate, setEndDate] = useState(end.date || start.date || tomorrow());
  const [endTime, setEndTime] = useState(end.time || "20:00");
  const [online, setOnline] = useState(preview?.online ?? (!!body?.online || !!prefill?.online));
  const [address, setAddress] = useState(body?.place?.address ?? event?.address ?? prefill?.place ?? "");
  const [point, setPoint] = useState<Omit<NonNullable<EventBody["place"]>, "address" | "visibility" | "hidden" | "area"> | null>(() => {
    const place = body?.place;
    return place ? { lat_e6: place.lat_e6, lon_e6: place.lon_e6, label: place.label, space_id: place.space_id, osm_id: place.osm_id } : null;
  });
  const [found, setFound] = useState<MeetingPlace[] | null>(null);
  const tags = useTags(body?.interests ?? event?.interests ?? [], title, text);
  const [searching, setSearching] = useState(false);
  const [onlineUrl, setOnlineUrl] = useState(body?.online?.url ?? prefill?.externalUrl ?? "");
  const [external, setExternal] = useState(preview?.external ?? !!(body?.external ?? event?.externalUrl ?? prefill?.externalUrl));
  const [externalUrl, setExternalUrl] = useState(body?.external?.url ?? event?.externalUrl ?? prefill?.externalUrl ?? "");
  const [audience, setAudience] = useState<ItemAudience>(preview?.audience ?? event?.audience ?? (compact ? "close" : "public"));
  // New events keep the address for people who sign up; existing ones keep their choice.
  const [addressFor, setAddressFor] = useState<AddressVisibility>(preview?.addressFor ?? (event ? body?.place?.visibility ?? "everyone" : "attendees"));
  const signup = preview?.signup ?? body?.signup;
  const [approval, setApproval] = useState(!!signup?.approval);
  const [questions, setQuestions] = useState<SignupQuestion[]>(signup?.questions ?? []);
  const [invitees, setInvitees] = useState<string[]>(event?.invitees ?? []);
  const [media, setMedia] = useState<ItemMedia[]>(event?.cover ? [{ keep: 0 }] : []);
  const [busy, setBusy] = useState(false);
  const [saving, setSaving] = useState(false);
  const [progress, setProgress] = useState<PublishProgress | null>(null);
  const [error, setError] = useState(preview?.error ?? "");
  const [guidelines, setGuidelines] = useState(false);
  // "Is it one of these?" (creating only): the date counts once the person changed it.
  const [dateSet, setDateSet] = useState(!!prefill?.startsAt);
  const [similar, setSimilar] = useState<EventItem[]>(preview?.similar ?? []);
  const [dismissed, setDismissed] = useState(false);
  const similarRequest = useRef(0);
  const zone = body?.timezone && event ? body.timezone : localTimeZone();
  const connections = demo.people.filter((person) => person.connected && !person.dummy);
  const editing = !!event;

  const similarStart = dateSet ? toRfc3339(startDate, startTime) : "";
  const similarPoint = !online && point ? `${point.lat_e6},${point.lon_e6}` : "";
  useEffect(() => {
    if (event || compact || preview || dismissed) return;
    const request = ++similarRequest.current;
    const query = title.trim();
    if (!shouldSearchSimilar(query) || !backend().events?.similar) {
      setSimilar([]);
      return;
    }
    const timer = window.setTimeout(() => {
      const [lat, lon] = similarPoint ? similarPoint.split(",").map(Number) : [];
      backend().events!.similar!({ title: query, ...(similarStart ? { startsAt: similarStart } : {}),
        ...(similarPoint ? { point: { lat_e6: lat, lon_e6: lon } } : {}) })
        .then((found) => { if (request === similarRequest.current) setSimilar(found); })
        .catch(() => { if (request === similarRequest.current) setSimilar([]); });
    }, SIMILAR_DEBOUNCE_MS);
    return () => window.clearTimeout(timer);
  }, [event, preview, dismissed, title, similarStart, similarPoint]);

  function openExisting(item: EventItem) {
    if (preview) return;
    if (!demo.events.some((entry) => entry.id === item.id)) demo.events = [...demo.events, item];
    onClose();
    (onOpenExisting ?? onSaved)?.(item.id);
  }

  async function findAddress() {
    if (preview || address.trim().length < 3) return;
    setSearching(true);
    try {
      const query = address.trim().toLocaleLowerCase();
      const spaces: MeetingPlace[] = demo.spaces
        .filter(space => space.live && space.address && space.title.toLocaleLowerCase().includes(query))
        .slice(0, 5)
        .map(space => ({
          name: space.title, address: space.address, latitude: space.latitude, longitude: space.longitude,
          source: "search", spaceId: space.id,
        }));
      const nearby = spaces.length === 5 ? [] : await searchPlaces(address.trim()).catch(() => []);
      setFound([...spaces, ...nearby]);
    } catch {
      setFound([]);
    } finally {
      setSearching(false);
    }
  }

  async function submit(e: FormEvent) {
    e.preventDefault();
    if (!title.trim() || saving || busy) return;
    setError("");
    const starts_at = toRfc3339(startDate, startTime), ends_at = toRfc3339(endDate, endTime);
    if (!starts_at || !ends_at || !(new Date(ends_at) > new Date(starts_at))) return setError(itemError("invalid_event_time"));
    if (!compact && !editing && step === 0) { setStep(1); return; }
    if (!online && address.trim().length < 3) return setError(itemError("address_required"));
    if (online && !validHttps(onlineUrl)) return setError(itemError("online_link_required"));
    if (external && !validHttps(externalUrl)) return setError(itemError("invalid_external_link"));
    if (!compact && !editing && step === 1) { setStep(2); return; }
    if (preview) return;
    if (guestAccount) { guestAccount("signup"); return; }
    const events = backend().events;
    if (!events) { setError(itemError("account_required")); return; }
    if (audience === "invited" && !invitees.length) return setError(itemError("invites_required"));
    if (questions.some((q) => !q.text.trim())) return setError(itemError("question_required"));
    const form = questions.map((q) => ({ id: q.id, text: q.text.trim(), required: q.required }));
    const draft: EventBody = {
      title: title.trim(), text: text.trim(), starts_at, ends_at, timezone: zone,
      ...(parent ? { parent_event_id: parent } : {}),
      ...(online ? { online: { url: onlineUrl.trim() } } : { place: { address: address.trim(), ...(point ?? {}), ...(audience === "public" ? { visibility: addressFor } : {}) } }),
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

  const status = progressText(progress);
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
          {!editing && !dismissed && similar.length ? (
            <section className="item-similar" aria-label={t(SIMILAR_HEADING)} data-testid="event-similar">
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
              <button type="button" className="button outline" onClick={() => setDismissed(true)}>{t(SIMILAR_DISMISS)}</button>
            </section>
          ) : null}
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
            <label>{t("events.startDate")}<input type="date" required value={startDate} onChange={(e) => { setStartDate(e.currentTarget.value); setDateSet(true); if (endDate < e.currentTarget.value) setEndDate(e.currentTarget.value); }} /></label>
            <label>{t("events.startTime")}<input type="time" required value={startTime} onChange={(e) => { setStartTime(e.currentTarget.value); setDateSet(true); }} /></label>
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
                <span className="item-address">
                  <label>{t("events.address")}
                    <input type="search" required maxLength={300} value={address} autoComplete="street-address"
                      onChange={(e) => { setAddress(e.currentTarget.value); setPoint(null); setFound(null); }}
                      onKeyDown={(e) => { if (e.key === "Enter") { e.preventDefault(); void findAddress(); } }} />
                  </label>
                    <button type="button" className="button outline" disabled={searching || address.trim().length < 3} onClick={() => void findAddress()}>
                      {searching ? t("events.searching") : t("events.findOnMap")}
                    </button>
                </span>
                <small className="item-hint">{point ? t("events.onTheMap") : t("events.addressRequiredHint")}</small>
                {found ? (
                  found.length ? (
                    <ul className="item-found" aria-label={t("events.placesFound")}>
                      {found.slice(0, 5).map((place, index) => {
                        const label = [place.name, place.address].filter(Boolean).join(", ");
                        return (
                          <li key={index}>
                            <button type="button" onClick={() => {
                              setAddress(place.address && place.name !== place.address ? `${place.name}, ${place.address}` : label);
                              setPoint({
                                ...(place.latitude !== undefined && place.longitude !== undefined ? {
                                  lat_e6: Math.round(place.latitude * 1e6), lon_e6: Math.round(place.longitude * 1e6),
                                } : {}),
                                label: place.name.slice(0, 120), space_id: place.spaceId, osm_id: place.osmId,
                              });
                              setFound(null);
                            }}>{label}</button>
                          </li>
                        );
                      })}
                    </ul>
                  ) : <p className="item-hint">{t("events.nothingFound")}</p>
                ) : null}

              </>
            )}
          </fieldset>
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
