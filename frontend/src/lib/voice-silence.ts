/** Times are measured on the original recording, in seconds. */
export type SilenceCut = readonly [start: number, end: number];
export const MINIMUM_PAUSE = 1.5;
export const RETAINED_PAUSE = 0.5;
const WINDOW_SECONDS = 0.02;

export function detectSilence(channels: Float32Array[], rate: number): SilenceCut[] {
  const size = channels[0].length;
  const frame = Math.max(1, Math.round(WINDOW_SECONDS * rate));
  const levels = new Float32Array(Math.ceil(size / frame));
  const peaks = new Float32Array(levels.length);
  for (let i = 0; i < levels.length; i++) {
    const start = i * frame;
    const end = Math.min(start + frame, size);
    for (const samples of channels) {
      let sum = 0, squares = 0, low = 1, high = -1;
      for (let j = start; j < end; j++) {
        const sample = samples[j];
        sum += sample;
        squares += sample * sample;
        low = Math.min(low, sample);
        high = Math.max(high, sample);
      }
      const mean = sum / (end - start);
      levels[i] = Math.max(levels[i], Math.sqrt(Math.max(0, squares / (end - start) - mean * mean)));
      peaks[i] = Math.max(peaks[i], (high - low) / 2);
    }
  }

  // A low percentile tracks ordinary room noise. The low ceiling keeps quiet speech,
  // breaths and consonant transients out of cuts, even next to very loud speech.
  const sorted = levels.slice().sort();
  const floor = Math.max(0.0006, Math.min(0.004, (sorted[Math.floor(sorted.length * 0.2)] ?? 0) * 2.7));
  const cuts: SilenceCut[] = [];
  let quietSince = 0;
  for (let i = 0; i <= levels.length; i++) {
    if (i < levels.length && levels[i] <= floor && peaks[i] <= floor * 5) continue;
    const end = Math.min(i * frame, size);
    if ((end - quietSince) / rate > MINIMUM_PAUSE) {
      const margin = Math.round(RETAINED_PAUSE * rate / 2);
      cuts.push([(quietSince + margin) / rate, (end - margin) / rate]);
    }
    quietSince = end + frame;
  }
  return cuts;
}

/** Maps the collapsed boundary to the audio immediately after the cut. */
export function originalVoiceTime(time: number, cuts: readonly SilenceCut[]): number {
  for (const [start, end] of cuts) {
    if (time < start) break;
    time += end - start;
  }
  return time;
}

export function compactVoiceTime(original: number, cuts: readonly SilenceCut[]): number {
  let time = original;
  for (const [start, end] of cuts) {
    if (original <= start) break;
    time -= Math.min(original, end) - start;
  }
  return time;
}

/** Below this many seconds per transcribed word the "pauses" must hold speech (people say at most ~4 words a second). */
export const SECONDS_PER_WORD = 0.25;

/**
 * Whether the detected pauses would cut speech the transcript heard: sound too quiet for the level
 * check (a call or read-aloud from the device's own speaker) is still words. With word timings, any
 * cut overlapping a word by more than 0.1 s; without them, a compact length too short for the words.
 * Then the message plays without skipping pauses and shows its real length (Marco, 14 Dec 2026).
 */
export function cutsCoverSpeech(cuts: readonly SilenceCut[], duration: number, words: readonly { start: number; end: number }[] | undefined, wordCount: number): boolean {
  if (!cuts.length || wordCount <= 0) return false;
  if (words?.length) {
    return cuts.some(([start, end]) => words.some((word) => Math.min(end, word.end) - Math.max(start, word.start) > 0.1));
  }
  return compactVoiceTime(duration, cuts) < wordCount * SECONDS_PER_WORD;
}
