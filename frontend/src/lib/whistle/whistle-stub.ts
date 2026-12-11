/** Builds without the Whistle WASM (scripts/build-whistle.sh not run): transcribing fails clearly. */
export default async function init(_: unknown) {
  throw new Error("transcriber_unavailable");
}
export class Transcriber {
  constructor(_: Uint8Array) {
    throw new Error("transcriber_unavailable");
  }
  transcribe(_samples: Float32Array, _language?: string): string {
    throw new Error("transcriber_unavailable");
  }
}
