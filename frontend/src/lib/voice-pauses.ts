/**
 * Shorter voice messages (docs/specs/chat-files.md "Pauses"; Marco, 14 Dec 2026): when a
 * recording is finished, this device finds where nobody speaks (voice activity detection with
 * Silero VAD in a worker, `voice-pauses.worker.ts`, robust to background noise), shortens every
 * such stretch longer than 1.5 s to 0.5 s and encodes the result again in the recording's own
 * format. The shorter file is what gets sent, so both upload and download are smaller. There is no
 * choice (Marco, 15 Dec 2026): the message carries `pausesRemoved` and the bubble says "Pauses removed".
 *
 * Audio never leaves the device. Without the model, WASM or an encoder (WebCodecs), the original
 * is sent unchanged. Apple: `VoicePauses.swift` (same Rust detector through `socialhub-apple-core`).
 */
import { waveformOf, type PreparedChatFile } from "./chat-files";
import { samples16k } from "./whistle/engine";

/** Seconds on the original recording, `[start, end)`. */
export type PauseCut = readonly [start: number, end: number];
export interface PauseAnalysis { duration: number; shortened: number; speech: PauseCut[]; cuts: PauseCut[] }
export interface ShortenedVoice {
  prepared: PreparedChatFile;
  cuts: PauseCut[];
  /** Lengths before and after, in seconds. */
  from: number;
  to: number;
}

/** Below this saving the original is kept (not worth a second encode). */
export const MINIMUM_SAVING = 1;
/** Fade at each join, so a cut never clicks. */
const FADE_SECONDS = 0.012;

/** Test builds (VITE_SOCIALHUB_TEST) may stand in for the WASM detector, which they do not build. */
declare global { interface Window { __socialhubVoicePauses?: (samples: Float32Array) => Promise<PauseAnalysis> } }

let worker: Worker | null = null;
let next = 1;
const waiting = new Map<number, { resolve: (a: PauseAnalysis) => void; reject: (e: Error) => void }>();

function start() {
  if (worker) return worker;
  worker = new Worker(new URL("./voice-pauses.worker.ts", import.meta.url), { type: "module", name: "voice pauses" });
  worker.onmessage = ({ data }: MessageEvent<{ id: number; analysis?: PauseAnalysis; error?: string }>) => {
    const job = waiting.get(data.id);
    if (!job) return;
    waiting.delete(data.id);
    if (data.analysis) job.resolve(data.analysis);
    else job.reject(new Error(data.error ?? "voice_pauses_failed"));
  };
  worker.onerror = () => {
    for (const job of waiting.values()) job.reject(new Error("voice_pauses_failed"));
    waiting.clear();
    worker?.terminate();
    worker = null;
  };
  return worker;
}

/** Where nobody speaks in 16 kHz mono `samples` (the buffer is moved to the worker). */
export async function findVoicePauses(samples: Float32Array): Promise<PauseAnalysis> {
  const stub = import.meta.env.VITE_SOCIALHUB_TEST ? window.__socialhubVoicePauses : undefined;
  if (stub) return stub(samples);
  const id = next++;
  return new Promise((resolve, reject) => {
    waiting.set(id, { resolve, reject });
    start().postMessage({ id, modelUrl: `${import.meta.env.BASE_URL}models/vad/silero_vad_16k_op15.onnx`, samples }, [samples.buffer]);
  });
}

/** Length after leaving out `cuts`. */
export function shortenedLength(duration: number, cuts: readonly PauseCut[]) {
  return cuts.reduce((left, [start, end]) => left - (end - start), duration);
}

/** A time on the original recording → the same moment in the shortened one (a cut collapses to its start). */
export function shortenedTime(time: number, cuts: readonly PauseCut[]) {
  let out = time;
  for (const [start, end] of cuts) {
    if (time <= start) break;
    out -= Math.min(time, end) - start;
  }
  return out;
}

