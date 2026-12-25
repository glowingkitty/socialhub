/**
 * Check-ins at the very top of People (docs/specs/check-ins.md), above the location line and the
 * distance-sorted list: the banner ("did you arrive?"), the check-in sheet, "At 40C3 now" while
 * checked in to an event, and "At <space> now" for your own space check-in and for connections
 * checked in at spaces you saved. Apple: CheckinViews.swift.
 */
import { useEffect, useState } from "react";
import {
  checkInEvent, checkinState, checkInSpace, checkOutEvent, checkOutSpace, currentBanner, dismissCheckin, loadCheckins,
  orderedHere, refreshHere, shownSpaceCheckins,
} from "#lib/checkin-state";
import { bySpace, type Banner } from "#lib/checkins";
import { demo } from "#lib/demo";
import { congressEvents } from "#lib/conference-schedule";
import { useStore } from "#lib/store";
import { backend } from "#lib/backend";
import type { Person } from "#lib/types";
import CheckinBanner from "./CheckinBanner";
import CheckinSheet from "./CheckinSheet";
import HereNow from "./HereNow";

/** "Who's here" refreshes this often while People shows. */
const HERE_REFRESH_MS = 60_000;

export default function PeopleCheckins({ onOpen }: { onOpen: (id: string) => void }) {
  useStore();
  const available = !!backend().checkins;
  const [sheet, setSheet] = useState<Banner | null>(null);
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => {
    if (!available) return;
    void loadCheckins();
    const timer = setInterval(() => {
      setNow(Date.now());
      if (checkinState.event) void refreshHere();
    }, HERE_REFRESH_MS);
    return () => clearInterval(timer);
  }, [available]);
  if (!available || !checkinState.loaded) return null;

  // Conferences bundled in the app (40C3) are not in the loaded list.
  const events = [...demo.events, ...congressEvents.filter((event) => !demo.events.some(({ id }) => id === event.id))];
  const spaces = demo.spaces;
  const banner = currentBanner(events, spaces, now);
  const ownEvent = checkinState.event && new Date(checkinState.event.endsAt).getTime() > now ? checkinState.event : null;
  const ownSpace = checkinState.space && checkinState.space.until > now ? checkinState.space : null;
  const eventTitle = ownEvent ? events.find((event) => event.id === ownEvent.eventId)?.title ?? ownEvent.eventId : "";
  const received = bySpace(shownSpaceCheckins(spaces, now));
  const peopleAt = (spaceId: string): (Person & { met: boolean })[] => (received.get(spaceId) ?? [])
    .map((id) => demo.people.find((person) => person.id === id))
    .filter((person): person is Person => !!person)
    .map((person) => ({ ...person, met: true }));
  const spaceIds = [...new Set([...(ownSpace ? [ownSpace.spaceId] : []), ...received.keys()])];

  return <div className="people-checkins" data-component="PeopleCheckins">
    {banner ? <CheckinBanner banner={banner} onCheckIn={() => setSheet(banner)}
      onNotNow={() => dismissCheckin(banner.kind === "event" ? banner.event.id : banner.space.id)} /> : null}
    {ownEvent ? <HereNow kind="event" place={eventTitle} until={ownEvent.endsAt} busy={checkinState.busy}
      people={orderedHere(checkinState.here?.eventId === ownEvent.eventId ? checkinState.here.people : [])}
      count={checkinState.here?.count ?? 0} onLeave={() => void checkOutEvent()} onOpen={onOpen} /> : null}
    {spaceIds.map((id) => {
      const space = spaces.find((candidate) => candidate.id === id);
      if (!space) return null;
      const mine = ownSpace?.spaceId === id;
      return <HereNow key={id} kind="space" place={space.title} until={mine ? ownSpace!.until : null} busy={checkinState.busy}
        people={peopleAt(id)} onLeave={mine ? () => void checkOutSpace() : undefined} onOpen={onOpen} />;
    })}
    {sheet ? <CheckinSheet target={sheet.kind === "event" ? { kind: "event", event: sheet.event } : { kind: "space", space: sheet.space }}
      here={sheet.kind === "space" ? peopleAt(sheet.space.id) : []} settings={checkinState.settings} busy={checkinState.busy} onClose={() => setSheet(null)}
      onCheckIn={({ audience, notify }) => {
        const done = sheet.kind === "event" ? checkInEvent(sheet.event, events) : checkInSpace(sheet.space, audience, notify);
        void done.then(() => setSheet(null), () => {});
      }} /> : null}
  </div>;
}
