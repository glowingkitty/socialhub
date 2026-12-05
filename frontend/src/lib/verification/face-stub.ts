/** Builds without the face WASM (scripts/build-face.sh not run): the worker fails with a clear code. */
export default async function init(_: unknown) {
  throw new Error("face_match_unavailable");
}
export class FaceDetector {
  constructor(_: Uint8Array) {
    throw new Error("face_match_unavailable");
  }
  detect(_rgba: Uint8Array, _width: number, _height: number): string {
    return JSON.stringify({ error: "face_match_unavailable" });
  }
}
export class FaceMatcher {
  constructor(_: Uint8Array) {
    throw new Error("face_match_unavailable");
  }
  compare(_profile: Float32Array, _live: Float32Array): string {
    return JSON.stringify({ error: "face_match_unavailable" });
  }
  compare_photos(..._: unknown[]): string {
    return JSON.stringify({ error: "face_match_unavailable" });
  }
}
