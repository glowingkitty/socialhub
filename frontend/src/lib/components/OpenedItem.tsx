import { useState, type CSSProperties, type ReactNode } from "react";
import { flushSync } from "react-dom";
import { spacePhotoUrl } from "./SpacePhotos";
import CatalogRemoval from "./CatalogRemoval";
import CommunityMap from "./CommunityMap";
import Lucide, { type LucideName } from "./Lucide";
import NavigateAction from "./NavigateAction";
import PaneClose from "./PaneClose";
import SectionHeader from "./SectionHeader";
import TypePicture from "./TypePicture";
import { useItemPicture } from "#lib/item-picture";
import { distanceOf } from "#lib/space-facts";
import { t } from "#lib/i18n";
import { reducedMotion } from "#lib/motion";
import type { EventItem, SpaceItem, SpacePhoto } from "#lib/types";
import "./OpenedItem.css";

/** An opened event or space in the refined design (docs/ui/refined, `PhEvA`, `PhSpA`): the picture's colour flows down behind the head. */
export function OpenedPage({ kind, tint, backLabel, onBack, children }: { kind: "event" | "space"; tint: string; backLabel: string; onBack: () => void; children: ReactNode }) {
  return <article className="opened-item" data-kind={kind} style={{ "--opened-tint": tint } as CSSProperties} data-component="OpenedItem">
    <button type="button" className={kind === "event" ? "sc-eventspage back" : "sc-spacespage back"} aria-label={t("events.backTo", { label: backLabel })} onClick={() => onBack()}>
      <PaneClose /><span className="opened-back"><Lucide name="chevron-left" size={22} stroke={2.6} />{backLabel}</span>
    </button>
    {children}
  </article>;
}

/** A heading with its content inside an opened item's section. */
export function OpenedBlock({ icon, title, kicker, children }: { icon: LucideName; title: ReactNode; kicker?: ReactNode; children: ReactNode }) {
  return <section className="opened-block"><SectionHeader icon={icon} kicker={kicker}>{title}</SectionHeader>{children}</section>;
}

/** The linked space under an event's title: picture, name, distance and a piece of map. */
export function SpaceStrip({ space, onOpen }: { space: SpaceItem; onOpen: () => void }) {
  const picture = useItemPicture(space);
  const distance = distanceOf(space);
  return <div className="space-strip" data-testid="event-space-card">
    <span className="space-strip-picture">{picture.src ? <img src={picture.src} alt="" onError={picture.onError} /> : <TypePicture type={picture.type} />}</span>
    <button type="button" className="space-strip-open" aria-label={t("events.viewTitle", { title: space.title })} onClick={onOpen}>
      <span className="space-strip-name">{space.title}</span>
      {distance ? <span className="space-strip-distance">{distance}</span> : null}
    </button>
    {space.latitude !== undefined ? <span className="space-strip-map" inert><CommunityMap kind="space" items={[space]} onSelect={onOpen} /></span> : null}
  </div>;
}

/** Map, address and the round navigate button. */
export function MapCard({ item, kind, name, address, distance, canNavigate = true, hidden }: { item: EventItem | SpaceItem; kind: "event" | "space"; name?: string; address?: string; distance?: string; canNavigate?: boolean;
  /** Why there is no exact address ("The address is shown after sign-up"). */ hidden?: ReactNode }) {
  return <div className="map-card" data-address-hidden={hidden ? true : undefined}>
    {item.latitude !== undefined || !("body" in item && item.body) && !item.live ? <CommunityMap kind={kind} items={[item]} onSelect={() => {}} /> : null}
    <div className="map-card-foot">
      <span className="map-card-text">
        <strong>{name || address}</strong>
        {name && address && name !== address ? <span>{address}</span> : null}
        {distance ? <span>{distance}</span> : null}
        {hidden}
      </span>
      {canNavigate && address ? <NavigateAction round={44} distance={distance} place={{ name: name || address, address, latitude: item.latitude, longitude: item.longitude }} /> : null}
    </div>
  </div>;
}

/** From the head to one of the sections below: chosen, moved into view and focused. The app moves the page, so the bars stay. */
export function goToSection(from: HTMLElement, choose: () => void) {
  const page = from.closest(".opened-item");
  flushSync(choose);
  page?.querySelector<HTMLElement>('.profile-sections-bar [role="tab"][aria-selected="true"]')?.focus({ preventScroll: true });
  page?.querySelector(".profile-sections-bar")?.scrollIntoView({ behavior: reducedMotion() ? "auto" : "smooth", block: "start" });
}

/** Several pictures beside each other; every one keeps its credit and its removal request. */
export function PictureMosaic({ photos, title, onOpen, limit }: { photos: SpacePhoto[]; title: string; onOpen?: (from: HTMLElement) => void; limit?: number }) {
  const [failed, setFailed] = useState<string[]>([]);
  const shown = photos.filter(({ id }) => !failed.includes(id)).slice(0, limit);
  return <div className="picture-mosaic" data-count={Math.min(shown.length, 4)}>
    {shown.map((photo, index) => {
      const image = <img src={spacePhotoUrl(photo)} alt={t("requests.catalogPhoto", { title })} loading={index > 2 ? "lazy" : undefined} decoding="async" onError={() => setFailed((ids) => [...ids, photo.id])} />;
      return onOpen ? <button type="button" key={photo.id} onClick={(event) => onOpen(event.currentTarget)}>{image}</button> : <figure key={photo.id}>{image}</figure>;
    })}
  </div>;
}
export function PictureCredits({ photos }: { photos: SpacePhoto[] }) {
  return <details className="picture-credits"><summary>{t("requests.photoCredits")}</summary>
    <ul>{photos.map((photo, index) => <li key={photo.id}>
      <span>{index + 1}. {photo.attribution} <a href={photo.source_url} target="_blank" rel="noreferrer">{t("requests.photoCredits")}</a>
        {photo.licence_url ? <> · <a href={photo.licence_url} target="_blank" rel="noreferrer">{photo.licence}</a></> : null}</span>
      <CatalogRemoval target={{ kind: "space_photo", id: photo.id }} />
    </li>)}</ul>
  </details>;
}
