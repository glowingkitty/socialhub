import { useState, type FormEvent } from "react";
import GatheringAction from "./GatheringAction";
import BottomSheet from "./BottomSheet";
import AudienceIcon, { isAudienceKind } from "./AudienceIcon";
import Modal from "#lib/Modal";
import { backend } from "#lib/backend";
import { setInterested } from "#lib/event-interest";
import { notify } from "#lib/demo";
import type { EventAttendee, ReportReason } from "#lib/backend/types";
import type { EventItem, RsvpStatus } from "#lib/types";
import { t } from "#lib/i18n";
import type { PlainKey } from "#lib/gatherings";
import {
  APPROVAL_TEXT, AUDIENCE_BADGE, MAX_ANSWER, RSVP_LABELS,
  checkAnswers, demoIcs, downloadIcs, withAvailability, externalLabel, fileName, itemError, needsApproval, questionsOf,
} from "#lib/gatherings";
import EventComposer from "./EventComposer";
import ReportDialog from "./ReportDialog";
import CommunityListingSource from "./CommunityListingSource";
import "./EventDetailParts.css";

const mineOf = (event: EventItem): RsvpStatus | null => event.interested ? "interested" : event.rsvp?.mine ?? (event.going ? "going" : null);

const RSVP_NOTICE: Record<RsvpStatus | "leave", PlainKey> = {
  going: "events.rsvpNoticeGoing",
  interested: "events.rsvpNoticeInterested",
  not_going: "events.rsvpNoticeNotGoing",
  leave: "events.rsvpNoticeLeave",
};

/**
 * Interested and Not going, behind the round "RSVP" action; Join is JoinButton on the page.
 * Pressing the current answer again leaves. Apple: EventDetailScreen.swift (rsvp).
 */
export function EventRsvp({ event, disabled }: { event: EventItem; disabled?: boolean }) {
  const [busy, setBusy] = useState(false);
  const [options, setOptions] = useState(false);
  const mine = mineOf(event);
  const over = !!event.endsAt && new Date(event.endsAt).getTime() < Date.now();
  async function answer(status: RsvpStatus | null) {
    if (busy) return;
    setBusy(true);
    try {
      // Interested is private (never sent to the server); "not going" and leaving clear it.
      if (status === "interested") await setInterested(event, true);
      else {
        if (event.interested) await setInterested(event, false);
        if (status || event.rsvp?.mine) await backend().events!.rsvp(event.id, status);
      }
      notify(t(RSVP_NOTICE[status ?? "leave"]));
    } catch (error) {
      notify(itemError(error));
    } finally {
      setBusy(false);
    }
  }
  const off = disabled || busy || over;
  return <>
    <GatheringAction icon="select" label={t("events.rsvpControl")} onClick={() => setOptions(true)} />
    {options && <BottomSheet heading={t("events.yourAnswer")} onClose={() => setOptions(false)}>
      <div className="event-rsvp" role="group" aria-label={t("events.yourAnswer")} data-component="EventDetailParts">
        <div className="event-rsvp-more">
          <button className="button outline" aria-pressed={mine === "interested"} disabled={off}
            onClick={() => void answer(mine === "interested" ? null : "interested")}>{t(RSVP_LABELS.interested)}</button>
          <button className="button outline" aria-pressed={mine === "not_going"} disabled={off}
            onClick={() => void answer(mine === "not_going" ? null : "not_going")}>{t(RSVP_LABELS.notGoing)}</button>
        </div>
        {over ? <small className="event-muted">{t("events.eventOver")}</small> : null}
      </div>
    </BottomSheet>}
  </>;
}

/** Downloads the calendar file, which the system calendar opens prefilled. */
export function addEventToCalendar(event: EventItem, sample: boolean, status: "going" | "interested" = "going") {
  const sealed = (file: { ics: string; filename: string }) => downloadIcs({ ...file, ics: withAvailability(file.ics, status) });
  if (sample || event.listingSource || !backend().events) {
    sealed({ ics: demoIcs(event), filename: fileName(event.title) });
    return;
  }
  void backend().events!.ics(event.id).then(sealed).catch(error => notify(itemError(error)));
}

export function EventCalendar({ event, sample }: { event: EventItem; sample: boolean }) {
  return <GatheringAction icon="calendar" label={t("events.addToCalendar")} onClick={() => addEventToCalendar(event, sample)} />;
}

