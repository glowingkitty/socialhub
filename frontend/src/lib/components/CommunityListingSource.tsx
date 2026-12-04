import type { ListingSource } from "#lib/types";
import "./EventDetailParts.css";

export default function CommunityListingSource({ source }: { source: ListingSource }) {
  return (
    <div className="event-links" data-component="CommunityListingSource">
      <small className="event-muted">Community listing</small>
      <a className="button outline" href={source.url} target="_blank" rel="noopener noreferrer nofollow"
        referrerPolicy="no-referrer" aria-label={`Source ${source.name}`}>
        {source.name} ↗
      </a>
    </div>
  );
}
