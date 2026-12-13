import { getVoiceSilenceMap, putVoiceSilenceMap } from "./media-store";
import type { VoiceSlot } from "./voice-playback";
import type { SilenceCut } from "./voice-silence";

export interface PreparedVoice {
  cuts: SilenceCut[];
  originalDuration: number;
  bars?: number[];
  wav?: ArrayBuffer;
}

/** The browser's decoder is Window-only. PCM analysis and rendering run in a worker. */
export async function prepareVoiceSilence(url: string, slot: VoiceSlot, keep: boolean, signal: AbortSignal): Promise<PreparedVoice> {
  const bytes = await fetch(url, { signal }).then((response) => response.arrayBuffer());
  const digest = keep && globalThis.crypto?.subtle
    ? Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", bytes)), (byte) => byte.toString(16).padStart(2, "0")).join("") : undefined;
  const cached = digest ? await getVoiceSilenceMap(slot, digest) : undefined;
  const decoded = await new OfflineAudioContext(1, 1, 48_000).decodeAudioData(bytes);
  signal.throwIfAborted();
  const channels = Array.from({ length: decoded.numberOfChannels }, (_, i) => decoded.getChannelData(i).slice());
  const prepared = await new Promise<PreparedVoice>((resolve, reject) => {
    const worker = new Worker(new URL("./voice-silence.worker.ts", import.meta.url), { type: "module" });
    const dispose = () => {
      worker.terminate();
      signal.removeEventListener("abort", cancel);
    };
    const cancel = () => { dispose(); reject(signal.reason); };
    signal.addEventListener("abort", cancel, { once: true });
    worker.onmessage = ({ data }: MessageEvent<PreparedVoice>) => { dispose(); resolve(data); };
    worker.onerror = (error) => { dispose(); reject(error); };
    worker.postMessage({ channels, rate: decoded.sampleRate, cached }, channels.map(({ buffer }) => buffer));
  });
  signal.throwIfAborted();
  if (digest && !cached) void putVoiceSilenceMap(slot, digest, prepared.cuts);
  return prepared;
}
