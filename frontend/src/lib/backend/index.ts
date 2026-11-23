import { fixtureBackend } from "./fixtures";
import type { Backend } from "./types";
export { REAL_BACKEND } from "./mode";

let current: Backend = fixtureBackend;
/** The active data backend (fixtures unless the real test build installed the core). */
export function backend(): Backend {
  return current;
}
export function installBackend(next: Backend) {
  current = next;
}
