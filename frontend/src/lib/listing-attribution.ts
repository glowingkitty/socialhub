// The attribution line of a community listing from open directories
// (docs/reports/community-spaces-europe.md): OpenStreetMap data needs "© OpenStreetMap
// contributors" with its licence (ODbL); other sources are named with their licence. Facts the
// operator published themselves need no extra line (the source link is shown).
// Apple counterpart: apple/SocialHubKit/Sources/SocialHubKit/ListingAttribution.swift
import type { ListingSource } from "#lib/types";
import { t } from "#lib/i18n";

const LICENCE_NAMES: Record<string, string> = { "ODbL-1.0": "ODbL", "CC0-1.0": "CC0" };

export function listingAttribution(source: ListingSource): string {
  const all = source.sources?.length ? source.sources : source.licence ? [{ name: source.name, url: source.url, licence: source.licence }] : [];
  const parts: string[] = [];
  for (const entry of all) {
    if (entry.licence === "operator-published facts") continue;
    const licence = LICENCE_NAMES[entry.licence] ?? entry.licence;
    const text = /openstreetmap/i.test(entry.name) ? `© OpenStreetMap contributors (${licence})` : `${entry.name} (${licence})`; // i18n-ignore: licence attribution stays as required
    if (!parts.includes(text)) parts.push(text);
  }
  return parts.length ? t("places.listingData", { sources: parts.join(", ") }) : "";
}
