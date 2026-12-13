import { useMemo } from "react";
import "./SpokenProgress.css";

const segmenter = new Intl.Segmenter(undefined, { granularity: "word" });

/** Keep each span mounted as its color changes, including when a link wraps the text. */
export default function SpokenText({ text, through }: { text: string; through?: number }) {
  const segments = useMemo(() => Array.from(segmenter.segment(text)), [text]);
  return segments.map(({ segment, index }) => (
    <span key={index} data-spoken-word="" data-spoken={(through !== undefined && index + segment.length <= through) || undefined}>
      {segment}
    </span>
  ));
}
