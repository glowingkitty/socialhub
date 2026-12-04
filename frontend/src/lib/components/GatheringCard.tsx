import MapPreview from "./MapPreview";
import DummyLabel from "./DummyLabel";
import { Highlight } from "#lib/search";
import { matchesSearch } from "#lib/search-text";
import {
  Fragment,
  useEffect,
  useId,
  type CSSProperties,
  type ChangeEvent,
  type FormEvent,
  type KeyboardEvent,
} from "react";
import { useStore } from "#lib/store";
import Modal from "#lib/Modal";
import { useLocalValue } from "./component-state";
import "./GatheringCard.css";
import type { EventItem, SpaceItem } from "#lib/types";
import { personById } from "#lib/demo";
import { avatarSrc, pictureSrc } from "#lib/media";
import { postMedia } from "#lib/demo-post-store";
import MediaBadges from "./MediaBadges";
import type { Post } from "#lib/types";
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
    "attendees" in record;
  let familiar = (isEvent(item) ? (item.rsvp ? item.rsvp.connectionsGoing.map((p) => p.id) : item.attendees) : item.visitors).map(
    personById,
  );
  // Real and composed events keep their cover in the post media store.
  const cover = isEvent(item) && item.cover ? postMedia({ id: item.id } as Post)[0]?.thumbnail : item.image ? pictureSrc(`${kind}/${item.id}`, item.image) : undefined;
  const details = [...new Set([isEvent(item) ? item.venue : item.city, item.address, item.description,
    item.host, item.hostId ? personById(item.hostId).name : undefined, item.listingSource?.name])]
    .filter((field): field is string => !!field && !!query?.trim() && matchesSearch(query, field));
  return (
    <>
      <button
        data-pinch-open
        onClick={onOpen}
        aria-label={`View ${item.title}${props.dummy ? ", dummy entry" : ""}`}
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
          {cover ? <img
            src={cover}
            alt={""}
            className={["thumbnail"].filter(Boolean).join(" ")}
            data-component="GatheringCard"
          /> : item.latitude !== undefined && item.longitude !== undefined
            ? <MapPreview passive latitude={item.latitude} longitude={item.longitude} zoom={14} small description={`Map of ${item.title}`} />
            : null}
          {isEvent(item) && item.ai && cover ? <MediaBadges ai compact /> : null}
          {isEvent(item) && item.going ? (
            <>
              <span
                className={["status"].filter(Boolean).join(" ")}
                data-component="GatheringCard"
              >
                Going
              </span>
            </>
          ) : (
            <>
              {" "}
              {!isEvent(item) && item.saved ? (
                <>
                  <span
                    className={["status"].filter(Boolean).join(" ")}
                    data-component="GatheringCard"
                  >
                    Saved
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
          {details.map((detail) => <span className="gathering-search-detail" key={detail}><Highlight text={detail} query={query} /></span>)}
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
              <span className="friend-label" data-component="GatheringCard">Community listing</span>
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
                >{`${familiar[0].name.split(" ")[0]} ${kind === "event" ? "is going" : "was here"}`}</span>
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
                      ? "You’re going"
                      : "Be the first to go"
                    : "Make this your next place"}
                </span>
              </>
            )}
          </span>
        </span>
      </button>
    </>
  );
}
