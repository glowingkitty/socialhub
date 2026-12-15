import type { Locator } from "@playwright/test";

/** Measure a normal open, including navigation. The text must reach the visible side of the
 * sliding panel and be in front of other UI. The next frame gives the browser a paint opportunity. */
export function measureChatOpen(opener: Locator) {
  return opener.evaluate(async button => {
    const start = performance.now();
    (button as HTMLElement).click();
    while (performance.now() - start < 120_000) {
      await new Promise(requestAnimationFrame);
      const text = document.querySelector<HTMLElement>('[data-message-id="long-9999"] [data-message-selectable]');
      if (!text) continue;
      const rect = text.getBoundingClientRect();
      if (!rect.height || !rect.width) continue;
      const hit = document.elementFromPoint(rect.x + rect.width / 2, rect.y + rect.height / 2);
      if (!hit || !text.contains(hit)) continue;
      await new Promise(requestAnimationFrame);
      return { firstVisibleMs: performance.now() - start, mountedRows: document.querySelectorAll("[data-message-id]").length };
    }
    throw new Error("The newest message text did not reach the visible chat viewport");
  });
}