/** Each channel without `cuts` (seconds), with a short fade out and in at every join. */
export function cutChannels(channels: readonly Float32Array[], rate: number, cuts: readonly PauseCut[]): Float32Array[] {
  const keep: [number, number][] = [];
  let at = 0;
  const size = channels[0]?.length ?? 0;
  for (const [start, end] of cuts) {
    const s = Math.max(at, Math.round(start * rate)), e = Math.min(size, Math.round(end * rate));
    if (s > at) keep.push([at, s]);
    at = Math.max(at, e);
  }
  if (at < size) keep.push([at, size]);
  const length = keep.reduce((sum, [s, e]) => sum + e - s, 0);
  const fade = Math.max(1, Math.round(FADE_SECONDS * rate));
  return channels.map((samples) => {
    const out = new Float32Array(length);
    let offset = 0;
    keep.forEach(([s, e], i) => {
      out.set(samples.subarray(s, e), offset);
      const n = Math.min(fade, Math.floor((e - s) / 2));
      for (let j = 0; j < n; j++) {
        const gain = j / n;
        if (i > 0) out[offset + j] *= gain;
        if (i < keep.length - 1) out[offset + (e - s) - 1 - j] *= gain;
      }
      offset += e - s;
    });
    return out;
  });
}

/** Encodes PCM in the recording's own container and codec (AAC in MP4 or Opus in WebM). */
async function encode(channels: Float32Array[], rate: number, type: string): Promise<Blob | null> {
  const mb = await import("mediabunny").catch(() => null);
  if (!mb) return null;
  const mp4 = type.includes("mp4");
  const codec = mp4 ? "aac" : "opus";
  if (!await mb.canEncodeAudio(codec, { numberOfChannels: channels.length, sampleRate: rate, bitrate: 48_000 }).catch(() => false)) return null;
  const target = new mb.BufferTarget();
  const output = new mb.Output({ format: mp4 ? new mb.Mp4OutputFormat() : new mb.WebMOutputFormat(), target });
  const source = new mb.AudioSampleSource({ codec, bitrate: 48_000 });
  output.addAudioTrack(source);
  await output.start();
  const frames = channels[0].length;
  const block = rate; // one second at a time
  for (let at = 0; at < frames; at += block) {
    const n = Math.min(block, frames - at);
    const planar = new Float32Array(n * channels.length);
    channels.forEach((samples, c) => planar.set(samples.subarray(at, at + n), c * n));
    const sample = new mb.AudioSample({ data: planar, format: "f32-planar", numberOfChannels: channels.length, sampleRate: rate, timestamp: at / rate });
    await source.add(sample);
    sample.close();
  }
  await output.finalize();
  return target.buffer ? new Blob([target.buffer], { type: mp4 ? "audio/mp4" : "audio/webm" }) : null;
}

/**
 * The recording with long pauses shortened, or null when there is nothing worth cutting (no
 * speech found, every pause short) or this browser cannot do it. Never throws.
 */
export async function shortenVoice(original: PreparedChatFile): Promise<ShortenedVoice | null> {
  try {
    const bytes = await original.file.arrayBuffer();
    const analysis = await findVoicePauses(await samples16k(new Blob([bytes], { type: original.mime })));
    const cuts = analysis.cuts.filter(([s, e]) => e > s);
    const from = original.duration ?? analysis.duration;
    if (from - shortenedLength(from, cuts) < MINIMUM_SAVING) return null;
    const decoded = await new OfflineAudioContext(1, 1, 48_000).decodeAudioData(bytes);
    const channels = cutChannels(Array.from({ length: decoded.numberOfChannels }, (_, c) => decoded.getChannelData(c)), decoded.sampleRate, cuts);
    const file = await encode(channels, decoded.sampleRate, original.mime);
    if (!file) throw new Error("voice_pauses_no_encoder");
    const to = channels[0].length / decoded.sampleRate;
    return {
      prepared: { ...original, id: crypto.randomUUID(), file, mime: file.type, size: file.size, duration: to, pausesRemoved: true,
        waveform: waveformOf(channels[0]), filename: original.filename.replace(/\.\w+$/u, file.type === "audio/mp4" ? ".m4a" : ".webm") },
      cuts, from, to,
    };
  } catch (error) {
    if (import.meta.env.DEV) console.warn("voice pauses: sending the original", error);
    return null;
  }
}
