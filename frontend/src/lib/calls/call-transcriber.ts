/**
 * The transcribing device's side of call transcription (docs/specs/voice-transcription.md "D. Calls"
 * and "Which device transcribes"), shared by one-to-one (engine.ts) and group calls (group.ts).
 *
 * - `browserCap`: what this browser can do. A browser on a computer transcribes roughly (Whistle,
 *   level 1); phones and tablets can't keep up with several live streams (level 0).
 * - `BrowserCallTranscriber`: hears every source (its own microphone and each participant's
 *   decoded audio stream, one per person), cuts each at pauses and transcribes the pieces one at a
 *   time in the Whistle worker. The speaker of a line is its stream, never a guess from the voice.
 * - `CallTranscriptRun`: this device's sections. It starts and stops the transcriber as the
 *   election and consent say (`transcribing`), keeps what was heard when it hands over, and gives
 *   the sections to post when the section or the call ends. Audio and text stay on this device
 *   until the end-to-end encrypted transcript message is sent.
 */
import { roughTranscriptSamples } from "#lib/whistle/engine";
import { language } from "#lib/i18n";
import type { CallTranscriptLine, CallTranscriptSection } from "#lib/types";
import { transcribing, type Transcribe, type TranscribeCap } from "./transcribe";

/** A piece of speech: who (account id, by stream), what, and when (seconds into the section). */
export interface HeardSegment { speaker: string; text: string; start: number; end: number }

/** Lines per speaker, joined while the same speaker goes on with pauses of at most 1.6 s. */
export const LINE_PAUSE = 1.6;
export function transcriptLines(segments: HeardSegment[]): CallTranscriptLine[] {
  const lines: CallTranscriptLine[] = [];
  let last: { speaker: string; end: number } | null = null;
  const sorted = segments.map((s, i) => ({ s, i })).sort((a, b) => a.s.start - b.s.start || a.i - b.i).map(({ s }) => s);
  for (const segment of sorted) {
    const word = segment.text.trim();
    if (!word) continue;
    const previous = lines[lines.length - 1];
    if (last && previous && last.speaker === segment.speaker && segment.start - last.end <= LINE_PAUSE && previous.text.length <= 1900) {
      previous.text += ` ${word}`;
    } else {
      lines.push({ speaker: segment.speaker, at: Math.max(0, Math.floor(segment.start)), text: word });
    }
    last = { speaker: segment.speaker, end: segment.end };
  }
  return lines;
}

/** Test builds may force this browser's capability (`window.__socialhubTranscribeCap`). */
declare global { interface Window { __socialhubTranscribeCap?: TranscribeCap } }

/** What this browser can do for call transcription (level 1 on a computer, else 0) and its power. */
export async function browserCap(): Promise<TranscribeCap> {
  if (import.meta.env.VITE_SOCIALHUB_TEST && window.__socialhubTranscribeCap) return window.__socialhubTranscribeCap;
  const touch = typeof matchMedia === "function" && matchMedia("(pointer: coarse)").matches;
  const mobile = /Android|iPhone|iPad|iPod|Mobile/i.test(navigator.userAgent) || (touch && navigator.maxTouchPoints > 1);
  const capable = !mobile && typeof WebAssembly === "object" && typeof AudioContext === "function" && typeof Worker === "function";
  let power = 1;
  try {
    const battery = await (navigator as Navigator & { getBattery?: () => Promise<{ charging: boolean; level: number }> }).getBattery?.();
    if (battery) power = battery.charging ? 2 : battery.level < 0.2 ? 0 : 1;
  } catch { /* no battery information: on battery */ }
  return { level: capable ? 1 : 0, power };
}

interface Source { speaker: string; stream: MediaStream; muted?: () => boolean }
interface Tap { speaker: string; node: AudioNode; proc: ScriptProcessorNode; buffer: Float32Array[]; length: number; quiet: number; voiced: boolean; startedAt: number; muted?: () => boolean }

const RATE = 16_000;
const MIN_SECONDS = 1.2;
const MAX_SECONDS = 14;
const QUIET_SECONDS = 0.5;
const VOICE_RMS = 0.012;

