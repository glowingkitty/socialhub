// Entry of the real-backend test build, imported as `socialhub-real-entry` (vite.config.ts).
// Every other build resolves that name to real-entry-stub.ts, so the public demo contains none
// of the real backend, its worker or the WASM core.
export { startRealBackend } from "./real";
export { default as AccountGate } from "./AccountGate";
