// i18n-ignore-file: preview fixture (the post text is content)
import { createElement } from "react";
import { previewChannels } from "./crosspost-preview";

const text = "Fresh bread and the first oranges at the market this morning. " .repeat(6).trim();
const field = createElement("textarea", { className: "over-limit-field", defaultValue: text, rows: 8, "aria-describedby": "over-note",
  style: { font: "inherit", padding: "12px", border: "1px solid var(--line)", borderRadius: "16px", lineHeight: 1.45, width: "100%", boxSizing: "border-box" } });
export default {
  text, noteId: "over-note", children: field,
  overflow: { from: 300, overBy: text.length - 300, limit: 300, channel: previewChannels[1] },
};
export const variants = {
  fits: { text, noteId: "over-note", children: field, overflow: null },
};
