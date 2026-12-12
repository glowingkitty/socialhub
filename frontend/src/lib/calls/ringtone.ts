/**
 * Call tones made in code with Web Audio (no audio files, no copyrighted tones;
 * docs/reports/media-inventory.md, docs/specs/calls.md "Call sounds"; Marco, 12 Dec 2026):
 * - `ringback` while your outgoing call rings: the familiar European ringing tone, 425 Hz,
 *   1 s on and 4 s off, from the moment you call until it is answered, declined, fails or the
 *   45-second ring time runs out;
 * - `ring` for an incoming call while the page is open (two short chords, repeated);
 * - `connectTone` when the call connects: a soft rising two-note chime;
 * - `endTone(reason)`: busy is three short 425 Hz pulses (0.5 s on, 0.5 s off), declined and
 *   failed are three short falling notes, anything else a short falling pair.
 * Browsers play sound only after the person has interacted with the page: an outgoing call
 * starts from a tap, so `unlockCallAudio()` runs in that tap. Until then an incoming call shows
 * its sheet and the notification without sound. Apple counterpart: SocialHubKit `CallTones` and
 * the app's CallTonePlayer (through the call's audio session).
 */
import type { CallEnd } from "./state";

let context: AudioContext | null = null;
let timer: ReturnType<typeof setInterval> | undefined;
let playing: "ring" | "ringback" | null = null;

/** Volumes: the ringback is the loudest sound of a call setup, but stays below speech level. */
const RINGBACK_VOLUME = 0.12;
const SIGNAL_VOLUME = 0.1;

function audio(): AudioContext | null {
  try {
    context ??= new AudioContext();
    if (context.state === "suspended") void context.resume().catch(() => {});
    return context;
  } catch {
    return null;
  }
}
/** Run in the tap that starts a call (autoplay rules): the tones can play from then on. */
export function unlockCallAudio() {
  audio();
}
function tone(frequencies: number[], start: number, length: number, volume: number) {
  const ctx = audio();
  if (!ctx) return;
  const gain = ctx.createGain();
  gain.gain.setValueAtTime(0, ctx.currentTime + start);
  gain.gain.linearRampToValueAtTime(volume, ctx.currentTime + start + 0.02);
  gain.gain.setValueAtTime(volume, ctx.currentTime + start + length - 0.05);
  gain.gain.linearRampToValueAtTime(0, ctx.currentTime + start + length);
  gain.connect(ctx.destination);
  for (const f of frequencies) {
    const osc = ctx.createOscillator();
    osc.type = "sine";
    osc.frequency.value = f;
    osc.connect(gain);
    osc.start(ctx.currentTime + start);
    osc.stop(ctx.currentTime + start + length);
  }
}
function pattern(kind: "ring" | "ringback") {
  if (kind === "ring") {
    tone([659, 880], 0, 0.35, 0.18);
    tone([659, 988], 0.45, 0.35, 0.18);
  } else {
    tone([425], 0, 1, RINGBACK_VOLUME);
  }
}
export function startTone(kind: "ring" | "ringback") {
  if (playing === kind) return;
  stopTone();
  playing = kind;
  pattern(kind);
  timer = setInterval(() => pattern(kind), kind === "ring" ? 2200 : 5000);
}
export function stopTone() {
  playing = null;
  if (timer) clearInterval(timer);
  timer = undefined;
}
/** The call connected: a soft rising chime. */
export function connectTone() {
  stopTone();
  tone([660], 0, 0.12, SIGNAL_VOLUME * 0.8);
  tone([880], 0.13, 0.18, SIGNAL_VOLUME * 0.8);
}
/** The sound for how a call ended (busy, declined or failed have their own). */
export function endTone(reason?: CallEnd | null) {
  stopTone();
  if (reason === "busy") {
    for (let i = 0; i < 3; i++) tone([425], i, 0.5, SIGNAL_VOLUME);
  } else if (reason === "declined" || reason === "failed") {
    tone([660], 0, 0.16, SIGNAL_VOLUME);
    tone([550], 0.19, 0.16, SIGNAL_VOLUME);
    tone([440], 0.38, 0.3, SIGNAL_VOLUME);
  } else {
    tone([480], 0, 0.15, 0.08);
    tone([380], 0.18, 0.2, 0.08);
  }
}
