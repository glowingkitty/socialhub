import { measureChatOpen } from "../fixtures/chat-open-metrics";
import { writeFile } from "node:fs/promises";
import { expect, test } from "@playwright/test";
import { seedLongChat } from "../fixtures/long-chat.mjs";

test.use({ video: "on", ...(process.env.SH_CHAT_BENCH_BUILD === "1" ? { reducedMotion: "no-preference" as const } : {}) });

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
  const measurement = await measureChatOpen(opener);
  if (profilePath) {
    const { profile } = await cdp.send("Profiler.stop");
    await writeFile(profilePath, JSON.stringify(profile));
  }
  await cdp.send("HeapProfiler.collectGarbage");
  const after = await cdp.send("Runtime.getHeapUsage");
  console.log("10k chat open", JSON.stringify({ ...measurement, jsHeapBeforeMiB: before.usedSize / 1048576,
    jsHeapOpenMiB: after.usedSize / 1048576, jsHeapDeltaMiB: (after.usedSize - before.usedSize) / 1048576 }));
  if (process.env.SOCIALHUB_EXPORT_PROOF) await page.screenshot({ animations: "disabled", path: info.outputPath("long-chat-bottom.png") });
  expect(measurement.mountedRows).toBeLessThanOrEqual(64);
  // Only the isolated production build has a comparable timing budget. Parallel development
  // shards retain the row cap, cross-page assertions, measurements and scroll-stability checks.
  if (process.env.SH_CHAT_BENCH_BUILD === "1") expect.soft(measurement.firstVisibleMs).toBeLessThan(200);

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

test("pins, reply targets and jump to latest can cross thousands of unmounted rows", async ({ page }, info) => {
  await seedLongChat(page, true);
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const log = page.getByRole("log", { name: "Messages" });
  const row = (index: number) => log.locator(`[data-message-id="long-${index}"]`);
  await expect(row(9994).locator(".cm-tile")).toBeAttached();
  await expect(row(9995).locator(".cf-voice")).toBeAttached();
  await expect(row(9996).locator(".cf-file")).toBeAttached();
  await expect(row(9997).getByRole("link")).toHaveAccessibleName(/Workshop/);
  await expect(row(9998)).toHaveAttribute("data-component", "CallCard");
  const duration = row(9998).locator(".call-card-part").last();
  await expect(duration).toContainText("45");
  await expect.poll(() => duration.evaluate(span => span.getBoundingClientRect().right <= innerWidth)).toBe(true);
  if (process.env.SOCIALHUB_EXPORT_PROOF) await page.screenshot({ animations: "disabled", path: info.outputPath("long-chat-mixed.png") });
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

test("a notification link lands on an older row and message selection survives two window changes", async ({ page }) => {
  await seedLongChat(page, true);
  await page.goto("/chats?panel=chat:christopher&message=long-126#chats");
  const log = page.getByRole("log", { name: "Messages" });
  const old = log.locator('[data-message-id="long-126"]');
  const latest = log.locator('[data-message-id="long-9999"]');
  await expect(old).toBeInViewport();
  await expect(old).toContainText("Workshop note 127");
  await expect(latest).toHaveCount(0);
  await old.press("Shift+F10");
  await page.getByRole("dialog", { name: "Message actions" }).getByRole("button", { name: "Select messages" }).click();
  await expect(old.getByRole("checkbox")).toHaveAttribute("aria-checked", "true");
  await page.getByRole("button", { name: "Jump to latest message" }).click();
  await expect(old).toHaveCount(0);
  await latest.getByRole("checkbox").click();
  await expect(latest.getByRole("checkbox")).toHaveAttribute("aria-checked", "true");
  await page.getByRole("button", { name: "Jump to pinned message" }).click();
  await expect(old.getByRole("checkbox")).toHaveAttribute("aria-checked", "true");
  await expect(latest).toHaveCount(0);
  await expect(page.locator(".chat-message-toolbar strong")).toContainText("2");
});

test("consecutive voice clips continue into an initially unmounted page and stop at a different sender", async ({ page }) => {
  test.setTimeout(60_000);
  await seedLongChat(page, true);
  await page.goto("/chats?panel=chat:christopher&message=long-315#chats");
  const log = page.getByRole("log", { name: "Messages" });
  const first = log.locator('[data-message-id="long-315"]');
  const last = log.locator('[data-message-id="long-328"]');
  await expect(first).toBeInViewport();
  await expect(last).toHaveCount(0);
  const started = await page.evaluateHandle(() => {
    const ids: string[] = [];
    document.addEventListener("playing", event => {
      const player = event.target;
      if (player instanceof HTMLAudioElement && player.dataset.voiceMessage) ids.push(player.dataset.voiceMessage);
    }, true);
    return ids;
  });
  await first.locator("button.cf-play").click();
  await expect.poll(() => started.evaluate(ids => ids.at(-1)), { timeout: 40_000 }).toBe("long-328");
  await expect(last).toBeInViewport();
  await expect.poll(() => page.locator("audio[data-voice-player]").evaluate((el: HTMLAudioElement) => el.ended)).toBe(true);
  expect(await started.jsonValue()).toEqual(Array.from({ length: 14 }, (_, i) => `long-${315 + i}`));
});

test("scrolling up a long history always reaches the first message and the chat start", async ({ page }) => {
  test.setTimeout(120_000);
  await seedLongChat(page, false, "", undefined, undefined, 400);
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const log = page.getByRole("log", { name: "Messages" });
  await expect(log.locator('[data-message-id="long-399"]')).toBeAttached();
  await expect(log.getByTestId("chat-start")).toHaveCount(0);
  // Only ever jump to the very top, as a scrollbar drag does: every page must still follow.
  await expect.poll(async () => {
    await log.evaluate(list => { list.scrollTop = 0; });
    return log.getByTestId("chat-start").count();
  }, { timeout: 90_000, intervals: [100] }).toBe(1);
  await expect(log.locator('[data-message-id="long-0"]')).toBeAttached();
  await expect(log.getByTestId("older-messages")).toHaveCount(0);
});
