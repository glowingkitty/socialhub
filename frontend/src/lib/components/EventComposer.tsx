import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import AudienceIcon, { isAudienceKind } from "./AudienceIcon";
import Modal from "#lib/Modal";
import { backend } from "#lib/backend";
import { askAt } from "#lib/notification-ask-flow";
import type { ItemMedia, PublishProgress } from "#lib/backend/types";
import { demo, notify } from "#lib/demo";
import { searchPlaces } from "#lib/places";
import { useStore } from "#lib/store";
import type { AddressVisibility, EventBody, EventItem, EventSignup, ItemAudience, MeetingPlace, SignupQuestion } from "#lib/types";
import {
  ADDRESS_CHOICES, ADDRESS_CHOICE_LEGEND, ADDRESS_PRIVATE_HINT, ADD_QUESTION, APPROVAL_HINT, APPROVAL_LABEL, EVENT_AUDIENCES,
  EXTERNAL_HINT, MAX_QUESTION, MAX_QUESTIONS, ONLINE_NUDGE, ONLINE_NUDGE_TITLE, QUESTIONS_HINT, QUESTIONS_LABEL, REQUIRED_LABEL,
  SIGNUP_LEGEND, fromRfc3339, itemError, localTimeZone, questionId, toRfc3339, validHttps,
} from "#lib/gatherings";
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
}

const tomorrow = () => {
  const d = new Date(Date.now() + 86_400_000);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};

