import { writeFile } from "node:fs/promises";
import { expect, test } from "@playwright/test";
import { seedLongChat } from "../fixtures/long-chat.mjs";

test.use({ video: "on" });

test.describe.configure({ mode: "default" });

test("10k cached fixture messages open promptly and older pages preserve the reading position", async ({ page }, info) => {
  test.setTimeout(180_000);
  await seedLongChat(page);
  const opener = page.getByRole("button", { name: /^Open conversation with Christopher/ }).first();
  await expect(opener).toBeVisible();
  const cdp = await page.context().newCDPSession(page);
  await cdp.send("HeapProfiler.collectGarbage");
  const before = await cdp.send("Runtime.getHeapUsage");
  const profilePath = process.env.SH_CHAT_CPU_PROFILE;
  if (profilePath) {
    await cdp.send("Profiler.enable");
    await cdp.send("Profiler.start");
  }
  // Measure from the actual click through the first painted frame containing the newest message.
  // Both timestamps use the page clock, excluding the Playwright transport and locator wait.
  const measurement = await opener.evaluate(async button => {
    const start = performance.now();
    (button as HTMLElement).click();
    let row: HTMLElement | null;
    do {
      await new Promise(requestAnimationFrame);
      row = document.querySelector<HTMLElement>('[data-message-id="long-9999"]');
      const list = row?.closest('[role="log"]');
      if (row && list) {
        const bounds = list.getBoundingClientRect();
        const rect = row.getBoundingClientRect();
        if (rect.height && rect.top < bounds.bottom && rect.bottom > bounds.top) break;
      }
    } while (performance.now() - start < 120_000);
    if (!row) throw new Error("Newest message did not mount");
    const rect = row.getBoundingClientRect();
    const bounds = row.closest('[role="log"]')!.getBoundingClientRect();
    if (rect.bottom <= bounds.top || rect.top >= bounds.bottom) throw new Error("Newest message outside chat viewport");
    await new Promise(requestAnimationFrame);
    return { firstVisibleMs: performance.now() - start, mountedRows: document.querySelectorAll("[data-message-id]").length };
  });
  if (profilePath) {
    const { profile } = await cdp.send("Profiler.stop");
    await writeFile(profilePath, JSON.stringify(profile));
  }
  await cdp.send("HeapProfiler.collectGarbage");
  const after = await cdp.send("Runtime.getHeapUsage");
  console.log("10k chat open", JSON.stringify({ ...measurement, jsHeapBeforeMiB: before.usedSize / 1048576,
    jsHeapOpenMiB: after.usedSize / 1048576, jsHeapDeltaMiB: (after.usedSize - before.usedSize) / 1048576 }));
  if (process.env.SOCIALHUB_EXPORT_PROOF) await page.screenshot({ path: info.outputPath("long-chat-bottom.png") });
  expect(measurement.mountedRows).toBeLessThanOrEqual(64);
  expect.soft(measurement.firstVisibleMs).toBeLessThan(200);

  const log = page.getByRole("log", { name: "Messages" });
  // Put the top of the loaded page into view. Capture an already visible row and its Y position
  // synchronously, before the scroll event causes older rows to be prepended.
  for (let i = 0; i < 3; i++) {
    const anchor = await log.evaluate(list => {
      list.scrollTop = 30;
      const bounds = list.getBoundingClientRect();
      const mounted = [...list.querySelectorAll<HTMLElement>("[data-message-id]")];
      const row = mounted.find(row => {
        const rect = row.getBoundingClientRect();
        return rect.top >= bounds.top && rect.bottom < bounds.bottom;
      });
      if (!row) throw new Error("No visible anchor");
      return { id: row.dataset.messageId!, y: row.getBoundingClientRect().top, first: mounted[0].dataset.messageId! };
    });
    const first = log.locator("[data-message-id]").first();
    await expect.poll(async () => Number((await first.getAttribute("data-message-id"))?.split("-")[1]))
      .toBeLessThan(Number(anchor.first.split("-")[1]));
    const pinned = log.locator(`[data-message-id="${anchor.id}"]`);
    expect(Math.abs((await pinned.boundingBox())!.y - anchor.y)).toBeLessThanOrEqual(1);
    expect(await log.locator("[data-message-id]").count()).toBeLessThanOrEqual(64);
  }
});

test("pins, reply targets and jump to latest can cross thousands of unmounted rows", async ({ page }) => {
  await seedLongChat(page, true);
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const log = page.getByRole("log", { name: "Messages" });
  const row = (index: number) => log.locator(`[data-message-id="long-${index}"]`);
  await expect(row(125)).toHaveCount(0);
  await expect(row(9999)).toBeInViewport();
  await page.getByRole("button", { name: "Jump to pinned message" }).click();
  await expect(row(125)).toBeInViewport();
  await expect(row(125).locator(".call-summary-text")).toHaveText("Distant call summary");
  await expect(row(125)).toContainText("45");
  await expect(row(9999)).toHaveCount(0);
  await page.getByRole("button", { name: "Jump to latest message" }).click();
  await expect(row(9999)).toBeInViewport();
  await row(9999).getByRole("button", { name: /Workshop note 211/ }).click();
  await expect(row(210)).toBeInViewport();
  await expect(row(210).locator(".message-summary-text")).toHaveText("Distant text summary");
  await row(210).getByRole("button", { name: "Show full message" }).click();
  await expect(row(210)).toContainText("Workshop note 211");
  await expect(row(9999)).toHaveCount(0);
});
