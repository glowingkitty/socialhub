/** Builds without the face-match WASM (the public demo): the worker fails with a clear code. */
export default async function init(_: unknown) {
  throw new Error("face_match_unavailable");
}
export class FaceMatcher {
  constructor(_: Uint8Array) {
    throw new Error("face_match_unavailable");
  }
  compare(_profile: Float32Array, _live: Float32Array): string {
    return JSON.stringify({ error: "face_match_unavailable" });
  }
}
