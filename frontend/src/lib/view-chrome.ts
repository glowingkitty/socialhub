import { createContext } from "react";

interface ViewChrome {
  canHide: boolean;
  blocked: boolean;
  hidden: boolean;
  /** Someone is moving the page (refined design): every bar and round button follows this one state. */
  moving: boolean;
  hide: () => void;
  restore: () => void;
}

export const ViewChromeContext = createContext<ViewChrome | null>(null);

export function hasBlockingSurface() {
  const focused = document.activeElement;
  return !!document.querySelector("dialog[open], :popover-open") ||
    !!focused?.closest("textarea, [contenteditable=true], input:not([type=button],[type=checkbox],[type=radio],[type=range],[type=file],[type=submit])");
}
