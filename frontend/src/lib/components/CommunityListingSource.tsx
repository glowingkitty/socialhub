// A community listing's source (no creator account): the source link, the official website when
// known, and the attribution its licences ask for ("© OpenStreetMap contributors (ODbL)", …).
// docs/reports/community-spaces-europe.md, community-catalog-december-2026.md.
// Apple counterpart: apple/SocialHub/Sources/Features/Common/CommunityListingSource.swift
import type { ListingSource } from "#lib/types";
import { listingAttribution } from "#lib/listing-attribution";
import "./EventDetailParts.css";

export default function CommunityListingSource({ source, website }: { source: ListingSource; website?: string }) {
  const credit = listingAttribution(source);
  return (
    <div className="event-links" data-component="CommunityListingSource">
      <small className="event-muted">Community listing</small>
      {website ? (
        <a className="button outline" href={website} target="_blank" rel="noopener noreferrer nofollow"
          referrerPolicy="no-referrer" aria-label="Website">
          Website ↗
        </a>
      ) : null}
      <a className="button outline" href={source.url} target="_blank" rel="noopener noreferrer nofollow"
        referrerPolicy="no-referrer" aria-label={`Source ${source.name}`}>
        {source.name} ↗
      </a>
      {credit ? <small className="event-muted listing-attribution">{credit}</small> : null}
    </div>
  );
}
