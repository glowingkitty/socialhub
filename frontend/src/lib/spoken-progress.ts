/** The end of the last word whose audio has finished, including during a gap. */
export function spokenWordCount(words: readonly { end: number }[], time: number) {
  const next = words.findIndex(({ end }) => end > time);
  return next < 0 ? words.length : next;
}

/** The synthesis model returns audio without word timings. Distribute each clip over its words. */
export function estimatedSpokenOffset(wordEnds: readonly number[], time: number, duration: number) {
  if (!(duration > 0) || !Number.isFinite(duration)) return 0;
  const count = Math.floor(Math.max(0, Math.min(1, time / duration)) * wordEnds.length);
  return wordEnds[count - 1] ?? 0;
}
