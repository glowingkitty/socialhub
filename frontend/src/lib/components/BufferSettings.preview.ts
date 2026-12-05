import { previewApi, previewConnected } from "./crosspost-preview";

// Synthetic Buffer stand-in (crosspost-preview.ts): any key of 8+ characters connects, "bad…" fails.
const base = { account: true, api: previewApi() };
export default base;
export const variants = {
  connected: { account: true, api: previewApi(previewConnected), initial: previewConnected },
  queue: { account: true, api: previewApi({ ...previewConnected, mode: "queue" }), initial: { ...previewConnected, mode: "queue" } },
  guest: { account: false, api: previewApi() },
  demo: { account: false },
};
