/**
 * Fallback types for the parts of `mediabunny` (MPL-2.0) that `post-video.ts` uses, so the type
 * check passes before the package is installed. `tsconfig.json` resolves `mediabunny` to the
 * installed package first and only falls back to this file. Delete it once the lockfile has it.
 */
export type VideoCodec = "avc" | "hevc" | "vp9" | "av1" | "vp8" | "prores";
export type AudioCodec = "aac" | "opus" | "mp3" | "vorbis" | "flac" | (string & {});
export declare class Quality {
  constructor(options: number | "very-low" | "low" | "medium" | "high" | "very-high");
}
export declare class Source {}
export declare class BlobSource extends Source {
  constructor(blob: Blob);
}
export interface InputFormat { readonly name: string }
export declare const ALL_FORMATS: InputFormat[];
export interface PacketStats { packetCount: number; averagePacketRate: number; averageBitrate: number }
export declare class InputTrack {
  computePacketStats(targetPacketCount?: number): Promise<PacketStats>;
  canDecode(): Promise<boolean>;
}
export declare class InputVideoTrack extends InputTrack {
  getCodec(): Promise<VideoCodec | null>;
  getDisplayWidth(): Promise<number>;
  getDisplayHeight(): Promise<number>;
}
export declare class InputAudioTrack extends InputTrack {
  getCodec(): Promise<AudioCodec | null>;
}
export declare class Input {
  constructor(options: { formats: InputFormat[]; source: Source });
  computeDuration(): Promise<number>;
  getMimeType(): Promise<string>;
  getPrimaryVideoTrack(): Promise<InputVideoTrack | null>;
  getPrimaryAudioTrack(): Promise<InputAudioTrack | null>;
  dispose(): void;
}
export declare class OutputFormat {}
export declare class Mp4OutputFormat extends OutputFormat {
  constructor(options?: { fastStart?: false | "in-memory" | "reserve" | "fragmented" });
}
export declare class Target {}
export declare class BufferTarget extends Target {
  buffer: ArrayBuffer | null;
}
export declare class Output<F extends OutputFormat = OutputFormat, T extends Target = Target> {
  constructor(options: { format: F; target: T });
  readonly target: T;
}
export interface ConversionVideoOptions {
  discard?: boolean;
  width?: number;
  height?: number;
  fit?: "fill" | "contain" | "cover";
  frameRate?: number;
  codec?: VideoCodec;
  quality?: Quality;
  keyFrameInterval?: number;
  forceTranscode?: boolean;
}
export interface ConversionAudioOptions {
  discard?: boolean;
  codec?: AudioCodec;
  quality?: Quality;
  forceTranscode?: boolean;
}
export interface DiscardedTrack { track: InputTrack; reason: string }
export declare class Conversion {
  static init(options: {
    input: Input;
    output: Output;
    video?: ConversionVideoOptions;
    audio?: ConversionAudioOptions;
    tags?: Record<string, never>;
    showWarnings?: boolean;
  }): Promise<Conversion>;
  onProgress?: (progress: number, processedTime: number) => unknown;
  isValid: boolean;
  readonly discardedTracks: DiscardedTrack[];
  execute(): Promise<void>;
  cancel(): Promise<void>;
}
export declare class ConversionCanceledError extends Error {}
export declare function canEncodeVideo(codec: VideoCodec, options?: { width?: number; height?: number; quality?: Quality; frameRate?: number }): Promise<boolean>;
export declare function canEncodeAudio(codec: AudioCodec, options?: { quality?: Quality }): Promise<boolean>;
