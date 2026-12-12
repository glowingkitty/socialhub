import { samples16k, type TranscriptWord } from "./whistle/engine";
import { MAX_POST_VIDEO_SECONDS } from "./post-media-limits";

export const MAX_POST_AUDIO_SECONDS = MAX_POST_VIDEO_SECONDS;

export interface PostAudioTranscript {
  text: string;
  lang?: string;
  words?: TranscriptWord[];
}

export interface PreparedPostAudio {
  id: string;
  kind: "audio";
  file: Blob;
  duration: number;
  transcript: PostAudioTranscript;
}

/** Canonical, metadata-free PCM that both browser and native players can open. */
export function postAudioWav(pcm: Float32Array): { file: Blob; duration: number } {
  const rate = 16_000;
  const samples = pcm.subarray(0, rate * MAX_POST_AUDIO_SECONDS);
  if (!samples.length) throw new Error("empty_recording");
  const size = samples.length * 2;
  const bytes = new ArrayBuffer(44 + size);
  const header = new DataView(bytes);
  const tag = (offset: number, label: string) => {
    for (let index = 0; index < label.length; index++) header.setUint8(offset + index, label.charCodeAt(index));
  };
  tag(0, "RIFF");
  header.setUint32(4, bytes.byteLength - 8, true);
  tag(8, "WAVE");
  tag(12, "fmt ");
  header.setUint32(16, 16, true);
  header.setUint16(20, 1, true);
  header.setUint16(22, 1, true);
  header.setUint32(24, rate, true);
  header.setUint32(28, rate * 2, true);
  header.setUint16(32, 2, true);
  header.setUint16(34, 16, true);
  tag(36, "data");
  header.setUint32(40, size, true);
  samples.forEach((value, index) => {
    header.setInt16(44 + index * 2, Math.max(-32768, Math.min(32767, Math.round(value * 32768))), true);
  });
  return { file: new Blob([bytes], { type: "audio/wav" }), duration: samples.length / rate };
}

export async function encodePostAudio(recording: Blob) {
  return postAudioWav(await samples16k(recording));
}
