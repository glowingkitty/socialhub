// In Unicode mode the character class matches only unpaired UTF-16 surrogates.
export function wellFormed(value: string): string {
  return value.replace(/[\uD800-\uDFFF]/gu, "\uFFFD");
}

const segmenter = typeof Intl.Segmenter === "function" ? new Intl.Segmenter(undefined, { granularity: "grapheme" }) : undefined;

export function firstGraphemes(value: string, count: number): string[] {
  const text = wellFormed(value);
  const segments = segmenter?.segment(text);
  const result: string[] = [];
  for (const unit of segments ?? text) {
    if (result.length === count) break;
    result.push(typeof unit === "string" ? unit : unit.segment);
  }
  return result;
}
