import { createRoot } from "react-dom/client";
import DesignSystem from "#lib/components/DesignSystem";
import { initI18n, loadNamespaces } from "#lib/i18n";
import RenderBoundary from "./RenderBoundary";

await initI18n();
await loadNamespaces(["composer", "moderation"]);

document.title = "SocialHub Design System";
const theme = new URLSearchParams(location.search).get("theme");
createRoot(document.getElementById("root")!).render(
  <RenderBoundary><DesignSystem initialTheme={theme === "dark" ? "dark" : "light"} /></RenderBoundary>,
);
