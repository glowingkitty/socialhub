// A community listing's source (no creator account): the source link, the official website when
// known, and the attribution its licences ask for ("© OpenStreetMap contributors (ODbL)", …).
// docs/reports/community-spaces-europe.md, community-catalog-december-2026.md.
// Apple counterpart: apple/SocialHub/Sources/Features/Common/CommunityListingSource.swift
import type { ListingSource } from "#lib/types";
import { listingAttribution } from "#lib/listing-attribution";
import { t } from "#lib/i18n";
import ActionIcon from "./ActionIcon";
import "./EventDetailParts.css";

export default function CommunityListingSource({ source, website, kind = "event" }: { source: ListingSource; website?: string; kind?: "event" | "space" }) {
  const credit = listingAttribution(source);
  if (kind === "event") {
    // One clear action: the event's own page (or the listing it came from), with the data credit below.
    return (
      <div className="event-links" data-component="CommunityListingSource">
        <a className="button outline event-open-website" href={website || source.url} target="_blank" rel="noopener noreferrer nofollow"
          referrerPolicy="no-referrer" aria-label={t("events.openWebsiteFor", { name: source.name })}>
          <ActionIcon name="external" size={16} /> {t("events.openWebsite")}
        </a>
        {credit ? <small className="event-muted listing-attribution">{credit}</small> : null}
      </div>
    );
  }
  return (
    <div className="event-links" data-component="CommunityListingSource">
      <small className="event-muted">{t(kind === "space" ? "places.spaceListing" : "places.communityListing")}</small>
      {website ? (
        <a className="button outline" href={website} target="_blank" rel="noopener noreferrer nofollow"
          referrerPolicy="no-referrer" aria-label={t("places.website")}>
          {t("places.website")} ↗
        </a>
      ) : null}
      <a className="button outline" href={source.url} target="_blank" rel="noopener noreferrer nofollow"
        referrerPolicy="no-referrer" aria-label={t("places.sourceName", { name: source.name })}>
        {source.name} ↗
      </a>
      {credit ? <small className="event-muted listing-attribution">{credit}</small> : null}
    </div>
  );
}
