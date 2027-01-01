/** Builds without the Home WASM (scripts/build-home.sh not run): Home shows only what never changes. */
export default async function init(_: unknown) {
  throw new Error("home_unavailable");
}
export function home(_op: string, _input: string): string {
  throw new Error("home_unavailable");
}
