import DummyLabel from "./DummyLabel";
import { Highlight } from "#lib/search";
import { matchesSearch } from "#lib/search-text";
import {
  Fragment,
  useLayoutEffect,
  useRef,
  useState,
} from "react";
import { useStore } from "#lib/store";
import "./GatheringCard.css";
import type { EventItem, SpaceItem } from "#lib/types";
import { personById } from "#lib/demo";
import { avatarSrc, catalogPhotosOff, picturePlaceholder, pictureSrc } from "#lib/media";
import { API_URL } from "#lib/backend/mode";
import { postMedia } from "#lib/demo-post-store";
import MediaBadges, { AiLabel } from "./MediaBadges";
import TicketBadge from "./TicketBadge";
import JoinButton from "./JoinButton";
import { goingPeople } from "#lib/event-people";
import type { Post } from "#lib/types";
import { t } from "#lib/i18n";
import { spacePhotoUrl } from "./SpacePhotos";
import { REFINED } from "#lib/refined";
import { eventDate } from "#lib/list-groups";
import { formatDate, formatTime } from "#lib/i18n/format";
import { saveSpace } from "#lib/space-save";
import ItemCard from "./ItemCard";
import Lucide from "./Lucide";
import TypePicture from "./TypePicture";
import { useItemPicture } from "#lib/item-picture";
import { distanceOf, starsOf } from "#lib/space-facts";
import { spaceTypeLabel } from "#lib/space-types";
import { isOver } from "#lib/joined";
import { eventClock, eventStart } from "#lib/event-history";
interface Props {
  kind: "event" | "space";
  item: EventItem | SpaceItem;
  onOpen: () => void;
  compact?: boolean;
  dummy?: boolean;
  query?: string;
}
export default function GatheringCard(props: Props) {
  useStore();
  const { kind, item, onOpen, compact = false, query } = props;
  const isEvent = (record: EventItem | SpaceItem): record is EventItem =>
    kind === "event" && "attendees" in record;
  const familiar = (isEvent(item) ? goingPeople(item) : item.visitors).map(
    personById,
  );
  // Real and composed events keep their cover in the post media store.
  const assetKey = `${kind}/${item.id}`;
  const cover = (isEvent(item) && item.cover ? postMedia({ id: item.id } as Post)[0]?.thumbnail : undefined)
    || (item.image ? item.live ? item.image : pictureSrc(assetKey, item.image) : undefined);
  const snapshot = item.live && (!isEvent(item) || item.audience === "public")
    && item.latitude !== undefined && item.longitude !== undefined
    ? `${API_URL}/public/map-images/${kind}/${encodeURIComponent(item.id)}`
    : undefined;
  // The Join and star buttons sit over the card's bottom row: the row keeps clear of their real width.
  const slot = useRef<HTMLDivElement>(null);
  useLayoutEffect(() => {
    const node = slot.current;
    const actions = node?.querySelector<HTMLElement>(":scope > .join-actions");
    if (!node || !actions || typeof ResizeObserver === "undefined") return;
    const measure = () => node.style.setProperty("--join-actions-width", `${actions.offsetWidth}px`);
    measure();
    const observer = new ResizeObserver(measure);
    observer.observe(actions);
    return () => observer.disconnect();
  });
  const picture = useItemPicture(item);
  // Over: a past event you went to says "Went"; it has no Join button any more.
  const over = isEvent(item) && isOver(item, eventClock(), eventStart);
  const [failedSources, setFailedSources] = useState<string[]>([]);
  const photo = !catalogPhotosOff ? item.photos?.[0] : undefined;
  const photoSrc = photo && spacePhotoUrl(photo);
  const source = [cover, photoSrc, snapshot].find((url) => url && !failedSources.includes(url));
  const showSnapshot = !!source && source === snapshot;
  const details = [...new Set([isEvent(item) ? item.venue : item.city, item.address, item.description,
    item.host, item.hostId ? personById(item.hostId).name : undefined, item.listingSource?.name])]
    .filter((field): field is string => !!field && !!query?.trim() && matchesSearch(query, field));
  if (REFINED) {
    const name = familiar[0]?.name.split(" ")[0];
    const start = isEvent(item) ? item.startsAt ? new Date(item.startsAt) : eventDate(item.date, item.time) : null;
    const rating = isEvent(item) ? undefined : starsOf(item);
    const image = !picture.src ? <TypePicture type={picture.type} /> : <img key={picture.src} src={picture.src} loading="lazy" decoding="async"
      alt={picture.map ? isEvent(item) && item.body?.place?.visibility === "attendees" ? t("places.mapOfArea") : t("places.mapOfLocation") : ""}
      onError={picture.onError} />;
    return <div className="gathering-slot" data-component="GatheringCard">
      <ItemCard title={<Highlight text={item.title} query={query} />} onOpen={onOpen}
        openLabel={props.dummy ? t("events.viewDummy", { title: item.title }) : t("events.viewTitle", { title: item.title })}
        picture={<>{image}{picture.credit ? <span className="gathering-map-credit">{picture.credit}</span> : null}</>}
        badges={props.dummy || isEvent(item) && (item.ticketRequired || item.ai && picture.own) ? <>
          {props.dummy ? <DummyLabel /> : null}
          {isEvent(item) && item.ticketRequired ? <TicketBadge /> : null}
          {isEvent(item) && item.ai && picture.own ? <AiLabel compact /> : null}
        </> : undefined}
        tile={isEvent(item)
          ? start ? { small: formatDate(start, { month: "short" }), large: start.getDate(), label: formatDate(start, { dateStyle: "full" }) } : { small: <Lucide name="calendar" size={24} /> }
          : rating ? { small: <Lucide name="star" size={17} filled />, large: rating, label: item.rating } : { small: <Lucide name="map-pin" size={24} /> }}
        meta={isEvent(item)
          ? item.cancelled ? <span className="event-cancelled">{t("events.cancelled")}</span>
            : [start && item.startsAt ? formatTime(start) : item.time.split("–")[0], item.parentEventId && item.conference ? item.conference.shortName : item.venue].filter(Boolean).join(" · ")
          : [spaceTypeLabel(item.category), distanceOf(item) ?? item.distance].filter(Boolean).join(" · ")}
        faces={item.listingSource ? [] : familiar.map(avatarSrc)}
        people={item.listingSource ? kind === "space" ? t("places.spaceListing") : item.listingSource.name
          : name ? familiar.length > 1 ? `${name} +${familiar.length - 1}` : name
          : kind === "event" ? isEvent(item) && item.going ? t("events.youreGoing") : t("events.beFirst") : t("spaces.nextPlace")}
        action={props.dummy ? null : isEvent(item) ? <JoinButton key={item.id} event={item} compact />
          : item.dummy ? null : <button type="button" className="item-card-action" aria-pressed={item.saved} onClick={() => saveSpace(item)}>
            <Lucide name="bookmark" size={18} filled={item.saved} />{t(item.saved ? "spaces.saved" : "spaces.save")}
          </button>}>
        {details.map((detail) => <span className="gathering-search-detail" key={detail}><Highlight text={detail} query={query} /></span>)}
      </ItemCard>
    </div>;
  }
  return (
    <div className="gathering-slot" data-component="GatheringCard" ref={slot}>
      <button
        data-pinch-open
        onClick={onOpen}
        aria-label={props.dummy ? t("events.viewDummy", { title: item.title }) : t("events.viewTitle", { title: item.title })}
        className={[
          "gathering card",
          compact ? "compact" : "",
          kind === "space" ? "space" : "",
        ]
          .filter(Boolean)
          .join(" ")}
        data-component="GatheringCard"
      >
        <span
          className={["image-wrap"].filter(Boolean).join(" ")}
          data-component="GatheringCard"
        >
          <img
            key={source}
            src={source ?? picturePlaceholder(assetKey)}
            alt={showSnapshot ? isEvent(item) && item.body?.place?.visibility === "attendees" ? t("places.mapOfArea") : t("places.mapOfLocation") : ""}
            className={showSnapshot ? "thumbnail gathering-map-image" : "thumbnail"}
            loading="lazy"
            decoding="async"
            onError={() => { if (source) setFailedSources((failed) => [...failed, source]); }}
            data-component="GatheringCard"
          />
          {photo && source === photoSrc && <span className="gathering-map-credit">{photo.attribution}</span>}
          {showSnapshot ? <span className="gathering-map-credit">{/* i18n-ignore: map attribution */}© OpenStreetMap</span> : null}
          {isEvent(item) && item.ai && cover && source === cover ? <MediaBadges ai compact /> : null}
          {isEvent(item) && item.going ? (
            <>
              <span
                className={["status"].filter(Boolean).join(" ")}
                data-component="GatheringCard"
              >
                {over ? t("events.statusWent") : t("events.statusGoing")}
              </span>
            </>
          ) : isEvent(item) && item.interested && !over ? (
            <span className="status" data-component="GatheringCard">{t("events.statusInterested")}</span>
          ) : (
            <>
              {" "}
              {!isEvent(item) && item.saved ? (
                <>
                  <span
                    className={["status"].filter(Boolean).join(" ")}
                    data-component="GatheringCard"
                  >
                    {t("spaces.saved")}
                  </span>
                </>
              ) : null}
            </>
          )}
        </span>
        <span
          className={["content"].filter(Boolean).join(" ")}
          data-component="GatheringCard"
        >
          <strong data-component="GatheringCard"><Highlight text={item.title} query={query} /></strong>
          {props.dummy ? <DummyLabel /> : null}
          {isEvent(item) && item.cancelled ? <span className="gathering-search-detail event-cancelled">{t("events.cancelled")}</span> : null}
          {isEvent(item) && item.parentEventId && item.conference
            ? <span className="gathering-search-detail" data-testid="session-tag">{t(item.ticketRequired ? "events.atConferenceTicket" : "events.atConference", { name: item.conference.shortName })}</span>
            : isEvent(item) && item.ticketRequired ? <TicketBadge /> : null}
          {(isEvent(item) && item.parentEventId ? [] : details).map((detail) => <span className="gathering-search-detail" key={detail}><Highlight text={detail} query={query} /></span>)}
          <span
            className={["metadata"].filter(Boolean).join(" ")}
            data-component="GatheringCard"
          >
            {isEvent(item) ? (
              <>
                {item.date}
                <br data-component="GatheringCard" />
                {item.time}
              </>
            ) : (
              <>
                {" "}
                {item.distance}
                <br data-component="GatheringCard" />
                {item.rating}
              </>
            )}
          </span>
          <span
            className={["familiar"].filter(Boolean).join(" ")}
            data-component="GatheringCard"
          >
            {item.listingSource ? (
              <span className="friend-label" data-component="GatheringCard">{kind === "space" ? t("places.spaceListing") : item.listingSource.name}</span>
            ) : familiar.length ? (
              <>
                <span
                  className={["faces"].filter(Boolean).join(" ")}
                  data-component="GatheringCard"
                >
                  {familiar.slice(0, 3).map((person, index) => (
                    <Fragment key={index}>
                      <img
                        src={avatarSrc(person)}
                        alt={""}
                        data-component="GatheringCard"
                      />
                    </Fragment>
                  ))}
                </span>
                <span
                  className={["friend-label"].filter(Boolean).join(" ")}
                  data-component="GatheringCard"
                >{kind === "event" ? t(over ? "events.familiarWentOne" : "events.familiarGoingOne", { name: familiar[0].name.split(" ")[0] }) : t("spaces.visitorsOne", { name: familiar[0].name.split(" ")[0] })}</span>
              </>
            ) : (
              <>
                {" "}
                <span
                  className={["friend-label"].filter(Boolean).join(" ")}
                  data-component="GatheringCard"
                >
                  {kind === "event"
                    ? isEvent(item) && item.going
                      ? over ? t("events.youWent") : t("events.youreGoing")
                      : t("events.beFirst")
                    : t("spaces.nextPlace")}
                </span>
              </>
            )}
          </span>
        </span>
      </button>
      {isEvent(item) && !props.dummy && !compact && !over ? <JoinButton key={item.id} event={item} compact /> : null}
    </div>
  );
}
