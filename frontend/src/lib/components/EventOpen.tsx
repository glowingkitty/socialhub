import { useState } from "react";
import { REAL_BACKEND } from "#lib/backend";
import { demo, personById } from "#lib/demo";
import { FILLER_HINT } from "#lib/demo-filler";
import { goingPeople } from "#lib/event-people";
import { placePhotos, useItemPicture, useItemTint } from "#lib/item-picture";
import { avatarSrc } from "#lib/media";
import { eventDate } from "#lib/list-groups";
import { SECTION_ICONS } from "#lib/refined-icons";
import { Highlight } from "#lib/search";
import { distanceOf } from "#lib/space-facts";
import { t } from "#lib/i18n";
import { formatDate } from "#lib/i18n/format";
import type { EventItem, Person } from "#lib/types";
import CatalogRemoval from "./CatalogRemoval";
import ConferenceChanges from "./ConferenceChanges";
import DummyLabel, { DummyHint } from "./DummyLabel";
import EventComposer from "./EventComposer";
import { showRequests } from "#lib/host-requests";
import { AudienceBadge, EventActions, EventLinks, EventRsvp, addEventToCalendar, hiddenAddressText, rsvpSummary } from "./EventDetailParts";
import EventSchedule from "./EventSchedule";
import GatheringCard from "./GatheringCard";
import GatheringShare from "./GatheringShare";
import ImportedFooter from "./ImportedFooter";
import InterestChips from "./InterestChips";
import JoinButton from "./JoinButton";
import Lucide from "./Lucide";
import MediaBadges from "./MediaBadges";
import { MapCard, OpenedBlock, OpenedPage, PictureCredits, PictureMosaic, SpaceStrip } from "./OpenedItem";
import PersonGrid from "./PersonGrid";
import ProfileSections from "./ProfileSections";
import RoundButton from "./RoundButton";
import TicketBadge from "./TicketBadge";
import TypePicture from "./TypePicture";

type Section = "schedule" | "about" | "people" | "place" | "pictures" | "more";

interface Props {
  event: EventItem;
  /** A conference's programme. */
  sessions: EventItem[];
  /** The conference a session belongs to can be opened. */
  hasConference: boolean;
  /** People you met who are interested and not going. */
  interested: string[];
  /** Other events to come at the same space or by the same host. */
  more: EventItem[];
  hosts: string[];
  query: string;
  mine: Set<string> | string[];
  sample: boolean;
  backLabel: string;
  onBack: () => void;
  onPerson: (id: string) => void;
  onSpace: (id: string) => void;
  onEvent: (id: string) => void;
}

