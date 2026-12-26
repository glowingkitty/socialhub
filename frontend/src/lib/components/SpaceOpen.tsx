import type { ReactNode } from "react";
import { communityPlaces } from "#lib/community-places";
import { personById } from "#lib/demo";
import { FILLER_HINT } from "#lib/demo-filler";
import { placePhotos, useItemPicture, useItemTint } from "#lib/item-picture";
import { listingAttribution } from "#lib/listing-attribution";
import { SECTION_ICONS } from "#lib/refined-icons";
import { Highlight } from "#lib/search";
import { saveSpace } from "#lib/space-save";
import { distanceOf, starsOf } from "#lib/space-facts";
import { spaceTypeLabel } from "#lib/space-types";
import { t } from "#lib/i18n";
import type { Person, SpaceItem } from "#lib/types";
import ActionRow from "./ActionRow";
import CatalogRemoval from "./CatalogRemoval";
import DummyLabel, { DummyHint } from "./DummyLabel";
import GatheringShare from "./GatheringShare";
import InterestChips from "./InterestChips";
import Lucide from "./Lucide";
import NavigateAction from "./NavigateAction";
import { MapCard, OpenedBlock, OpenedPage, PictureCredits, PictureMosaic, goToSection } from "./OpenedItem";
import PersonGrid from "./PersonGrid";
import ProfileSections from "./ProfileSections";
import RoundButton from "./RoundButton";
import SpaceHours, { HoursList } from "./SpaceHours";
import TypePicture from "./TypePicture";

export type SpaceSection = "events" | "about" | "people" | "pictures" | "communities";

interface Props {
  space: SpaceItem;
  section: SpaceSection;
  onSection: (section: SpaceSection) => void;
  events: ReactNode;
  communities: ReactNode;
  /** People you met here, worked out on this device. */
  metHere: ReactNode;
  hosts: string[];
  query: string;
  mine: Set<string> | string[];
  sample: boolean;
  backLabel: string;
  onBack: () => void;
  onPerson: (id: string) => void;
  onEdit: () => void;
}