/** The sign-up form: the host's questions (required ones marked), answers sealed to the host. */
export function SignupForm({ event, onClose, onSend }: { event: EventItem; onClose: () => void; onSend: (answers: Record<string, string>) => Promise<void> }) {
  const questions = questionsOf(event);
  const [answers, setAnswers] = useState<Record<string, string>>({});
  const [error, setError] = useState("");
  const [sending, setSending] = useState(false);
  async function submit(e: FormEvent) {
    e.preventDefault();
    const problem = checkAnswers(questions, answers);
    if (problem) return setError(itemError(problem));
    setSending(true);
    setError("");
    try {
      await onSend(answers);
      onClose();
    } catch (failure) {
      setError(itemError(failure));
    } finally {
      setSending(false);
    }
  }
  return (
    <Modal className="item-composer signup-form" aria-label={t("events.signupFor", { title: event.title })} onClose={onClose} data-component="EventDetailParts">
      <form onSubmit={submit} aria-label={t("events.signupFor", { title: event.title })} noValidate>
        <header className="item-composer-header">
          <h2>{t("events.signupFor", { title: event.title })}</h2>
          <button type="button" className="item-composer-close" aria-label={t("common.close")} onClick={onClose}>×</button>
        </header>
        {questions.map((q) => (
          <label key={q.id}>
            <span>{q.text}{q.required ? <span className="signup-required"> {t("events.answerRequired")}</span> : <span className="event-muted"> {t("events.answerOptional")}</span>}</span>
            <textarea rows={2} maxLength={MAX_ANSWER} required={q.required} value={answers[q.id] ?? ""}
              onChange={(e) => { const value = e.currentTarget.value; setAnswers((all) => ({ ...all, [q.id]: value })); }} />
          </label>
        ))}
        <small className="item-hint">{needsApproval(event) ? t("events.signupFormHintApproval") : t("events.signupFormHint")}</small>
        {error ? <p className="item-field-error" role="alert">{error}</p> : null}
        <footer className="item-composer-actions">
          <button type="button" className="button" onClick={onClose} disabled={sending}>{t("common.cancel")}</button>
          <button type="submit" className="button primary" disabled={sending}>
            {sending ? t("events.sending") : needsApproval(event) ? t(RSVP_LABELS.ask) : t("events.signUp")}
          </button>
        </footer>
      </form>
    </Modal>
  );
}

/** Where the event is when its address is hidden from this reader. */
export function hiddenAddressText(event: EventItem) {
  return event.rsvp?.approval === "pending" ? t("events.addressPending") : t("events.addressHidden");
}

/** "3 going · 1 interested": plain counts, the same for everyone. */
export function rsvpSummary(event: EventItem) {
  if (!event.rsvp) return null;
  return t("events.rsvpSummary", { going: event.rsvp.going });
}

/** The external event page and the online link, opened only when the person taps them. */
export function EventLinks({ event }: { event: EventItem }) {
  if (event.listingSource) return <CommunityListingSource source={event.listingSource} website={event.externalUrl} />;
  const external = event.body?.external?.url ?? event.externalUrl;
  const online = event.body?.online?.url;
  if (!external && !online) return null;
  const host = external ? backend().events?.linkHost(external) ?? null : null;
  return (
    <div className="event-links" data-component="EventDetailParts">
      {external ? (
        <a className="button primary event-external" href={external} target="_blank" rel="noopener noreferrer nofollow" referrerPolicy="no-referrer">
          {externalLabel(host)} ↗
        </a>
      ) : null}
      {external ? <small className="event-muted">{t("events.externalNote")}</small> : null}
      {online ? (
        <a className="button outline event-online" href={online} target="_blank" rel="noopener noreferrer nofollow" referrerPolicy="no-referrer">
          {t("events.joinOnline")} ↗
        </a>
      ) : null}
    </div>
  );
}

export function AudienceBadge({ event }: { event: Pick<EventItem, "audience" | "status"> }) {
  if (!event.audience && !event.status) return null;
  return (
    <span className="event-badges" data-component="EventDetailParts">
      {event.audience ? <span className="item-badge" data-audience={event.audience}>{isAudienceKind(event.audience) ? <AudienceIcon kind={event.audience} size={14} /> : null} {t(AUDIENCE_BADGE[event.audience])}</span> : null}
      {event.status === "held" || event.status === "pending_moderation" ? <span className="item-badge waiting">{t("events.waitingReview")}</span> : null}
      {event.status === "restricted" ? <span className="item-badge waiting">{t("events.hiddenAfterReport")}</span> : null}
    </span>
  );
}

