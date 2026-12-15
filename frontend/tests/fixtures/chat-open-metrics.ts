import type { Locator } from "@playwright/test";

/** Measure a normal open, including navigation. The text must reach the visible side of the
 * sliding panel and be in front of other UI. The next frame gives the browser a paint opportunity. */
export function measureChatOpen(opener: Locator, includeBeginning = false) {
  return opener.evaluate(async (button, includeBeginning) => {
    const start = performance.now();
    let firstMountMs: number | undefined;
    (button as HTMLElement).click();
    while (performance.now() - start < 120_000) {
      await new Promise(requestAnimationFrame);
      // Older clients sometimes open at the beginning. Count that first content in the
      // before measurement while recording exactly which row was visible.
      const ids = includeBeginning ? ["long-9999", "long-0", "long-3", "long-5", "long-6"] : ["long-9999"];
      const visibleId = ids.find(id => {
        const row = document.querySelector<HTMLElement>(`[data-message-id="${id}"]`);
        const text = row?.querySelector<HTMLElement>("[data-message-selectable]") ?? row;
        if (!text) return false;
        firstMountMs ??= performance.now() - start;
        const rect = text.getBoundingClientRect();
        if (!rect.height || !rect.width) return false;
        const hit = document.elementFromPoint(rect.x + rect.width / 2, rect.y + rect.height / 2);
        return hit !== null && text.contains(hit);
      });
      if (!visibleId) continue;
      const firstHitMs = performance.now() - start;
      await new Promise(requestAnimationFrame);
      const pageReads = performance.getEntriesByType("mark")
        .filter(mark => mark.startTime >= start && mark.name.startsWith("socialhub:chat-page:"))
        .map(mark => ({name: mark.name.slice("socialhub:chat-page:".length), ms: Math.round(mark.startTime - start)}));
      return { visibleId, firstMountMs, firstHitMs, pageReads, firstVisibleMs: performance.now() - start, mountedRows: document.querySelectorAll("[data-message-id]").length };
    }
    throw new Error("The newest message text did not reach the visible chat viewport");
  }, includeBeginning);
}
