import { expect, test } from "@playwright/test";
import { compactVoiceTime, cutsCoverSpeech, detectSilence, originalVoiceTime } from "../../src/lib/voice-silence";

test("keeps brief gaps and quiet voices while removing long room-tone pauses", () => {
  const rate = 8000;
  const pcm = Float32Array.from({ length: 10 * rate }, (_, i) => {
    const time = i / rate;
    const speech = time < 1 || (time >= 7 && time < 8) || time >= 9.5;
    return (speech ? 0.006 : 0.0007) * Math.sin(i * 0.23) + 0.004;
  });
  const cuts = detectSilence([pcm], rate);
  expect(cuts).toEqual([[1.25, 6.75]]);
  expect(compactVoiceTime(10, cuts)).toBe(4.5);
  expect(originalVoiceTime(1.24, cuts)).toBe(1.24);
  expect(originalVoiceTime(1.25, cuts)).toBe(6.75);
  expect(originalVoiceTime(compactVoiceTime(7.5, cuts), cuts)).toBe(7.5);
});

test("keeps 500 ms of entirely quiet audio and handles multiple cuts", () => {
  expect(detectSilence([new Float32Array(24_000)], 8000)).toEqual([[0.25, 2.75]]);
  expect(detectSilence([new Float32Array(12_000)], 8000)).toEqual([]);
  const cuts = [[1, 7], [9, 20]] as const;
  expect(originalVoiceTime(3, cuts)).toBe(20);
  expect(compactVoiceTime(9.5, cuts)).toBe(3);
});

test('pauses that hold transcribed words are not skipped (quiet speaker audio)', () => {
  // A 3-minute recording of quiet call audio: the level check calls almost all of it a pause.
  const cuts: [number, number][] = [[0.75, 179.25]];
  expect(cutsCoverSpeech(cuts, 180, undefined, 400)).toBe(true);
  // Real pauses in a spoken message: the compact length still fits the words.
  expect(cutsCoverSpeech([[3.25, 9.75]], 20, undefined, 30)).toBe(false);
  // With word timings: a cut over a word counts, cuts between words do not.
  const words = [{ start: 0.2, end: 1.1 }, { start: 10.1, end: 10.9 }];
  expect(cutsCoverSpeech([[1.5, 9.7]], 12, words, 2)).toBe(false);
  expect(cutsCoverSpeech([[1.5, 10.6]], 12, words, 2)).toBe(true);
  expect(cutsCoverSpeech([], 12, words, 2)).toBe(false);
});
