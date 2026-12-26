import type { ReactNode } from "react";
import "./ItemCard.css";

interface Props {
  title: ReactNode;
  /** What opening it does, for screen readers ("View Repair Café"). */
  openLabel: string;
  onOpen: () => void;
  /** Photo, poster or map; always the same height. */
  picture: ReactNode;
  /** Laid over the picture's lower corner: "Ticket", an AI mark. */
  badges?: ReactNode;
  /** The square beside the title: a small line over a large one (Oct 25, ★ 4.7). */
  tile?: { small: ReactNode; large?: ReactNode; label?: string };
  meta?: ReactNode;
  /** People you know there. */
  faces?: string[];
  people?: ReactNode;
  /** The card's one button. */
  action?: ReactNode;
  children?: ReactNode;
}

/**
 * The refined design's card for events, spaces and projects: one size everywhere, picture on top,
 * two title lines at most, one button. The whole card opens the item.
 */
export default function ItemCard({ title, openLabel, onOpen, picture, badges, tile, meta, faces = [], people, action, children }: Props) {
  return <article className="item-card" data-component="ItemCard">
    <div className="item-card-picture">{picture}{badges ? <span className="item-card-badges">{badges}</span> : null}</div>
    <div className="item-card-body">
      <div className="item-card-head">
        {tile ? <span className="item-card-tile">
          <span className="item-card-tile-small" aria-hidden={!!tile.label || undefined}>{tile.small}</span>
          {tile.large ? <span className="item-card-tile-large" aria-hidden={!!tile.label || undefined}>{tile.large}</span> : null}
          {tile.label ? <span className="sr-only">{tile.label}</span> : null}
        </span> : null}
        <div className="item-card-titles">
          <h3 className="item-card-title"><button type="button" data-pinch-open aria-label={openLabel} onClick={onOpen}><span className="item-card-title-text">{title}</span></button></h3>
          {meta ? <p className="item-card-meta">{meta}</p> : null}
        </div>
      </div>
      {children}
      <div className="item-card-foot">
        <span className="item-card-people">
          {faces.length ? <span className="item-card-faces">{faces.slice(0, 3).map((src, index) => <img key={index} src={src} alt="" loading="lazy" decoding="async" />)}</span> : null}
          {people ? <span className="item-card-people-text">{people}</span> : null}
        </span>
        {action}
      </div>
    </div>
  </article>;
}
