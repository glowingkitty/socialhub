/** Builds without the voice-pause WASM (scripts/build-vad.sh not run): the original is sent unchanged. */
export default async function init(_: unknown) {
  throw new Error("voice_pauses_unavailable");
}
export class VoicePauses {
  constructor(_: Uint8Array) {
    throw new Error("voice_pauses_unavailable");
  }
  analyse(_samples: Float32Array): string {
    throw new Error("voice_pauses_unavailable");
  }
}
