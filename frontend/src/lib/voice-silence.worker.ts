import { detectSilence, type SilenceCut } from "./voice-silence";

function compact(channels: Float32Array[], rate: number, cuts: SilenceCut[]) {
  const length = channels[0].length;
  const jumps = cuts.map(([start, end]) => [Math.round(start * rate), Math.round(end * rate)] as const);
  const frames = jumps.reduce((size, [start, end]) => size - (end - start), length);
  const wav = new ArrayBuffer(44 + 2 * frames * channels.length);
  const data = new DataView(wav);
  const text = (offset: number, value: string) => {
    for (let i = 0; i < value.length; i++) data.setUint8(offset + i, value.charCodeAt(i));
  };
  text(0, "RIFF");
  data.setUint32(4, wav.byteLength - 8, true);
  text(8, "WAVEfmt ");
  data.setUint32(16, 16, true);
  data.setUint16(20, 1, true);
  data.setUint16(22, channels.length, true);
  data.setUint32(24, rate, true);
  data.setUint32(28, rate * 2 * channels.length, true);
  data.setUint16(32, 2 * channels.length, true);
  data.setUint16(34, 16, true);
  text(36, "data");
  data.setUint32(40, wav.byteLength - 44, true);

  const peaks = new Array<number>(64).fill(0);
  // Fade down and back up over 4 ms of retained room tone to avoid a click at the splice.
  const fade = Math.max(1, Math.round(rate * 0.004));
  let from = 0, out = 0;
  for (const [start, end] of [...jumps, [length, length]]) {
    for (let at = from; at < start; at++, out++) {
      const gain = Math.min(1, from ? (at - from) / fade : 1, start < length ? (start - 1 - at) / fade : 1);
      const bar = Math.floor(out * peaks.length / frames);
      for (let c = 0; c < channels.length; c++) {
        const sample = Math.max(-1, Math.min(1, channels[c][at] * gain));
        peaks[bar] = Math.max(peaks[bar], Math.abs(sample));
        data.setInt16(44 + (out * channels.length + c) * 2, sample * 32767, true);
      }
    }
    from = end;
  }
  const loudest = Math.max(0.001, ...peaks);
  return { wav, bars: peaks.map((value) => Math.round(value / loudest * 255)) };
}

self.onmessage = ({ data }: MessageEvent<{ channels: Float32Array[]; rate: number; cached?: SilenceCut[] }>) => {
  const { channels, rate } = data;
  const originalDuration = channels[0].length / rate;
  const cuts = data.cached?.every(([start, end]) => end <= originalDuration && start >= 0 && end > start)
    ? data.cached : detectSilence(channels, rate);
  const rendered = cuts.length ? compact(channels, rate, cuts) : undefined;
  self.postMessage({ cuts, originalDuration, ...rendered }, { transfer: rendered ? [rendered.wav] : [] });
};
