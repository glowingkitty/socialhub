import { captureConnectionScan } from "#lib/connection-scan";
import { createRoot } from "react-dom/client";
import { initDemo } from "#lib/demo";
import { captureShareLink } from "#lib/share-link";
import { openShortLink } from "#lib/short-link";
import { captureInviteLink } from "#lib/invite-link";
import { captureProfileLink } from "#lib/profile-link";
import { captureGroupInvite } from "#lib/group-invite";
import App from "./App";
import BrowserApp from "#lib/components/BrowserApp";
import { initI18n } from "#lib/i18n";
import { installPinchNavigation } from "#lib/pinch-navigation";
import { installEdgeSwipeBack } from "#lib/edge-swipe";
import RenderBoundary from "./RenderBoundary";
import { GuestAccount } from "#lib/backend/guest";
import { API_URL, REAL_BACKEND } from "#lib/backend/mode";
import { startDiagnostics } from "#lib/diagnostics/log";
import { version } from "../package.json" with { type: "json" };
import { startRealBackend } from "socialhub-real-entry";
import { mediaDemo } from "#lib/media-sync";
import { ensureMediaDemo } from "#lib/demo-media-sync";

/** Start the product app. Imported statically by main.tsx so the first frame renders before the
 * page's load event (a dynamic import rendered it only afterwards: a blank page meanwhile). */
export async function startProduct() {
  startDiagnostics(new URL(API_URL, location.origin).origin, version, import.meta.env.VITE_SOCIALHUB_BUILD ?? "");
  // Playwright-only flag (playwright.config.ts): finish CSS motion at once under reduced motion.
  if (import.meta.env.VITE_SOCIALHUB_TEST) document.documentElement.dataset.testMotion = "off";

  // First: a share link's key leaves the address bar before anything else reads the URL.
  captureShareLink();
  captureInviteLink();
  captureProfileLink();
  captureGroupInvite();
  if (REAL_BACKEND) captureConnectionScan();

  // Translations for the first screen load before the first frame (docs/i18n.md).
  await initI18n();

  // Restore fictional browser-local data before the first frame. This is not a
  // production client, authentication bootstrap, or shared-core WASM integration.
  initDemo();
  // `/s/<code>` (3 to 15 characters) is a short link: it opens what its long link opens.
  await openShortLink();
  // The demo's media-sync fixtures (`?media-demo`; docs/specs/media-sync.md), off by default.
  if (!REAL_BACKEND && mediaDemo()) void ensureMediaDemo();
  installPinchNavigation();
  installEdgeSwipeBack();
  // Hidden test build only (VITE_BACKEND_MODE=real): start the WASM core worker. The constant is
  // false in the public demo, where `socialhub-real-entry` is an empty stub (vite.config.ts).
  if (REAL_BACKEND) void startRealBackend();
  // Home's pictures for review (lib/home/scenes.ts, invented people): test builds and the dev server only.
  const scene = (import.meta.env.DEV || import.meta.env.VITE_SOCIALHUB_TEST) && !REAL_BACKEND && new URLSearchParams(location.search).get("scene");
  const guest = scene ? (await import("#lib/home/scenes")).showScene(scene) : false;
  createRoot(document.getElementById("root")!).render(
    <RenderBoundary>
      {guest ? <GuestAccount.Provider value={() => {}}><App /></GuestAccount.Provider> : <App />}
      {REAL_BACKEND && !location.pathname.startsWith("/dev/") && <BrowserApp />}
    </RenderBoundary>,
  );
}
