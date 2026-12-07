import { captureConnectionScan } from "#lib/connection-scan";
import { createRoot } from "react-dom/client";
import "@fontsource/lexend-deca/400.css";
import "@fontsource/lexend-deca/500.css";
import "@fontsource/lexend-deca/700.css";
import "@fontsource/lexend-deca/600.css";
import "#lib/styles.css";
import "#lib/overlays.css";
import "#lib/themes.css";
import "#lib/compact.css";
import "#lib/landscape.css";
import "#lib/test-motion.css";
import { initDemo } from "#lib/demo";
import { captureShareLink } from "#lib/share-link";
import { captureInviteLink } from "#lib/invite-link";
import { captureProfileLink } from "#lib/profile-link";
import { captureGroupInvite } from "#lib/group-invite";
import App from "./App";
import { initI18n, useLanguage } from "#lib/i18n";
import { installPinchNavigation } from "#lib/pinch-navigation";
import RenderBoundary from "./RenderBoundary";
import { REAL_BACKEND } from "#lib/backend/mode";
import { startRealBackend } from "socialhub-real-entry";
import { mediaDemo } from "#lib/media-sync";
import { ensureMediaDemo } from "#lib/demo-media-sync";

// Playwright-only flag (playwright.config.ts): finish CSS motion at once under reduced motion.
if (import.meta.env.VITE_SOCIALHUB_TEST) document.documentElement.dataset.testMotion = "off";

// First: a share link's key leaves the address bar before anything else reads the URL.
captureShareLink();
captureInviteLink();
captureProfileLink();
captureGroupInvite();
if (REAL_BACKEND) captureConnectionScan();

/** Re-renders the whole app when the UI language changes (Settings → Appearance → Language). */
function LanguageRoot() {
  useLanguage();
  return <App />;
}

// The UI language (docs/i18n.md) loads before anything renders or builds demo text.
await initI18n();

// Restore fictional browser-local data before the first frame. This is not a
// production client, authentication bootstrap, or shared-core WASM integration.
initDemo();
// The demo's media-sync fixtures (`?media-demo`; docs/specs/media-sync.md), off by default.
if (!REAL_BACKEND && mediaDemo()) void ensureMediaDemo();
installPinchNavigation();
// Hidden test build only (VITE_BACKEND_MODE=real): start the WASM core worker. The constant is
// false in the public demo, where `socialhub-real-entry` is an empty stub (vite.config.ts).
if (REAL_BACKEND) void startRealBackend();
createRoot(document.getElementById("root")!).render(<RenderBoundary><LanguageRoot /></RenderBoundary>);
