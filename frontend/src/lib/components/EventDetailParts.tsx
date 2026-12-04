import { useState } from "react";
import AudienceIcon, { isAudienceKind } from "./AudienceIcon";
import { backend } from "#lib/backend";
import { notify } from "#lib/demo";
import type { ReportReason } from "#lib/backend/types";
import type { EventItem, RsvpStatus } from "#lib/types";
import { AUDIENCE_BADGE, RSVP_LABELS, downloadIcs, externalLabel, itemError } from "#lib/gatherings";
import EventComposer from "./EventComposer";
import ReportDialog from "./ReportDialog";
import CommunityListingSource from "./CommunityListingSource";
import "./EventDetailParts.css";

const mineOf = (event: EventItem): RsvpStatus | null => event.rsvp?.mine ?? (event.going ? "going" : null);

const RSVP_NOTICE: Record<RsvpStatus | "leave", string> = {
  going: "You’re going! Added to your events.",
  interested: "Marked as interested.",
  not_going: "Thanks for letting the host know.",
  leave: "You’re no longer marked as going.",
};

/** Join (going), Interested and Not going; pressing the current answer again leaves. */
export function EventRsvp({ event, disabled }: { event: EventItem; disabled?: boolean }) {
  const [busy, setBusy] = useState(false);
  const mine = mineOf(event);
  const over = !!event.endsAt && new Date(event.endsAt).getTime() < Date.now();
  async function answer(status: RsvpStatus | null) {
    if (busy) return;
    setBusy(true);
    try {
      await backend().events!.rsvp(event.id, status);
      notify(RSVP_NOTICE[status ?? "leave"]);
    } catch (error) {
      notify(itemError(error));
    } finally {
      setBusy(false);
    }
  }
  const off = disabled || busy || over;
  return (
    <div className="event-rsvp" role="group" aria-label="Your answer" data-component="EventDetailParts">
      <button aria-pressed={mine === "going"} disabled={off}
        onClick={() => void answer(mine === "going" ? null : "going")}
        className={["sc-eventspage", "join", mine === "going" ? "going" : ""].filter(Boolean).join(" ")}>
        {mine === "going" ? RSVP_LABELS.leave : RSVP_LABELS.join}
      </button>
      <div className="event-rsvp-more">
        <button className="button outline" aria-pressed={mine === "interested"} disabled={off}
          onClick={() => void answer(mine === "interested" ? null : "interested")}>{RSVP_LABELS.interested}</button>
        <button className="button outline" aria-pressed={mine === "not_going"} disabled={off}
          onClick={() => void answer(mine === "not_going" ? null : "not_going")}>{RSVP_LABELS.notGoing}</button>
      </div>
      {over ? <small className="event-muted">This event is over.</small> : null}
    </div>
  );
}

/** "3 going · 1 interested": plain counts, the same for everyone. */
export function rsvpSummary(event: EventItem) {
  if (!event.rsvp) return null;
  const { going, interested } = event.rsvp;
  return `${going} going · ${interested} interested`;
}

/** The external event page and the online link, opened only when the person taps them. */
export function EventLinks({ event }: { event: EventItem }) {
  if (event.listingSource) return <CommunityListingSource source={event.listingSource} />;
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
      {external ? <small className="event-muted">The host added this link. SocialHub doesn’t check that page.</small> : null}
      {online ? (
        <a className="button outline event-online" href={online} target="_blank" rel="noopener noreferrer nofollow" referrerPolicy="no-referrer">
          Join online ↗
        </a>
      ) : null}
    </div>
  );
}

export function AudienceBadge({ event }: { event: Pick<EventItem, "audience" | "status"> }) {
  if (!event.audience && !event.status) return null;
  return (
    <span className="event-badges" data-component="EventDetailParts">
      {event.audience ? <span className="item-badge" data-audience={event.audience}>{isAudienceKind(event.audience) ? <AudienceIcon kind={event.audience} size={14} /> : null} {AUDIENCE_BADGE[event.audience]}</span> : null}
      {event.status === "held" || event.status === "pending_moderation" ? <span className="item-badge waiting">Waiting for review</span> : null}
      {event.status === "restricted" ? <span className="item-badge waiting">Hidden after a report</span> : null}
    </span>
  );
}

/** Calendar, edit, delete, report and (hosts) who is coming. */
export function EventActions({ event, disabled, onDeleted }: { event: EventItem; disabled?: boolean; onDeleted: () => void }) {
  const [editing, setEditing] = useState(false);
  const [reporting, setReporting] = useState(false);
  const [confirming, setConfirming] = useState(false);
  const [attendees, setAttendees] = useState<{ id: string; name: string; status: string }[] | null>(null);
  const events = backend().events!;
  const own = !!event.own || event.hostId === "me";
  return (
    <div className="event-actions" data-component="EventDetailParts">
      <div className="event-action-row">
        <button className="button outline" disabled={disabled}
          onClick={() => void events.ics(event.id).then(downloadIcs).catch((error) => notify(itemError(error)))}>Add to calendar</button>
        {own ? (
          <>
            <button className="button outline" disabled={disabled} onClick={() => setEditing(true)}>Edit event</button>
            <button className="button outline" disabled={disabled}
              onClick={() => void events.attendees(event.id).then(setAttendees).catch((error) => notify(itemError(error)))}>See who’s coming</button>
            <button className="button outline danger" disabled={disabled} onClick={() => setConfirming(true)}>Delete event</button>
          </>
        ) : event.body && !event.listingSource ? (
          <button className="button outline" disabled={disabled} onClick={() => setReporting(true)}>Report event</button>
        ) : null}
      </div>
      {confirming ? (
        <div className="event-confirm" role="alertdialog" aria-label="Delete this event?">
          <p>Delete this event? People who answered are told it was cancelled.</p>
          <button className="button" onClick={() => setConfirming(false)}>Keep it</button>
          <button className="button primary danger" onClick={() => {
            setConfirming(false);
            void events.remove(event.id).then(() => { notify("Event deleted. People who answered were told."); onDeleted(); })
              .catch((error) => notify(itemError(error)));
          }}>Delete</button>
        </div>
      ) : null}
      {attendees ? (
        <section className="event-attendees" aria-label="Who’s coming">
          <h3>Who’s coming</h3>
          {attendees.length ? (
            <ul>{attendees.map((a) => <li key={a.id}>{a.name}<small>{a.status === "going" ? "Going" : "Interested"}</small></li>)}</ul>
          ) : <p className="event-muted">Nobody has answered yet.</p>}
          <small className="event-muted">Only you as the host see this list.</small>
        </section>
      ) : null}
      {editing ? <EventComposer event={event} onClose={() => setEditing(false)} /> : null}
      {reporting ? (
        <ReportDialog kind="post" noun="event" encrypted={event.audience !== "public" && !!event.audience} onClose={() => setReporting(false)}
          onSend={async (reason: ReportReason, note: string) => {
            await events.report?.(event.id, reason, note);
            notify("Thanks. The event is hidden for you and a person will look at it.");
            onDeleted();
          }} />
      ) : null}
    </div>
  );
}
