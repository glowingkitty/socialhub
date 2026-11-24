import type { EventItem, SpaceItem } from "./types";
import { locationText } from "./post-location";
import type { Post } from "./types";

export function foldSearch(text: string) {
  // Preserve variation selectors and emoji components while folding Latin accents.
  return text.toLowerCase().replaceAll("ς", "σ").replace(/\p{Script=Latin}\p{Mark}*/gu,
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
    host);
}

