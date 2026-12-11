import { createRoot } from "react-dom/client";
import DesignSystem from "#lib/components/DesignSystem";
import RenderBoundary from "./RenderBoundary";

document.title = "SocialHub Design System";
const theme = new URLSearchParams(location.search).get("theme");
createRoot(document.getElementById("root")!).render(
  <RenderBoundary><DesignSystem initialTheme={theme === "dark" ? "dark" : "light"} /></RenderBoundary>,
);
