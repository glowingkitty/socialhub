import type { ReactNode } from "react";
import "./CollectionLayout.css";

interface Props {
  /** The page's own class for the list (`sc-eventspage`, `sc-spacespage`). */
  className: string;
  children: ReactNode;
}

/**
 * The event and space card list: its columns follow the width it gets (one on phones, two
 * side by side from 700px, CollectionLayout.css), never the window or the orientation.
 * Apple: GatheringOverview.swift `GatheringGroupList` with `CollectionLayout.cardColumns(for:)`.
 */
export default function CardList({ className, children }: Props) {
  return (
    <div className="collection-card-container" data-component="CardList">
      <div className={`${className} cards collection-card-list`}>{children}</div>
    </div>
  );
}
