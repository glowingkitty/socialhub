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
import "./CommunityMap.css";
import type { EventItem, SpaceItem } from "#lib/types";
interface Props {
  kind: "event" | "space";
  items: (EventItem | SpaceItem)[];
  selectedId?: string;
  onSelect: (id: string) => void;
}
export default function CommunityMap(props: Props) {
  useStore();
  const { kind, items, selectedId = "", onSelect } = props;
  return (
    <>
      <div
        role={"region"}
        aria-label={`Illustrative Berlin map of ${kind === "event" ? "events" : "community spaces"}`}
        className={["map"].filter(Boolean).join(" ")}
        data-component="CommunityMap"
      >
        <div
          aria-hidden={"true"}
          className={["park park-one"].filter(Boolean).join(" ")}
          data-component="CommunityMap"
        ></div>
        <div
          aria-hidden={"true"}
          className={["park park-two"].filter(Boolean).join(" ")}
          data-component="CommunityMap"
        ></div>
        <div
          aria-hidden={"true"}
          className={["river"].filter(Boolean).join(" ")}
          data-component="CommunityMap"
        ></div>
        <span
          aria-hidden={"true"}
          className={["district north"].filter(Boolean).join(" ")}
          data-component="CommunityMap"
        >
          FRIEDRICHSHAIN
        </span>
        <span
          aria-hidden={"true"}
          className={["district south"].filter(Boolean).join(" ")}
          data-component="CommunityMap"
        >
          KREUZBERG
        </span>
        {items.map((item, index) => (
          <Fragment key={index}>
            <button
              onClick={() => onSelect(item.id)}
              aria-label={`View ${item.title} on ${kind === "event" ? "events" : "spaces"} map`}
              aria-pressed={selectedId === item.id}
              className={["marker", selectedId === item.id ? "selected" : ""]
                .filter(Boolean)
                .join(" ")}
              style={{ left: `${item.x}%`, top: `${item.y}%` } as CSSProperties}
              data-component="CommunityMap"
            >
              <span
                className={["pin"].filter(Boolean).join(" ")}
                data-component="CommunityMap"
              >
                {kind === "event" ? "E" : "S"}
              </span>
              <span
                className={["label"].filter(Boolean).join(" ")}
                data-component="CommunityMap"
              >
                {item.title}
              </span>
            </button>
          </Fragment>
        ))}
        <span
          className={["caption"].filter(Boolean).join(" ")}
          data-component="CommunityMap"
        >
          Illustrative map · Berlin
        </span>
        {items.length === 0 ? (
          <>
            <p
              className={["no-results"].filter(Boolean).join(" ")}
              data-component="CommunityMap"
            >
              No matching places
            </p>
          </>
        ) : null}
      </div>
    </>
  );
}
