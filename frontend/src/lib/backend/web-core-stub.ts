// Stand-in for the WASM client core in every build except the real-backend test build
// (vite.config.ts). Never reached at runtime: only the test build starts the core worker.
export class WebCore {
  constructor() {
    throw new Error("core_not_in_this_build");
  }
}
export default async function init() {
  throw new Error("core_not_in_this_build");
}
/** Stand-in for the WASM file URL. */
export const url = "";

export function mediaProvenance() {
  throw new Error("core_not_in_this_build");
}

export function qrCodes(): string {
  throw new Error("core_not_in_this_build");
}