/** Rough live transcription of several streams in this browser (Whistle). */
export class BrowserCallTranscriber {
  private context: AudioContext | null = null;
  private taps = new Map<string, Tap>();
  private queue: Promise<void> = Promise.resolve();
  private heard: HeardSegment[] = [];
  private zero = 0;
  failed = false;

  /** Starts hearing `sources`; times are seconds from now. */
  async start(sources: Source[]): Promise<boolean> {
    try {
      this.context = new AudioContext({ sampleRate: RATE });
      await this.context.resume().catch(() => {});
      this.zero = this.context.currentTime;
      for (const source of sources) this.add(source);
      return true;
    } catch {
      this.failed = true;
      return false;
    }
  }
  /** A participant's stream arrived (or changed): hear it too. */
  add(source: Source) {
    const context = this.context;
    if (!context || !source.stream.getAudioTracks().length) return;
    this.remove(source.speaker);
    const node = context.createMediaStreamSource(source.stream);
    const proc = context.createScriptProcessor(4096, 1, 1);
    const tap: Tap = { speaker: source.speaker, node, proc, buffer: [], length: 0, quiet: 0, voiced: false, startedAt: 0, muted: source.muted };
    proc.onaudioprocess = (event) => this.hear(tap, event.inputBuffer.getChannelData(0), event.playbackTime);
    node.connect(proc);
    // A script processor only runs while connected; its output is silent.
    proc.connect(context.destination);
    this.taps.set(source.speaker, tap);
  }
  remove(speaker: string) {
    const tap = this.taps.get(speaker);
    if (!tap) return;
    this.flush(tap);
    tap.proc.onaudioprocess = null;
    tap.node.disconnect();
    tap.proc.disconnect();
    this.taps.delete(speaker);
  }
  private hear(tap: Tap, samples: Float32Array, at: number) {
    if (tap.muted?.()) { this.flush(tap); return; }
    let sum = 0;
    for (const v of samples) sum += v * v;
    const loud = Math.sqrt(sum / samples.length) >= VOICE_RMS;
    if (!tap.length) tap.startedAt = at - this.zero;
    tap.buffer.push(samples.slice());
    tap.length += samples.length;
    tap.voiced ||= loud;
    tap.quiet = loud ? 0 : tap.quiet + samples.length;
    const seconds = tap.length / RATE;
    if (seconds >= MAX_SECONDS || (seconds >= MIN_SECONDS && tap.quiet >= QUIET_SECONDS * RATE)) this.flush(tap);
    else if (!tap.voiced && seconds >= QUIET_SECONDS * 2) { tap.buffer = []; tap.length = 0; tap.quiet = 0; }
  }
  /** Sends what a stream collected since its last pause to the transcriber (speech only). */
  private flush(tap: Tap) {
    if (!tap.length) return;
    const voiced = tap.voiced, start = tap.startedAt, length = tap.length;
    const pcm = new Float32Array(length);
    let offset = 0;
    for (const part of tap.buffer) { pcm.set(part, offset); offset += part.length; }
    tap.buffer = []; tap.length = 0; tap.quiet = 0; tap.voiced = false;
    if (!voiced) return;
    const speaker = tap.speaker;
    this.queue = this.queue.then(async () => {
      try {
        const result = await roughTranscriptSamples(pcm, language());
        const words = result.words?.length ? result.words : [{ word: result.text, start: 0, end: length / RATE }];
        for (const w of words) if (w.word.trim()) this.heard.push({ speaker, text: w.word, start: start + w.start, end: start + w.end });
      } catch {
        this.failed = true;
      }
    });
  }
  /** Stops hearing; what was heard so far (seconds from `start`). */
  async stop(): Promise<HeardSegment[]> {
    for (const speaker of [...this.taps.keys()]) this.remove(speaker);
    await this.queue;
    await this.context?.close().catch(() => {});
    this.context = null;
    const heard = this.heard;
    this.heard = [];
    return heard;
  }
}

/** A call transcriber: the browser's, or a stand-in in tests and the demo. */
export interface CallTranscriberLike {
  start(sources: Source[]): Promise<boolean>;
  add(source: Source): void;
  remove(speaker: string): void;
  stop(): Promise<HeardSegment[]>;
  failed: boolean;
}

