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
import "#lib/test-motion.css";
import { startProduct } from "./product-entry";

if (/^\/design\/?$/.test(location.pathname)) {
  void import("./design-entry");
} else {
  void startProduct();
}
