import { events, record } from "#lib/diagnostics/log";
/**
 * Rough browser transcripts (docs/specs/voice-transcription.md "Web"). Nothing here loads until a
 * reader asks for a transcript: then the worker, its WASM (~0.5 MB) and once the model (17 MB,
 * cached) come from SocialHub's own origin. The audio is decoded and resampled to 16 kHz mono by
 * the browser; samples and text never leave the device.
 */
import { storedSmallModelBytes, watchSmallModels } from "../on-device-models";

export interface TranscriptWord { word: string; start: number; end: number }
export interface RoughTranscript { text: string; language?: string; words?: TranscriptWord[] }
type Reply = { id: number; type: "diagnostics"; metrics: number[] } | { id: number; type: "progress"; share: number } | ({ id: number; type: "done" } & RoughTranscript) | { id: number; type: "error"; error: string };

let worker: Worker | null = null;
let next = 1;
const waiting = new Map<number, { progress: (share: number) => void; resolve: (t: RoughTranscript) => void; reject: (e: Error) => void }>();

let unwatch: (() => void) | undefined;

function start() {
  unwatch ??= watchSmallModels(({ model, removed }) => { if (model === "whistle" && removed) resetWhistle(); });
  if (worker) return worker;
  worker = new Worker(new URL("./whistle.worker.ts", import.meta.url), { type: "module", name: "voice transcripts" });
  worker.onmessage = ({ data }: MessageEvent<Reply>) => {
    if (data.type === "diagnostics") { record(events.model, ...data.metrics); return; }
    const job = waiting.get(data.id);
    if (!job) return;
    if (data.type === "progress") return job.progress(data.share);
    waiting.delete(data.id);
    if (data.type === "done") job.resolve({ text: data.text, language: data.language, words: data.words });
    else job.reject(new Error(data.error));
  };
  worker.onerror = resetWhistle;
  return worker;
}

/** 16 kHz mono samples of an audio file, decoded by the browser (Opus, AAC, MP3, WAV …). */
export async function samples16k(blob: Blob): Promise<Float32Array> {
  const Offline = globalThis.OfflineAudioContext ?? (globalThis as unknown as { webkitOfflineAudioContext?: typeof OfflineAudioContext }).webkitOfflineAudioContext;
  if (!Offline) throw new Error("transcriber_unavailable");
  const decoded = await new Offline(1, 1, 16_000).decodeAudioData(await blob.arrayBuffer());
  if (decoded.sampleRate === 16_000 && decoded.numberOfChannels === 1) return decoded.getChannelData(0).slice();
  // Mix down and resample through a 16 kHz offline render (Safari decodes at the file's rate).
  const render = new Offline(1, Math.ceil(decoded.duration * 16_000), 16_000);
  const node = render.createBufferSource();
  node.buffer = decoded;
  node.connect(render.destination);
  node.start();
  return (await render.startRendering()).getChannelData(0).slice();
}

/** Test builds (VITE_SOCIALHUB_TEST) may set this to stand in for the WASM, which they do not build. */
declare global { interface Window { __socialhubRoughTranscript?: (language?: string) => Promise<RoughTranscript> } }

/**
 * A rough transcript of `audio`. `language`: the reader's language, a hint Whistle uses when it
 * knows it. `onProgress`: share of the one-time model download (1 once transcribing).
 */
export async function roughTranscript(audio: Blob, language?: string, onProgress: (share: number) => void = () => {}): Promise<RoughTranscript> {
  const stub = import.meta.env.VITE_SOCIALHUB_TEST ? window.__socialhubRoughTranscript : undefined;
  if (stub) { onProgress(1); return stub(language); }
  return roughTranscriptSamples(await samples16k(audio), language, onProgress);
}

/** A rough transcript of 16 kHz mono samples (a call's live audio, cut at pauses). The buffer is moved. */
export async function roughTranscriptSamples(pcm: Float32Array, language?: string, onProgress: (share: number) => void = () => {}): Promise<RoughTranscript> {
  const stub = import.meta.env.VITE_SOCIALHUB_TEST ? window.__socialhubRoughTranscript : undefined;
  if (stub) { onProgress(1); return stub(language); }
  const id = next++;
  return new Promise((resolve, reject) => {
    waiting.set(id, { progress: onProgress, resolve, reject });
    start().postMessage({ id, type: "transcribe", modelUrl: `${import.meta.env.BASE_URL}models/whistle/whistle.cact`, samples: pcm, language }, [pcm.buffer]);
  });
}

/** Whether the model is already in this browser (for optional word timings). */
export async function modelCached(): Promise<boolean> {
  return (await storedSmallModelBytes("whistle")) > 0;
}

export function resetWhistle() {
  for (const job of waiting.values()) job.reject(new Error("transcriber_failed"));
  waiting.clear();
  worker?.terminate();
  worker = null;
}
