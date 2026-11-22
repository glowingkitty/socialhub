import { createRoot } from "react-dom/client";
import "@fontsource/lexend-deca/400.css";
import "@fontsource/lexend-deca/500.css";
import "@fontsource/lexend-deca/700.css";
import "@fontsource/lexend-deca/600.css";
import "#lib/styles.css";
import "#lib/themes.css";
import "#lib/compact.css";
import "#lib/test-motion.css";
import { initDemo } from "#lib/demo";
import App from "./App";

// Playwright-only flag (playwright.config.ts): finish CSS motion at once under reduced motion.
if (import.meta.env.VITE_SOCIALHUB_TEST) document.documentElement.dataset.testMotion = "off";

// Restore fictional browser-local data before the first frame. This is not a
// production client, authentication bootstrap, or shared-core WASM integration.
initDemo();
createRoot(document.getElementById("root")!).render(<App />);
