/**
 * The browser's own page zoom (pinch-zoom of the visual viewport) always belongs to the user:
 * SocialHub never blocks it outside the elements that own a pinch (media tiles, pinch-open
 * cards, maps, the fullscreen viewer), and once the page is zoomed every pinch goes to the
 * browser, so a page zoomed in can always be pinched back out (Marco, 29 Nov 2026).
 * `:root[data-page-zoomed]` (styles.css) gives every element `touch-action: manipulation`.
 */
const zoomedAbove = 1.01;

export function pageZoomed() {
  const scale = window.visualViewport?.scale ?? 1;
  return Number.isFinite(scale) && scale > zoomedAbove;
}

export function installPageZoomFlag() {
  const viewport = window.visualViewport;
  const update = () => {
    const root = document.documentElement;
    if (pageZoomed()) root.dataset.pageZoomed = "";
    else delete root.dataset.pageZoomed;
  };
  update();
  viewport?.addEventListener("resize", update);
  return () => viewport?.removeEventListener("resize", update);
}
