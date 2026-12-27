// First: the design choice is on <html> before any style or component loads.
import "#lib/refined";
import "#lib/design/generated/tokens.css";
import "@fontsource/lexend-deca/400.css";
import "@fontsource/lexend-deca/500.css";
import "@fontsource/lexend-deca/700.css";
import "@fontsource/lexend-deca/600.css";
import "#lib/styles.css";
import "#lib/overlays.css";
import "#lib/themes.css";
import "#lib/compact.css";
import "#lib/landscape.css";
import "#lib/refined.css";
import "#lib/test-motion.css";
import { exposePrivatePrefsForTests, loadPrivatePrefs } from "#lib/secure-store";
import { initI18n } from "#lib/i18n";
import { REAL_BACKEND } from "#lib/backend/mode";
import { loadCoreEarly } from "#lib/backend/core-early";
import { heldLink } from "#lib/connect-claim";

// Test builds and the dev server (apple-reference captures, fixtures) read sealed values through these hooks.
if (import.meta.env.VITE_SOCIALHUB_TEST || import.meta.env.DEV) exposePrivatePrefsForTests();

// Someone opened a scanned code: the page is of no use before the core is there, so its download starts now.
if (REAL_BACKEND && (location.pathname === "/connect" || heldLink())) {
  loadCoreEarly();
}

if (/^\/design\/?$/.test(location.pathname)) {
  void import("./design-entry");
} else {
  // Private values kept sealed in this browser (lib/secure-store.ts) are opened before any app
  // module reads them; the app itself loads after. The language is chosen and its first
  // translations load meanwhile (in step with them, not after; product-entry awaits the same).
  void initI18n();
  void loadPrivatePrefs()
    .catch(() => {})
    .then(() => import("./product-entry"))
    .then(({ startProduct }) => startProduct());
}