function progressText(progress: PublishProgress | null) {
  if (!progress) return "";
  if (progress.stage === "uploading") return `Uploading ${progress.files > 1 ? `file ${progress.file} of ${progress.files}` : "the cover"}… ${progress.total ? Math.round((progress.done / progress.total) * 100) : 0}%`;
  if (progress.stage === "checking") return "Checking against the community guidelines…";
  return "Saving your event…";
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

export default function EventComposer({ event, onClose, onSaved, onOpenExisting, preview }: Props) {
  useStore();
  const id = useId();
  const [step, setStep] = useState(preview?.step ?? 0);
  const body = event?.body;
  const start = fromRfc3339(body?.starts_at ?? event?.startsAt);
  const end = fromRfc3339(body?.ends_at ?? event?.endsAt);
  const [title, setTitle] = useState(body?.title ?? event?.title ?? preview?.title ?? "");
  const [text, setText] = useState(body?.text ?? event?.description ?? "");
  const [startDate, setStartDate] = useState(start.date || tomorrow());
  const [parent, setParent] = useState(body?.parent_event_id ?? "");
  const parentEvents = demo.events.filter((item) => item.id !== event?.id && !item.parentEventId
    && (item.own || item.hostId === demo.me.id) && item.body);
  const [startTime, setStartTime] = useState(start.time || "18:00");
  const [endDate, setEndDate] = useState(end.date || start.date || tomorrow());
  const [endTime, setEndTime] = useState(end.time || "20:00");
  const [online, setOnline] = useState(preview?.online ?? !!body?.online);
  const [address, setAddress] = useState(body?.place?.address ?? event?.address ?? "");
  const [point, setPoint] = useState<{ lat_e6: number; lon_e6: number; label?: string } | null>(
    body?.place?.lat_e6 !== undefined && body.place.lon_e6 !== undefined ? { lat_e6: body.place.lat_e6, lon_e6: body.place.lon_e6, label: body.place.label } : null);
  const [found, setFound] = useState<MeetingPlace[] | null>(null);
  const tags = useTags(body?.interests ?? event?.interests ?? [], title, text);
  const [searching, setSearching] = useState(false);
  const [onlineUrl, setOnlineUrl] = useState(body?.online?.url ?? "");
  const [external, setExternal] = useState(preview?.external ?? !!(body?.external ?? event?.externalUrl));
  const [externalUrl, setExternalUrl] = useState(body?.external?.url ?? event?.externalUrl ?? "");
  const [audience, setAudience] = useState<ItemAudience>(preview?.audience ?? event?.audience ?? "public");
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
  const [dateSet, setDateSet] = useState(false);
  const [similar, setSimilar] = useState<EventItem[]>(preview?.similar ?? []);
  const [dismissed, setDismissed] = useState(false);
  const similarRequest = useRef(0);
  const zone = body?.timezone && event ? body.timezone : localTimeZone();
  const connections = demo.people.filter((person) => person.connected && !person.dummy);
  const editing = !!event;

  const similarStart = dateSet ? toRfc3339(startDate, startTime) : "";
  const similarPoint = !online && point ? `${point.lat_e6},${point.lon_e6}` : "";
  useEffect(() => {
    if (event || preview || dismissed) return;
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
      setFound(await searchPlaces(address.trim()));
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
    if (!editing && step === 0) { setStep(1); return; }
    if (!online && address.trim().length < 3) return setError(itemError("address_required"));
    if (online && !validHttps(onlineUrl)) return setError(itemError("online_link_required"));
    if (external && !validHttps(externalUrl)) return setError(itemError("invalid_external_link"));
    if (!editing && step === 1) { setStep(2); return; }
    if (preview) return;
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
    if (draft.place && !draft.place.label) delete draft.place.label;
    setSaving(true);
    try {
      const result = await backend().events!.save({ body: draft, audience, invitees: audience === "invited" ? invitees : [], media, id: event?.id }, setProgress);
      if (result.status === "blocked") {
        setError(`This event wasn’t published: ${result.reason ?? "it breaks the community guidelines."}`);
        return;
      }
      notify(result.status === "held"
        ? "Your event is waiting for a person to review it. Only you can see it until then."
        : result.status === "pending_moderation"
          ? "Your event is being checked. It appears once the check is done."
          : editing ? "Event updated. People who answered get a notice." : "Event created.");
      onSaved?.(result.id);
      onClose();
      // The first event created asks for notifications in context (docs/specs/notification-permission.md).
      if (!editing) askAt("event");
    } catch (failure) {
      setError(itemError(failure));
    } finally {
      setSaving(false);
      setProgress(null);
    }
  }

  const status = progressText(progress);
  return (
    <Modal className={editing ? "item-composer" : "item-composer item-compose-sheet"} aria-label={editing ? "Edit event" : "Create event"} onClose={onClose} data-component="EventComposer">
      <form onSubmit={submit} aria-label={editing ? "Edit event" : "Create event"} noValidate>
        <header className="item-composer-header">
          <h2>{editing ? "Edit event" : "Make a plan. Invite your people."}</h2>
          <button type="button" className="item-composer-close" aria-label="Close" onClick={onClose}>×</button>
        </header>
        {!editing && <progress className="item-compose-progress" aria-label="Creation progress" max={3} value={step + 1} />}
        <div className="item-compose-step" hidden={!editing && step !== 0}>
          <label>Event name
            <input required maxLength={200} value={title} onChange={(e) => setTitle(e.currentTarget.value)} />
          </label>
          {!editing && !dismissed && similar.length ? (
            <section className="item-similar" aria-label={SIMILAR_HEADING} data-testid="event-similar">
              <strong>{SIMILAR_HEADING}</strong>
              <small>{SIMILAR_HINT}</small>
              <ul>
                {similar.map((item) => {
                  const cover = similarCover(item);
                  const where = item.body?.online ? "Online" : [item.venue, item.address].filter(Boolean).filter((v, i, all) => all.indexOf(v) === i).join(", ");
                  return (
                    <li key={item.id}>
                      <button type="button" onClick={() => openExisting(item)} aria-label={`Open ${item.title}`}>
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
              <button type="button" className="button outline" onClick={() => setDismissed(true)}>{SIMILAR_DISMISS}</button>
            </section>
          ) : null}
          <label>Description
            <textarea maxLength={4000} rows={3} value={text} onChange={(e) => setText(e.currentTarget.value)} />
          </label>
          {(parentEvents.length > 0 || parent) && <label>Conference or festival (optional)
            <select value={parent} onChange={(event) => setParent(event.currentTarget.value)}>
              <option value="">Standalone event</option>
              {parent && !parentEvents.some((event) => event.id === parent) && <option value={parent}>Current conference</option>}
              {parentEvents.map((event) => <option value={event.id} key={event.id}>{event.title}</option>)}
            </select>
          </label>}
          <fieldset className="item-times">
            <legend>When</legend>
            <label>Start date<input type="date" required value={startDate} onChange={(e) => { setStartDate(e.currentTarget.value); setDateSet(true); if (endDate < e.currentTarget.value) setEndDate(e.currentTarget.value); }} /></label>
            <label>Start time<input type="time" required value={startTime} onChange={(e) => { setStartTime(e.currentTarget.value); setDateSet(true); }} /></label>
            <label>End date<input type="date" required value={endDate} onChange={(e) => setEndDate(e.currentTarget.value)} /></label>
            <label>End time<input type="time" required value={endTime} onChange={(e) => setEndTime(e.currentTarget.value)} /></label>
            <small className="item-hint">{`Times are in ${zone.replace(/_/g, " ")}.`}</small>
          </fieldset>
        </div>
        <div className="item-compose-step" hidden={!editing && step !== 1}>
          <ItemMediaField max={1} value={media} onChange={setMedia} itemId={event?.id} label="Add a cover photo or video" disabled={saving} preview={!!preview} onBusy={setBusy} />
          <fieldset className="item-where">
            <legend>Where</legend>
            <div className="item-choice" role="radiogroup" aria-label="Where">
              <label><input type="radio" name={`${id}-where`} checked={!online} onChange={() => setOnline(false)} />At an address</label>
              <label><input type="radio" name={`${id}-where`} checked={online} onChange={() => setOnline(true)} />Online</label>
            </div>
            {online ? (
              <>
                <div className="item-nudge" role="note" aria-label={ONLINE_NUDGE_TITLE}>
                  <strong>{ONLINE_NUDGE_TITLE}</strong>
                  <p>{ONLINE_NUDGE}</p>
                  <button type="button" className="button outline" onClick={() => setOnline(false)}>Meet in person instead</button>
                </div>
                <label>Link to join online
                  <input type="url" inputMode="url" placeholder="https://" value={onlineUrl} onChange={(e) => setOnlineUrl(e.currentTarget.value)} />
                </label>
              </>
            ) : (
              <>
                <span className="item-address">
                  <label>Address
                    <input required maxLength={300} value={address} autoComplete="street-address"
                      onChange={(e) => { setAddress(e.currentTarget.value); setPoint(null); setFound(null); }} />
                  </label>
                    <button type="button" className="button outline" disabled={searching || address.trim().length < 3} onClick={() => void findAddress()}>
                      {searching ? "Searching…" : "Find on the map"}
                    </button>
                </span>
                <small className="item-hint">{point ? "On the map." : "Required: events are about meeting in person. Find it on the map so people nearby see it."}</small>
                {found ? (
                  found.length ? (
                    <ul className="item-found" aria-label="Places found">
                      {found.slice(0, 5).map((place, index) => {
                        const label = [place.name, place.address].filter(Boolean).join(", ");
                        return (
                          <li key={index}>
                            <button type="button" onClick={() => {
                              setAddress(place.address && place.name !== place.address ? `${place.name}, ${place.address}` : label);
                              if (place.latitude !== undefined && place.longitude !== undefined)
                                setPoint({ lat_e6: Math.round(place.latitude * 1e6), lon_e6: Math.round(place.longitude * 1e6), ...(place.name ? { label: place.name.slice(0, 120) } : {}) });
                              setFound(null);
                            }}>{label}</button>
                          </li>
                        );
                      })}
                    </ul>
                  ) : <p className="item-hint">Nothing found. You can keep the address as typed.</p>
                ) : null}

              </>
            )}
          </fieldset>
          <label className="item-check">
            <input type="checkbox" checked={external} onChange={(e) => setExternal(e.currentTarget.checked)} />
            This event is on an external platform
          </label>
          {external ? (
            <>
              <label>Link to the event page
                <input type="url" inputMode="url" placeholder="https://" value={externalUrl} onChange={(e) => setExternalUrl(e.currentTarget.value)} />
              </label>
              <small className="item-hint">{EXTERNAL_HINT}</small>
            </>
          ) : null}
          <TagEditor {...tags} />
        </div>
        <div className="item-compose-step" hidden={!editing && step !== 2}>
          {!online && (audience === "public" ? (
                  <div className="item-address-choice" role="radiogroup" aria-label={ADDRESS_CHOICE_LEGEND} data-testid="address-choice">
                    <strong>{ADDRESS_CHOICE_LEGEND}</strong>
                    {ADDRESS_CHOICES.map(([value, label, hint]) => (
                      <label key={value} className="item-audience-option">
                        <input type="radio" name={`${id}-address`} value={value} checked={addressFor === value} onChange={() => setAddressFor(value)} />
                        <span><strong>{label}</strong><small>{hint}</small></span>
                      </label>
                    ))}
                  </div>
                ) : <small className="item-hint">{ADDRESS_PRIVATE_HINT}</small>)}
          <fieldset className="item-signup" data-testid="signup-settings">
            <legend>{SIGNUP_LEGEND}</legend>
            <label className="item-check">
              <input type="checkbox" checked={approval} onChange={(e) => setApproval(e.currentTarget.checked)} />
              {APPROVAL_LABEL}
            </label>
            <small className="item-hint">{APPROVAL_HINT}</small>
            <strong className="item-subhead">{QUESTIONS_LABEL}</strong>
            {questions.map((q, index) => (
              <div key={q.id} className="item-question" role="group" aria-label={`Question ${index + 1}`}>
                <input aria-label={`Question ${index + 1}`} maxLength={MAX_QUESTION} value={q.text} placeholder="What should people tell you?"
                  onChange={(e) => { const value = e.currentTarget.value; setQuestions((list) => list.map((x) => (x.id === q.id ? { ...x, text: value } : x))); }} />
                <label className="item-check">
                  <input type="checkbox" checked={q.required}
                    onChange={(e) => { const value = e.currentTarget.checked; setQuestions((list) => list.map((x) => (x.id === q.id ? { ...x, required: value } : x))); }} />
                  {REQUIRED_LABEL}
                </label>
                <button type="button" className="button outline" aria-label={`Remove question ${index + 1}`}
                  onClick={() => setQuestions((list) => list.filter((x) => x.id !== q.id))}>Remove</button>
              </div>
            ))}
            {questions.length < MAX_QUESTIONS ? (
              <button type="button" className="button outline item-add-question"
                onClick={() => setQuestions((list) => [...list, { id: questionId(list), text: "", required: true }])}>{ADD_QUESTION}</button>
            ) : null}
            {questions.length ? <small className="item-hint">{QUESTIONS_HINT}</small> : null}
          </fieldset>
          <fieldset className="item-audience">
            <legend>Who can see it</legend>
            {EVENT_AUDIENCES.map(([value, label, hint]) => (
              <label key={value} className="item-audience-option">
                <input type="radio" name={`${id}-audience`} value={value} checked={audience === value} disabled={editing && audience !== value}
                  onChange={() => setAudience(value)} />
                <span><strong>{isAudienceKind(value) ? <AudienceIcon kind={value} size={16} /> : null} {label}</strong><small>{hint}</small></span>
              </label>
            ))}
            {editing ? <small className="item-hint">Who can see it stays as it was created.</small> : null}
            {audience === "invited" ? (
              <div className="item-invitees" role="group" aria-label="Invite">
                {connections.length ? connections.map((person) => (
                  <label key={person.id} className="item-check">
                    <input type="checkbox" checked={invitees.includes(person.id)}
                      onChange={(e) => setInvitees(e.currentTarget.checked ? [...invitees, person.id] : invitees.filter((x) => x !== person.id))} />
                    {person.name}
                  </label>
                )) : <p className="item-hint">Connect with people first to invite them.</p>}
              </div>
            ) : null}
          </fieldset>
        </div>
        {status ? <p className="item-status" role="status">{status}</p> : null}
        {error ? <p className="item-field-error" role="alert">{error}</p> : null}
        <footer className="item-composer-actions">
          <small>
            {audience === "public" ? "Public events are checked against the " : "End-to-end encrypted. Reports are still possible. "}
            {audience === "public" ? <a href="/legal/guidelines" onClick={(e) => { e.preventDefault(); setGuidelines(true); }}>community guidelines</a> : null}
            {audience === "public" ? "." : null}
          </small>
          <button type="button" className="button" onClick={!editing && step > 0 ? () => { setError(""); setStep(step - 1); } : onClose} disabled={saving}>
            {!editing && step > 0 ? "Back" : "Cancel"}
          </button>
          <button type="submit" className="button primary" disabled={saving || busy || !title.trim()}>
            {!editing && step < 2 ? "Continue" : saving ? "Saving…" : editing ? "Save changes" : "Create event"}
          </button>
        </footer>
      </form>
      {guidelines ? <LegalDialog doc="guidelines" onClose={() => setGuidelines(false)} /> : null}
    </Modal>
  );
}
