import { useState, type MouseEvent } from "react";
import { backend } from "#lib/backend";
import { demo, notify, saveDemo } from "#lib/demo";
import { applyJoined } from "#lib/join-state";
import { itemError, needsApproval, needsSignupForm, RSVP_LABELS } from "#lib/gatherings";
import { t } from "#lib/i18n";
import type { EventItem } from "#lib/types";
import { useGuestAccount } from "#lib/backend/guest";
import { addEventToCalendar, SignupForm } from "./EventDetailParts";
import Icon from "./Icon";
import "./JoinButton.css";

/**
 * Join / Leave on the event page and on event cards. A community listing is kept in the
 * account's private list; a member's event answers "going". Joining opens the calendar entry.
 * Apple: JoinButton.swift.
 */
export default function JoinButton({ event, compact = false }: { event: EventItem; compact?: boolean }) {
  const guest = !!useGuestAccount();
  const [busy, setBusy] = useState(false);
  const [form, setForm] = useState(false);
  const listing = !!event.listingSource;
  const approval = event.rsvp?.approval ?? null;
  const pending = approval === "pending";
  const declined = approval === "declined";
  const own = !!event.own || event.hostId === "me";
  const going = !!event.going && !pending && !declined;
  const over = !!event.endsAt && new Date(event.endsAt).getTime() < Date.now();
  // Sample events: no button on the card, a disabled one on the page.
  if (compact && (event.dummy || own || over)) return null;

  async function set(join: boolean) {
    const api = backend().events;
    if (listing) {
      if (api?.join) await api.join(event.id, join);
      else {
        applyJoined([...(demo.joinedListings ?? []).filter((id) => id !== event.id), ...(join ? [event.id] : [])]);
        event.going = join;
        saveDemo();
      }
    } else if (api) await api.rsvp(event.id, join ? "going" : null);
    else { event.going = join; saveDemo(); }
  }
  async function run(action: () => Promise<void>, notice: "events.rsvpNoticeGoing" | "events.rsvpNoticeLeave" | "events.askedHost", calendar: boolean) {
    if (busy) return;
    setBusy(true);
    try {
      await action();
      notify(t(notice));
      if (calendar) addEventToCalendar(event, false);
    } catch (error) {
      notify(itemError(error));
    } finally {
      setBusy(false);
    }
  }
  const asks = !own && !listing && needsApproval(event);
  async function signUp(answers: Record<string, string>) {
    await backend().events!.signup(event.id, answers);
    notify(t(asks ? "events.askedHost" : "events.rsvpNoticeGoing"));
    if (!asks) addEventToCalendar(event, false);
  }
  function press(click: MouseEvent) {
    click.stopPropagation();
    if (guest) return notify(t("events.joinNeedsAccount"));
    if (going || pending) return void run(() => set(false), "events.rsvpNoticeLeave", false);
    if (!own && !listing && needsSignupForm(event)) return setForm(true);
    if (asks) return void run(() => backend().events!.signup(event.id, {}), "events.askedHost", false);
    void run(() => set(true), "events.rsvpNoticeGoing", true);
  }
  const label = compact
    ? t(pending ? "events.approvalPending" : going ? "events.leave" : "events.join")
    : t(pending ? RSVP_LABELS.pending : going ? RSVP_LABELS.leave : asks ? RSVP_LABELS.ask : RSVP_LABELS.join);
  return <>
    <button type="button" data-component="JoinButton" aria-pressed={going || pending} disabled={busy || over || declined || !!event.dummy}
      className={["join-button", compact ? "compact" : "", going ? "going" : "", pending ? "pending" : ""].filter(Boolean).join(" ")}
      onClick={press}>
      {!compact && <Icon name={going ? "select" : "calendar"} width={18} height={18} />}
      {label}
    </button>
    {!compact && declined ? <small className="event-muted" role="status">{t(RSVP_LABELS.declined)}</small> : null}
    {form ? <SignupForm event={event} onClose={() => setForm(false)} onSend={signUp} /> : null}
  </>;
}
