import { interestLabel } from "./interests";
import type { EventItem, Post, SpaceItem } from "./types";
import { locationText } from "./post-location";

export function foldSearch(text: string) {
  // Fold accents on letters while keeping emoji variation selectors and joiners.
  return text.toLowerCase().replaceAll("ß", "ss").replaceAll("ς", "σ").replace(/\p{Letter}\p{Mark}*/gu,
    (letter) => letter.normalize("NFD").replace(/\p{Diacritic}/gu, "")).normalize("NFC");
}

export function matchesSearch(query: string, ...fields: (string | undefined)[]) {
  const needle = foldSearch(query.trim());
  return !needle || fields.some((field) => field && foldSearch(field).includes(needle));
}

export function matchesPost(query: string, post: Post, author: string) {
  return matchesSearch(query, post.text, author, post.location ? locationText(post.location) : undefined);
}

export function matchesGathering(query: string, item: EventItem | SpaceItem, host?: string) {
  return matchesSearch(query, item.title, item.description, item.address, item.category,
    "venue" in item ? item.venue : item.city, item.host,
    host, item.listingSource?.name, (item.interests ?? []).map(interestLabel).join(" "));
}

