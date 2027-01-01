import { useEffect, useState } from "react";
import { backend } from "#lib/backend";
import type { EventAttendee, EventJoining } from "#lib/backend/types";
import { demo, notify } from "#lib/demo";
import { itemError, needsApproval, questionsOf } from "#lib/gatherings";
import { hostRequests, listenForRequests, showRequests } from "#lib/host-requests";
import { t } from "#lib/i18n";
import { formatRelative } from "#lib/i18n/format";
import { avatarSrc } from "#lib/media";
import { useStore } from "#lib/store";
import { MainButton } from "./ActionRow";
import BottomSheet from "./BottomSheet";
import { SheetToggle } from "./FormSheet";
import RoundButton from "./RoundButton";
import "./HostRequests.css";

/** Shown before "Show all". */
const FIRST = 3;
type Loaded = { people: EventAttendee[]; joining: EventJoining | null };

/** Someone you know with their picture, anyone else with the drawn one of their id. */
const picture = ({ id, name }: EventAttendee) => avatarSrc(demo.people.find((person) => person.id === id) ?? { id, name, avatar: "" });

/** Opens the host's list from the event, the in-app notice and the notification. */
export function HostRequestsHost() {
  useStore();
  useEffect(listenForRequests, []);
  return hostRequests.event ? <HostRequests key={hostRequests.event} event={hostRequests.event} onClose={() => showRequests(null)} /> : null;
}

/**
 * The host's list of people who asked to join an event (docs/specs/events-projects.md "Who can
 * join, and the rush guard"): one by one, or all that are on this list together. People who ask
 * while it is open are not decided with them. Apple: HostRequestsSheet.swift.
 */
export default function HostRequests({ event: id, onClose, preview }: { event: string; onClose: () => void; preview?: Loaded }) {
  useStore();
  const events = backend().events;
  const [people, setPeople] = useState<EventAttendee[] | null>(preview?.people ?? null);
  const [joining, setJoining] = useState<EventJoining | null>(preview?.joining ?? null);
  const [all, setAll] = useState(false);
  const [busy, setBusy] = useState(false);
  const event = demo.events.find((entry) => entry.id === id);

  useEffect(() => {
    if (preview || !events) return;
    let live = true;
    Promise.all([events.attendees(id), events.joining?.get(id) ?? null]).then(([list, setting]) => {
      if (!live) return;
      // Latest first, as on the notification.
      setPeople(list.filter((person) => person.approval === "pending").sort((a, b) => (b.at ?? "").localeCompare(a.at ?? "")));
      setJoining(setting);
    }).catch((error) => { if (live) { notify(itemError(error)); onClose(); } });
    return () => { live = false; };
  }, [id]);
  if (!people) return null;

  async function run(action: () => Promise<void>) {
    if (busy) return;
    setBusy(true);
    try { await action(); } catch (error) { notify(itemError(error)); } finally { setBusy(false); }
  }
  const one = (person: EventAttendee, decision: "accepted" | "declined") => run(async () => {
    await events!.decide(id, person.id, decision);
    const left = people.filter((entry) => entry.id !== person.id);
    notify(t(decision === "accepted" ? "events.decisionAccepted" : "events.decisionDeclined", { name: person.name }));
    if (left.length) setPeople(left); else onClose();
  });
  const everyone = (decision: "accepted" | "declined") => run(async () => {
    await events!.decideAll!(id, people.map((person) => person.id), decision);
    notify(t(decision === "accepted" ? "events.requestsLetIn" : "events.requestsDeclined", { count: people.length }));
    onClose();
  });
  const plusOnly = (on: boolean) => run(async () => setJoining(await events!.joining!.set(id, on ? "plus" : "everyone")));

  const count = people.length;
  const questions = event ? questionsOf(event) : [];
  const shown = all ? people : people.slice(0, FIRST);
  const guests = people.every((person) => person.guest);
  return <BottomSheet className="host-requests" data-component="HostRequests" tint="#6b3a28" onClose={onClose}
    heading={count ? t(guests ? "events.requestsGuests" : "events.requestsPeople", { count }) : t("events.requestsNone")}
    note={count && !(event && needsApproval(event)) ? t("events.requestsRush") : event?.title}>
    <div className="host-requests-body">
      <ul>{shown.map((person) => {
        const when = person.at ? formatRelative(person.at, Date.now(), { numeric: "auto", style: "long" }) : "";
        return <li key={person.id}>
          <img src={picture(person)} alt="" />
          <span><strong>{person.name}</strong><small>{person.guest ? when ? t("events.requestGuest", { when }) : t("events.guest") : when}</small>
            {questions.filter((question) => person.answers?.[question.id]).map((question) => <small key={question.id} className="host-requests-answer">{question.text} <b>{person.answers![question.id]}</b></small>)}
            {person.answersUnreadable ? <small>{t("events.answersUnreadable")}</small> : null}</span>
          <RoundButton icon="x" tone="soft" size={46} iconSize={20} label={t("events.declineName", { name: person.name })} disabled={busy} onClick={() => void one(person, "declined")} />
          <RoundButton icon="check" tone="primary" size={46} iconSize={22} label={t("events.letIn", { name: person.name })} disabled={busy} onClick={() => void one(person, "accepted")} />
        </li>;
      })}</ul>
      {!all && count > FIRST ? <button type="button" className="host-requests-all" onClick={() => setAll(true)}>{t("events.requestsShowAll", { count })}</button> : null}
      {joining ? <div className="sheet-group"><SheetToggle icon="sparkles" checked={joining.who === "plus"} disabled={busy} onChange={(on) => void plusOnly(on)}>{t("events.requestsPlusOnly")}</SheetToggle></div> : null}
      {count > 1 && events?.decideAll ? <>
        <MainButton icon="check" label={t("events.requestsLetAllIn", { count })} disabled={busy} onClick={() => void everyone("accepted")} />
        <button type="button" className="host-requests-decline" disabled={busy} onClick={() => void everyone("declined")}>{t("events.requestsDeclineAll")}</button>
      </> : null}
    </div>
  </BottomSheet>;
}
