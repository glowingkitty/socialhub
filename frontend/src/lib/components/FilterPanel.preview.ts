import { createElement } from "react";

export default {
  section: "people",
  onReset: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "reset-filters" })),
  children: createElement("p", { className: "filter-hint" }, "Find people by connection and interests."),
};
export const layout = "fill";