/** Test builds (VITE_SOCIALHUB_TEST) hear a scripted line per source instead of audio. */
class ScriptedTranscriber implements CallTranscriberLike {
  failed = false;
  private sources: Source[] = [];
  private started = 0;
  async start(sources: Source[]) { this.sources = [...sources]; this.started = performance.now(); return true; }
  add(source: Source) { if (!this.sources.some((s) => s.speaker === source.speaker)) this.sources.push(source); }
  remove(speaker: string) { this.sources = this.sources.filter((s) => s.speaker !== speaker); }
  async stop() {
    const seconds = (performance.now() - this.started) / 1000;
    return this.sources.map((s, i) => ({ speaker: s.speaker, text: `line ${i + 1}`, start: Math.min(i, seconds), end: Math.min(i + 0.8, seconds) }));
  }
}
export function makeTranscriber(): CallTranscriberLike {
  return import.meta.env.VITE_SOCIALHUB_TEST ? new ScriptedTranscriber() : new BrowserCallTranscriber();
}

/**
 * This device's part of a call's transcript. Feed it every consent/election step (`update`); it
 * starts and stops the transcriber, keeps sections, and `finish` gives them for the chat message.
 */
export class CallTranscriptRun {
  private transcriber: CallTranscriberLike | null = null;
  private sectionStart: number | null = null;
  private resumedAt = 0;
  private heard: HeardSegment[] = [];
  private sections: CallTranscriptSection[] = [];
  private busy: Promise<void> = Promise.resolve();

  constructor(private me: string, private sources: () => Source[], private onFail: () => void) {}

  /** The call's transcription state changed (`ended`: a section that ended with this step). */
  update(after: Transcribe, ended: string | null) {
    this.busy = this.busy.then(() => this.apply(after, ended));
    return this.busy;
  }
  private async apply(after: Transcribe, ended: string | null) {
    const shouldRun = transcribing(after, this.me);
    if (shouldRun && !this.transcriber) {
      if (this.sectionStart === null) { this.sectionStart = Date.now(); this.heard = []; }
      this.resumedAt = (Date.now() - this.sectionStart) / 1000;
      const transcriber = makeTranscriber();
      this.transcriber = transcriber;
      if (!(await transcriber.start(this.sources()))) { this.transcriber = null; this.onFail(); }
    } else if (!shouldRun && this.transcriber) {
      await this.pause();
    }
    if (ended && this.sectionStart !== null) await this.endSection();
  }
  /** A participant's audio arrived or went while transcribing. */
  source(source: Source | { speaker: string; stream: null }) {
    if (!this.transcriber) return;
    if (source.stream) this.transcriber.add(source as Source);
    else this.transcriber.remove(source.speaker);
  }
  get running() { return !!this.transcriber; }
  private async pause() {
    const transcriber = this.transcriber;
    if (!transcriber) return;
    this.transcriber = null;
    const offset = this.resumedAt;
    this.heard.push(...(await transcriber.stop()).map((h) => ({ ...h, start: h.start + offset, end: h.end + offset })));
    if (transcriber.failed) this.onFail();
  }
  private async endSection() {
    await this.pause();
    if (this.sectionStart === null) return;
    this.sections.push({ startedAt: this.sectionStart, seconds: Math.round((Date.now() - this.sectionStart) / 1000), lines: transcriptLines(this.heard) });
    this.sectionStart = null;
    this.heard = [];
  }
  /** The call ended on this device: every section it transcribed (empty when it transcribed none). */
  async finish(): Promise<CallTranscriptSection[]> {
    await this.busy;
    await this.endSection();
    const sections = this.sections;
    this.sections = [];
    return sections;
  }
}

/** The sections as `call_transcript_record` sends them (speakers are account ids already). */
export function wireSections(sections: CallTranscriptSection[]) {
  return sections.map((s) => ({ started_at: Math.round(s.startedAt), seconds: s.seconds, lines: s.lines.map((l) => ({ speaker: l.speaker, at: l.at, text: l.text })) }));
}
