import { Fragment } from "react";
import { foldSearch } from "./search-text";

const graphemes = new Intl.Segmenter(undefined, { granularity: "grapheme" });

export function Highlight({ text, query }: { text: string; query?: string }) {
  const needle = foldSearch(query?.trim() ?? "");
  if (!needle) return text;

  // Search in the folded text, then mark whole original graphemes. React escapes
  // all text, including strings supplied by the user or imported contacts.
  const segments = Array.from(graphemes.segment(text), ({ segment }) => segment);
  const offsets = [0];
  let folded = "";
  for (const segment of segments) {
    folded += foldSearch(segment);
    offsets.push(folded.length);
  }
  const parts = [];
  let previous = 0;
  for (let start = folded.indexOf(needle); start !== -1;) {
    let first = previous;
    while (offsets[first + 1] <= start) first++;
    let last = first + 1;
    while (offsets[last] < start + needle.length) last++;
    parts.push(
      <Fragment key={first}>
        {segments.slice(previous, first).join("")}
        <mark className="search-match">{segments.slice(first, last).join("")}</mark>
      </Fragment>,
    );
    previous = last;
    start = folded.indexOf(needle, offsets[last]);
  }
  return parts.length ? <>{parts}{segments.slice(previous).join("")}</> : text;
}