/** An opened space in the refined design (docs/ui/refined, `PhSpA`, `SecPhS1`…`SecPhS5`). */
export default function SpaceOpen({ space, section, onSection, events, communities, metHere, hosts, query, mine, sample, backLabel, onBack, onPerson, onEdit }: Props) {
  const picture = useItemPicture(space, "feed");
  const tint = useItemTint(picture);
  const photos = placePhotos(space);
  const stars = starsOf(space);
  const distance = distanceOf(space);
  const sections: SpaceSection[] = ["events", "about", "people", ...(photos.length ? ["pictures" as const] : []), "communities"];
  const titles: Record<SpaceSection, string> = { events: t("common.events"), about: t("spaces.tabAbout"), people: t("common.people"), pictures: t("events.sectionPictures"), communities: t("groups.communityTab") };
  const places = communityPlaces(space);
  // What today's page says about it, without a star where nobody rated.
  const facts = [stars ? "" : /^0\b/.test(space.rating) ? "" : space.rating, spaceTypeLabel(space.category), distance ? "" : space.city].filter(Boolean).join(" · ");

  const openPictures = (from: HTMLElement) => goToSection(from, () => onSection("pictures"));

  const body: Record<SpaceSection, () => ReactNode> = {
    events: () => events,
    about: () => <>
      {space.interests?.length ? <OpenedBlock icon="tag" title={t("interests.tags")}>
        <InterestChips items={space.interests.map((key) => ({ key, private: false }))} mine={mine} />
      </OpenedBlock> : null}
      {space.description ? <OpenedBlock icon="text" title={t("events.fieldDescription")}>
        <p className="opened-text"><Highlight text={space.description} query={query} /></p>
        {hosts.map((host) => <p key={host}><Highlight text={host} query={query} /></p>)}
      </OpenedBlock> : null}
      {space.hours.trim() ? <OpenedBlock icon="clock" title={t("spaces.openingHours")}><HoursList hours={space.hours} /></OpenedBlock> : null}
      {places.length || space.address ? <OpenedBlock icon="map-pin" title={t("places.kindPlace")}>
        <MapCard item={space} kind="space" address={places[0]?.address ?? space.address} distance={distance} />
        {places.slice(1).map((place) => <p key={place.id}><Highlight text={place.address} query={query} /></p>)}
      </OpenedBlock> : null}
      {space.website ? <a className="host-pill" href={space.website} target="_blank" rel="noopener noreferrer"><span className="host-pill-icon"><Lucide name="globe" size={22} /></span>{t("spaces.website")}</a> : null}
      {space.listingSource ? <p className="gathering-source">
        <a href={space.listingSource.url} target="_blank" rel="noopener noreferrer nofollow">{space.listingSource.name}</a>
        {listingAttribution(space.listingSource) ? <> · {listingAttribution(space.listingSource)}</> : null}
      </p> : null}
      {!space.dummy ? <div className="catalog-removal-footer"><CatalogRemoval target={{ kind: "space", id: space.id }} /></div> : null}
    </>,
    people: () => <>
      <OpenedBlock icon="users" title={t("spaces.familiarFaces")}>
        {space.visitors.length ? <PersonGrid people={space.visitors.map(personById)} label={t("spaces.familiarFaces")} onOpen={(person: Person) => onPerson(person.id)} />
          : <p className="event-muted">{t("spaces.noFamiliarVisits")}</p>}
      </OpenedBlock>
      {metHere}
    </>,
    pictures: () => <><PictureMosaic photos={photos} title={space.title} /><PictureCredits photos={photos} /></>,
    communities: () => communities,
  };

  return <OpenedPage kind="space" tint={tint} backLabel={backLabel} onBack={onBack}>
    <div className="opened-pictures">
      {photos.length > 1 ? <PictureMosaic photos={photos} title={space.title} limit={3} onOpen={openPictures} />
        : picture.src ? <img src={picture.src} alt={picture.map ? t("places.mapOfLocation") : space.title} onError={picture.onError} /> : <TypePicture type={picture.type} />}
      {photos.length > 1 ? <button type="button" className="opened-count" aria-label={t("story.itemPhotos", { count: photos.length })} onClick={(event) => openPictures(event.currentTarget)}><Lucide name="image" size={16} />{photos.length}</button>
        : picture.credit ? <span className="gathering-map-credit">{picture.credit}</span> : null}
    </div>
    <header className="opened-head">
      <div className="opened-titles">
        <h1><Highlight text={space.title} query={query} /></h1>
        {space.dummy ? <DummyLabel /> : null}
        <p className="space-rating">{stars ? <><Lucide name="star" size={16} filled /><b>{stars}</b></> : null}{facts ? <span>{stars ? "· " : ""}<Highlight text={facts} query={query} /></span> : null}</p>
      </div>
      <SpaceHours hours={space.hours} onOpen={() => onSection("about")} />
      <ActionRow
        // Your own space has its pencil where your own event has it; the map card in About still navigates.
        start={space.own && !sample ? <RoundButton icon="pencil" label={t("spaces.editSpace")} tone="soft" size={60} iconSize={26} onClick={onEdit} /> : <NavigateAction round={60} distance={distance} place={{ name: space.title, address: space.address || space.title, latitude: space.latitude, longitude: space.longitude }} />}
        main={{ icon: "bookmark", filled: space.saved, label: t(space.saved ? "spaces.saved" : "spaces.save"), className: space.saved ? "chosen" : undefined, "aria-pressed": space.saved, disabled: sample || !!space.dummy, onClick: () => saveSpace(space) }}
        end={space.dummy ? null : <GatheringShare kind="space" id={space.id} round />} />
      {space.dummy ? <DummyHint>{FILLER_HINT.space}</DummyHint> : null}
    </header>
    <ProfileSections tabs={sections} selected={sections.includes(section) ? section : "about"} label={space.title} title={(tab) => titles[tab as SpaceSection]}
      icon={(tab) => <Lucide name={SECTION_ICONS[tab]} size={24} stroke={2.2} />} select={(tab) => onSection(tab as SpaceSection)}>
      {(tab) => <div className="opened-section">{body[tab as SpaceSection]()}</div>}
    </ProfileSections>
  </OpenedPage>;
}