/** An opened event in the refined design (docs/ui/refined, `PhEvA`, `SecPhE1`…`SecPhE3`): head, three buttons, swipeable sections. */
export default function EventOpen({ event, sessions, hasConference, interested, more, hosts, query, mine, sample, backLabel, onBack, onPerson, onSpace, onEvent }: Props) {
  const picture = useItemPicture(event, "feed");
  const tint = useItemTint(picture);
  const [square, setSquare] = useState(false);
  const [editing, setEditing] = useState(false);
  const photos = placePhotos(event);
  const familiar = goingPeople(event);
  const space = event.addressHidden || !event.spaceId ? undefined : demo.spaces.find((entry) => entry.id === event.spaceId);
  const online = !!event.body?.online;
  const session = !!event.parentEventId;
  const own = !!event.own || event.hostId === "me";
  const social = !event.listingSource || !!event.rsvp || !!familiar.length || !!interested.length;
  const sections: Section[] = [...(sessions.length ? ["schedule" as const] : []), "about", ...(social ? ["people" as const] : []),
    ...(!online ? ["place" as const] : []), ...(photos.length ? ["pictures" as const] : []), ...(more.length ? ["more" as const] : [])];
  const [chosen, setSection] = useState<Section>(sections[0]);
  const section = sections.includes(chosen) ? chosen : "about";
  const titles: Record<Section, string> = { schedule: t("events.schedule"), about: t("events.sectionAbout"), people: t("common.people"), place: t("places.kindPlace"), pictures: t("events.sectionPictures"), more: t("events.moreEvents") };

  // The demo's dates are English words; a single day is shown in the reader's language.
  const day = /^[A-Z][a-z]{2}, [A-Z][a-z]{2} \d{1,2}$/.test(event.date) ? eventDate(event.date, event.time) : null;
  const dateText = day ? formatDate(day, { weekday: "short", month: "short", day: "numeric" }) : event.date;
  const names = (ids: string[]) => personById(ids[0]).name.split(" ")[0];
  const friends = familiar.length ? familiar.length > 1 ? t("events.friendsGoing", { count: familiar.length }) : t("events.familiarGoingOne", { name: names(familiar) })
    : interested.length ? interested.length > 1 ? t("events.metInterestedMore", { name: names(interested), count: interested.length - 1 }) : t("events.metInterestedOne", { name: names(interested) }) : "";
  // Only the numbers the page shows today: everyone going, and whom of them you know.
  const others = event.rsvp ? Math.max(0, event.rsvp.going - familiar.length - (event.going ? 1 : 0)) : 0;
  const people = (ids: string[]) => ids.map(personById);
  const host = event.hostId ? personById(event.hostId) : undefined;
  const hostName = host?.name ?? event.host;
  const place = event.addressHidden ? t("events.addressArea") : event.venue || event.address;

  const body: Record<Section, () => React.ReactNode> = {
    schedule: () => <EventSchedule sessions={sessions} conference={event.conference} locked={!event.going && !event.interested} onOpen={onEvent} />,
    about: () => <>
      {event.interests?.length ? <OpenedBlock icon="tag" title={t("interests.tags")}>
        <InterestChips items={event.interests.map((key) => ({ key, private: false }))} mine={mine} />
      </OpenedBlock> : null}
      {event.description ? <OpenedBlock icon="text" title={t("events.fieldDescription")}>
        <p className="opened-text"><Highlight text={event.description} query={query} /></p>
        {hosts.map((name) => <p key={name}><Highlight text={name} query={query} /></p>)}
      </OpenedBlock> : null}
      {hostName ? host && host.id !== "me" ? <button type="button" className="host-pill" onClick={() => onPerson(host.id)}><img src={avatarSrc(host)} alt="" /><span><small>{t("events.hostedBy")}</small>{hostName}</span></button>
        : <div className="host-pill">{host ? <img src={avatarSrc(host)} alt="" /> : <span className="host-pill-icon"><Lucide name="users" size={22} /></span>}<span><small>{t("events.hostedBy")}</small>{hostName}</span></div> : null}
      {session && hasConference ? <button type="button" className="button outline conference-back" onClick={() => onEvent(event.parentEventId!)}>{t("events.viewConferenceSchedule")}</button> : null}
      <EventLinks event={event} />
      {!event.listingSource ? <EventRsvp event={event} disabled={sample || !!event.dummy} /> : null}
      {event.imported ? <ImportedFooter event={event} /> : null}
      {!event.dummy && (event.rsvp || event.body || !sample) ? <EventActions event={event} disabled={sample} onDeleted={onBack} editElsewhere /> : null}
      {!event.dummy ? <div className="catalog-removal-footer"><CatalogRemoval target={{ kind: "event", id: event.id }} /></div> : null}
    </>,
    people: () => <>
      <OpenedBlock icon="calendar-check" title={t("events.statusGoing")}
        kicker={event.rsvp ? familiar.length ? t("events.knownAndOthers", { known: familiar.length, others }) : rsvpSummary(event) : undefined}>
        {familiar.length ? <PersonGrid people={people(familiar)} label={t("events.knownGoing")} onOpen={(person: Person) => onPerson(person.id)} note={(person: Person) => person.id === event.hostId ? t("events.hostNote") : undefined} />
          : <p className="event-muted">{t(event.rsvp ? "events.noConnectionsGoing" : "events.noFamiliarFaces")}</p>}
      </OpenedBlock>
      {interested.length ? <OpenedBlock icon="star" title={t("events.rsvpInterested")} kicker={interested.length}>
        <PersonGrid people={people(interested)} label={t("events.rsvpInterested")} onOpen={(person: Person) => onPerson(person.id)} />
      </OpenedBlock> : null}
    </>,
    place: () => <>
      {space ? <SpaceStrip space={space} onOpen={() => onSpace(space.id)} /> : null}
      {session ? <div className="host-pill"><span className="host-pill-icon"><Lucide name="map-pin" size={22} /></span><span><small>{t("events.fieldLocation")}</small>{event.room || event.venue || t("events.roomPending")}</span></div>
        : <MapCard item={event} kind="event" name={space ? undefined : place} address={event.addressHidden ? undefined : event.address} distance={distanceOf(space)}
          hidden={event.addressHidden ? <span data-testid="address-hidden">{hiddenAddressText(event)}</span> : undefined} />}
    </>,
    pictures: () => <><PictureMosaic photos={photos} title={event.venue || event.title} /><PictureCredits photos={photos} /></>,
    more: () => <div className="opened-cards">{more.map((item) => <GatheringCard key={item.id} kind="event" item={item} onOpen={() => onEvent(item.id)} />)}</div>,
  };

  return <OpenedPage kind="event" tint={tint} backLabel={backLabel} onBack={onBack}>
    <header className="opened-head">
      <span className="opened-cover" data-square={square || undefined}>
        {picture.src ? <img src={picture.src} alt={picture.map ? t("places.mapOfLocation") : event.title} onError={picture.onError}
          onLoad={({ currentTarget }) => setSquare(!picture.map && currentTarget.naturalWidth / currentTarget.naturalHeight < 1.25)} /> : <TypePicture type={picture.type} />}
        {picture.own && (event.ai || event.cover) ? <MediaBadges ai={event.ai} /> : null}
        {picture.credit ? <span className="gathering-map-credit">{picture.credit}</span> : null}
      </span>
      <div className="opened-titles">
        <h1><Highlight text={event.title} query={query} /></h1>
        {event.dummy ? <DummyLabel /> : null}
        {friends ? <button type="button" className="friends-pill" aria-label={t("events.friendsShow", { text: friends })} onClick={() => setSection("people")}>
          <span>{(familiar.length ? familiar : interested).slice(0, 3).map((id) => <img key={id} src={avatarSrc(personById(id))} alt="" />)}</span>{friends}
        </button> : null}
      </div>
      <div className="opened-facts">
        {event.cancelled ? <span className="opened-fact event-cancelled">{t("events.cancelled")}</span> : null}
        {event.date ? <button type="button" className="opened-fact" disabled={!!event.dummy} aria-label={t("events.dateToCalendar", { date: dateText })} title={t("events.addToCalendar")} onClick={() => addEventToCalendar(event, sample)}><Lucide name="calendar" size={18} />{dateText}</button> : null}
        {event.time ? <span className="opened-fact"><Lucide name="clock" size={18} />{event.time.replace(/\s*–\s*/, " – ")}</span> : null}
        {event.ticketRequired ? <TicketBadge /> : null}
      </div>
      {event.imported ? <ConferenceChanges eventId={event.id} /> : null}
      {space ? <SpaceStrip space={space} onOpen={() => onSpace(space.id)} />
        : online ? <span className="opened-fact"><Lucide name="globe" size={18} />{t("events.onlineEvent")}</span>
        : session || !REAL_BACKEND && !event.address && !event.addressHidden ? null
        : <MapCard item={event} kind="event" name={place} address={event.addressHidden ? undefined : event.address} canNavigate={false}
          hidden={event.addressHidden ? <span>{hiddenAddressText(event)}</span> : undefined} />}
      <JoinButton event={event} row={{
        start: own && !sample && event.body ? <RoundButton icon="pencil" label={t("events.editEvent")} tone="soft" size={60} iconSize={26} onClick={() => setEditing(true)} /> : undefined,
        end: event.dummy ? null : <GatheringShare kind="event" id={event.id} audience={event.audience} authorId={event.hostId} own={event.own || event.hostId === demo.me.id} round />,
      }} />
      {own && event.rsvp?.pending ? <button type="button" className="friends-pill host-requests-open" onClick={() => showRequests(event.id)}>
        <Lucide name="user-plus" size={20} />{t("events.requestsPeople", { count: event.rsvp.pending })}</button> : null}
      {event.dummy ? <DummyHint>{FILLER_HINT.event}</DummyHint> : null}
      {!event.listingSource ? <AudienceBadge event={event} /> : null}
      {event.status && event.moderationReason ? <p className="opened-note">{event.moderationReason}</p> : null}
    </header>
    <ProfileSections tabs={sections} selected={section} label={event.title} title={(tab) => titles[tab as Section]}
      icon={(tab) => <Lucide name={tab === "schedule" ? "calendar-days" : tab === "more" ? "calendar" : SECTION_ICONS[tab]} size={24} stroke={2.2} />}
      select={(tab) => setSection(tab as Section)}>
      {(tab) => <div className="opened-section">{body[tab as Section]()}</div>}
    </ProfileSections>
    {editing ? <EventComposer event={event} onClose={() => setEditing(false)} /> : null}
  </OpenedPage>;
}
