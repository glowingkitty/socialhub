/**
 * Build-time backend switch. `VITE_BACKEND_MODE=real` makes the hidden test build that talks to
 * a SocialHub server through the WASM core; anything else (the public demo) uses fixtures.
 * Vite replaces the expression with a constant, so the demo bundle drops the real backend,
 * its worker and the WASM file entirely.
 */
// `?.`: unit specs import this under plain Node, where `import.meta.env` is undefined.
export const REAL_BACKEND = import.meta.env?.VITE_BACKEND_MODE === "real";
/** API origin for the test build (default: the local docker compose server). */
export const API_URL: string = import.meta.env?.VITE_SOCIALHUB_API_URL || "http://localhost:8017";

/** Local component previews and test builds may exercise fixture event writes. */
export const GATHERING_FIXTURES = !!import.meta.env?.DEV || import.meta.env?.MODE === "test";