/** Calendar, edit, delete, report and (hosts) who is coming. */
export function EventActions({ event, disabled, onDeleted, editElsewhere = false }: { event: EventItem; disabled?: boolean; onDeleted: () => void; /** The page has its own edit button. */ editElsewhere?: boolean }) {
  const [editing, setEditing] = useState(false);
  const [reporting, setReporting] = useState(false);
  const [confirming, setConfirming] = useState(false);
  const [attendees, setAttendees] = useState<EventAttendee[] | null>(null);
  const events = backend().events!;
  const own = !!event.own || event.hostId === "me";
  const questions = questionsOf(event);
  const pending = event.rsvp?.pending ?? 0;
  const load = () => void events.attendees(event.id).then(setAttendees).catch((error) => notify(itemError(error)));
  async function decide(person: EventAttendee, decision: "accepted" | "declined") {
    try {
      await events.decide(event.id, person.id, decision);
      setAttendees((list) => list?.map((a) => (a.id === person.id ? { ...a, approval: decision } : a)) ?? null);
      notify(decision === "accepted" ? t("events.decisionAccepted", { name: person.name }) : t("events.decisionDeclined", { name: person.name }));
    } catch (error) {
      notify(itemError(error));
    }
  }
  return (
    <div className="event-actions" data-component="EventDetailParts">
      <div className="event-action-row">
        {own ? (
          <>
            {editElsewhere ? null : <button className="button outline" disabled={disabled} onClick={() => setEditing(true)}>{t("events.editEvent")}</button>}
            <button className="button outline" disabled={disabled} onClick={load}>
              {pending ? t("events.seeComingWaiting", { count: pending }) : t("events.seeComing")}
            </button>
            {editElsewhere ? null : <button className="button outline danger" disabled={disabled} onClick={() => setConfirming(true)}>{t("events.deleteEvent")}</button>}
          </>
        ) : event.body && !event.listingSource ? (
          <button className="button outline" disabled={disabled} onClick={() => setReporting(true)}>{t("events.reportEvent")}</button>
        ) : null}
      </div>
      {confirming ? (
        <div className="event-confirm" role="alertdialog" aria-label={t("events.deleteConfirmTitle")}>
          <p>{t("events.deleteConfirmBody")}</p>
          <button className="button" onClick={() => setConfirming(false)}>{t("events.keepIt")}</button>
          <button className="button primary danger" onClick={() => {
            setConfirming(false);
            void events.remove(event.id).then(() => { notify(t("events.eventDeleted")); onDeleted(); })
              .catch((error) => notify(itemError(error)));
          }}>{t("common.delete")}</button>
        </div>
      ) : null}
      {attendees ? (
        <section className="event-attendees" aria-label={t("events.whoComing")}>
          <h3>{t("events.whoComing")}</h3>
          {attendees.length ? (
            <ul>{attendees.map((a) => {
              const approval = a.approval && a.approval !== "none" ? a.approval : null;
              return (
                <li key={a.id} data-approval={approval ?? undefined}>
                  <span className="event-attendee-head">
                    <strong>{a.name}</strong>
                    <small>{approval ? t(APPROVAL_TEXT[approval]) : a.status === "going" ? t("events.statusGoing") : t("events.rsvpInterested")}</small>
                  </span>
                  {a.answers && questions.length ? (
                    <dl className="event-answers">
                      {questions.filter((q) => a.answers?.[q.id]).map((q) => (
                        <div key={q.id}><dt>{q.text}</dt><dd>{a.answers![q.id]}</dd></div>
                      ))}
                    </dl>
                  ) : null}
                  {a.answersUnreadable ? <small className="event-muted">{t("events.answersUnreadable")}</small> : null}
                  {approval === "pending" ? (
                    <span className="event-decide">
                      <button className="button primary" onClick={() => void decide(a, "accepted")} aria-label={t("events.acceptName", { name: a.name })}>{t("events.accept")}</button>
                      <button className="button outline" onClick={() => void decide(a, "declined")} aria-label={t("events.declineName", { name: a.name })}>{t("events.decline")}</button>
                    </span>
                  ) : null}
                </li>
              );
            })}</ul>
          ) : <p className="event-muted">{t("events.nobodyAnswered")}</p>}
          <small className="event-muted">{t("events.hostListHint")}</small>
        </section>
      ) : null}
      {editing ? <EventComposer event={event} onClose={() => setEditing(false)} /> : null}
      {reporting ? (
        <ReportDialog kind="post" noun="event" encrypted={event.audience !== "public" && !!event.audience} onClose={() => setReporting(false)}
          onSend={async (reason: ReportReason, note: string) => {
            await events.report?.(event.id, reason, note);
            notify(t("events.reportThanks"));
            onDeleted();
          }} />
      ) : null}
    </div>
  );
}
