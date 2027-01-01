import { useState, type MouseEvent, type ReactNode } from "react";
import { tick } from "#lib/haptics";
import { backend } from "#lib/backend";
import { demo, notify, saveDemo } from "#lib/demo";
import { applyJoined, readyToJoin } from "#lib/join-state";
import { itemError, joinWaits, needsApproval, needsSignupForm, RSVP_LABELS } from "#lib/gatherings";
import { t } from "#lib/i18n";
import type { EventItem } from "#lib/types";
import { useGuestAccount } from "#lib/backend/guest";
import { setInterested } from "#lib/event-interest";
import { conferenceLabel, starLocked } from "#lib/conference";
import { SignupForm } from "./EventDetailParts";
import { askCalendar } from "#lib/calendar-prompt";
import { REFINED } from "#lib/refined";
import ActionIcon from "./ActionIcon";
import ActionRow from "./ActionRow";
import Lucide from "./Lucide";
import RoundButton from "./RoundButton";
import "./JoinButton.css";

/**
 * Join / Leave on the event page and on event cards. A community listing is kept in the
 * account's private list; a member's event answers "going". Joining opens the calendar entry.
 * Apple: JoinButton.swift.
 */
export default function JoinButton({ event, compact = false, round = false, now, row }: { event: EventItem; compact?: boolean;
  /** Only a round plus, a check once you are going: a conference's schedule. */
  round?: boolean;
  /** A fixed clock, for previews and tests. */
  now?: number;
  /** The refined design's three-button row: `start` stands where the star would be when there is none (your own event). */
  row?: { start?: ReactNode; end: ReactNode } }) {
  const guest = !!useGuestAccount();
  const [busy, setBusy] = useState(false);
  const [form, setForm] = useState(false);
  // Optimistic answer: the button changes the moment it is pressed; a failure puts it back.
  const [shown, setShown] = useState<{ going: boolean; interested: boolean } | null>(null);
  const listing = !!event.listingSource;
  const approval = event.rsvp?.approval ?? null;
  const pending = approval === "pending";
  const declined = approval === "declined";
  const own = !!event.own || event.hostId === "me";
  const going = (shown ? shown.going : !!event.going) && !pending && !declined;
  // A conference session is starred only once the conference itself is marked (docs/specs/conference-schedules.md).
  const locked = starLocked(event);
  const over = !!event.endsAt && new Date(event.endsAt).getTime() < (now ?? Date.now());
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
    // Joining and leaving show at once; "asking the host" has no answer to show yet.
    const optimistic = notice !== "events.askedHost";
    if (optimistic) { setShown({ going: calendar, interested: false }); tick(); }
    try {
      await action();
      // During a rush of new guests the host lets people in, also on an open event.
      const waits = notice === "events.rsvpNoticeGoing" && joinWaits(event.id);
      notify(t(waits ? "events.askedHost" : notice));
      if (calendar && !waits && !round) askCalendar(event, "going");
    } catch (error) {
      notify(itemError(error));
    } finally {
      setShown(null);
      setBusy(false);
    }
  }
  const interested = (shown ? shown.interested : !!event.interested) && !going && !pending && !declined;
  async function toggleInterest(click: MouseEvent) {
    click.stopPropagation();
    if (busy) return;
    setBusy(true);
    const next = !interested;
    setShown({ going: false, interested: next });
    tick();
    try {
      await setInterested(event, next);
      notify(t(next ? "events.rsvpNoticeInterested" : "events.interestCleared"));
      // Tentative and free: the calendar file marks it so (calendar-prompt.ts asks first).
      if (next) askCalendar(event, "interested");
    } catch (error) {
      notify(itemError(error));
    } finally {
      setShown(null);
      setBusy(false);
    }
  }
  const asks = !own && !listing && needsApproval(event);
  async function signUp(answers: Record<string, string>) {
    await backend().events!.signup(event.id, answers);
    const waits = asks || joinWaits(event.id);
    notify(t(waits ? "events.askedHost" : "events.rsvpNoticeGoing"));
    if (!waits) askCalendar(event, "going");
  }
  function press(click: MouseEvent) {
    click.stopPropagation();
    if (guest && !going && !pending) return void readyToJoin(true).then((ready) => { if (ready) proceed(); }, (error) => notify(itemError(error)));
    proceed();
  }
  function proceed() {
    if (going || pending) return void run(() => set(false), "events.rsvpNoticeLeave", false);
    if (!own && !listing && needsSignupForm(event)) return setForm(true);
    if (asks) return void run(() => backend().events!.signup(event.id, {}), "events.askedHost", false);
    void run(() => set(true), "events.rsvpNoticeGoing", true);
  }
  const label = compact
    ? t(pending ? RSVP_LABELS.pending : going ? REFINED ? "events.statusGoing" : "events.leave" : "events.join")
    : t(pending ? RSVP_LABELS.pending : going ? RSVP_LABELS.leave : asks ? RSVP_LABELS.ask : RSVP_LABELS.join);
  // Marking an event is kept in an account.
  const star = !guest && !own && !pending && !declined && !over ? (
    <button type="button" data-component="JoinButton" aria-pressed={interested} disabled={!!event.dummy || locked}
      aria-label={compact ? `${t(RSVP_LABELS.interested)}, ${event.title}` : undefined} // i18n-ignore: translated parts
      className={["interest-button", compact ? "compact" : "", interested ? "on" : ""].filter(Boolean).join(" ")}
      onClick={toggleInterest}>
      <ActionIcon name="star" size={compact ? 16 : 20} />
      {compact ? null : t(RSVP_LABELS.interested)}
    </button>
  ) : null;
  const main = (
    <button type="button" data-component="JoinButton" aria-pressed={going || pending} disabled={over || declined || !!event.dummy || locked}
      className={["join-button", compact ? "compact" : "", going ? "going" : "", pending ? "pending" : ""].filter(Boolean).join(" ")}
      aria-label={REFINED && compact && going ? t(RSVP_LABELS.leave) : undefined} onClick={press}>
      {!compact && <ActionIcon name={going ? "select" : "calendar"} size={20} />}
      {compact && REFINED ? <Lucide name={going ? "check" : pending ? "clock" : "calendar-plus"} size={18} /> : null}
      {label}
    </button>
  );
  const wide = row ? <ActionRow
    start={!own && !pending && !declined && !over ? { icon: "star", label: t(RSVP_LABELS.interested), filled: interested, "aria-pressed": interested, disabled: !!event.dummy || locked, onClick: toggleInterest } : row.start}
    main={{
      icon: going ? "check" : pending ? "clock" : "calendar-plus", className: going || pending ? "chosen" : undefined, "aria-pressed": going || pending, disabled: over || declined || !!event.dummy || locked, onClick: press,
      // Pressing it again leaves or withdraws: only the picture and a short word say so on the button.
      name: over ? undefined : pending ? t(RSVP_LABELS.pending) : going ? t(RSVP_LABELS.leave) : undefined,
      label: t(over ? "events.overShort" : pending ? "events.waitingShort" : going ? "events.statusGoing" : asks ? RSVP_LABELS.ask : RSVP_LABELS.join),
    }}
    end={row.end} /> : null;
  if (round) return own || over || event.dummy ? null : <>
    <RoundButton icon={going ? "check" : pending ? "clock" : "plus"} tone={going ? "primary" : "soft"} size={48} iconSize={22} stroke={2.5} aria-pressed={going || pending}
      label={t(going ? "events.scheduleSaved" : "events.scheduleSave", { title: event.title })} disabled={declined || locked} onClick={press} />
    {form ? <SignupForm event={event} onClose={() => setForm(false)} onSend={signUp} /> : null}
  </>;
  return <>
    {wide ?? (compact ? <span className="join-actions">{REFINED ? null : star}{main}</span> : <>{main}{star}</>)}
    {!compact && locked ? <small className="event-muted" role="note">{t("events.starNeedsConference", { name: conferenceLabel(event) })}</small> : null}
    {!compact && declined ? <small className="event-muted" role="status">{t(RSVP_LABELS.declined)}</small> : null}
    {form ? <SignupForm event={event} onClose={() => setForm(false)} onSend={signUp} /> : null}
  </>;
}
