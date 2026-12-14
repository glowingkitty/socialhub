import { expect, test } from "@playwright/test";

test.use({ locale: "de-DE", timezoneId: "Europe/Berlin" });

test("message and list timestamps use the device locale after 24 hours", async ({ page }) => {
  await page.clock.setFixedTime(new Date("2026-10-24T09:30:00Z"));
  const path = "/dev/preview/MessageBubble?chrome=0&variant=older";
  await page.goto(path);
  const stamp = page.locator("time");
  await expect(stamp).toHaveText("11:30");

  await page.clock.setFixedTime(new Date("2026-10-24T09:30:00.001Z"));
  await page.reload();
  await expect(stamp).toHaveText("23.10.2026, 11:30");
  await expect(stamp).toHaveAttribute("datetime", "2026-10-23T09:30:00Z");

  await page.goto("/dev/preview/ChatListItem?chrome=0&variant=older");
  await expect(stamp).toHaveText("23.10.2026, 11:30");
  await expect(page.getByText("Lena")).toBeVisible();
});

test("outgoing messages never offer read-aloud", async ({ page }) => {
  await page.goto("/dev/preview/MessageBubble?chrome=0&variant=outgoing");
  await expect(page.getByText("Hey there, how are you?")).toBeVisible();
  await expect(page.getByRole("button", { name: /Read aloud|Vorlesen/ })).toHaveCount(0);
});

for (const theme of ["light", "dark"] as const) {
  test(`read-aloud fades only completed words in ${theme} mode`, async ({ page }) => {
    await page.emulateMedia({ reducedMotion: "no-preference" });
    await page.addInitScript(() => {
      const synth = window.speechSynthesis;
      Object.defineProperty(SpeechSynthesisUtterance.prototype, "voice", { writable: true, configurable: true });
      synth.getVoices = () => [
        { localService: false, default: true, lang: "en-US" },
        { localService: true, default: false, lang: "en-US" },
      ] as SpeechSynthesisVoice[];
      synth.speak = (utterance) => {
        if (!utterance.voice?.localService) throw new Error("Read-aloud must use local speech");
        window.addEventListener("test-speech-boundary", (event) => {
          utterance.onboundary?.call(utterance, (event as CustomEvent).detail);
        });
        window.addEventListener("test-speech-end", () => {
          utterance.onend?.call(utterance, new SpeechSynthesisEvent("end", { utterance }));
        }, { once: true });
      };
    });
    await page.goto(`/dev/preview/pages/ChatsPage?chrome=0&variant=unreadPlayback&theme=${theme}`);
    const row = page.locator('[data-message-id="voice-boundary"]');
    const bubble = row.locator(".bubble");
    const paragraph = bubble.locator("p[data-component='MessageBubble']");
    const first = paragraph.getByText("That’s", { exact: true });
    const later = paragraph.getByText("workshop", { exact: true });
    const ink = await first.evaluate((word) => getComputedStyle(word).color);
    const background = await bubble.evaluate((element) => getComputedStyle(element).backgroundColor);
    const assertBackground = async () => {
      await expect(row).toHaveCSS("background-color", "rgba(0, 0, 0, 0)");
      await expect(row).toHaveCSS("box-shadow", "none");
      await expect(bubble).toHaveCSS("background-color", background);
      await expect(paragraph).toHaveCSS("background-color", "rgba(0, 0, 0, 0)");
    };
    await row.getByRole("button", { name: /^(Read aloud|Vorlesen)$/ }).click();
    await expect(first).not.toHaveCSS("color", ink);
    const muted = await first.evaluate((word) => getComputedStyle(word).color);
    await expect(later).toHaveCSS("color", muted);
    await assertBackground();

    await page.evaluate(() => window.dispatchEvent(new CustomEvent("test-speech-boundary", { detail: { charIndex: 7 } })));
    await expect(first).toHaveCSS("transition-duration", "0.14s");
    await expect(first).toHaveCSS("color", ink);
    await expect(later).toHaveCSS("color", muted);
    await assertBackground();

    await page.evaluate(() => window.dispatchEvent(new Event("test-speech-end")));
    await expect(later).toHaveCSS("color", ink);
    await expect(row.getByRole("button", { name: /^(Read aloud|Vorlesen)$/ })).toBeVisible();
    await assertBackground();
  });
}

test("incoming text keeps a compact read-aloud control on the left and the time on the right", async ({ page }) => {
  await page.goto("/dev/preview/MessageBubble?chrome=0&variant=older");
  const button = page.getByRole("button", { name: /^(Read aloud|Vorlesen)$/ });
  await expect(button).toBeVisible();
  const hit = (await button.boundingBox())!;
  const dot = (await button.locator(".read-aloud-app-icon").boundingBox())!;
  const time = (await page.locator("time").boundingBox())!;
  const footer = (await page.locator(".bubble-footer").boundingBox())!;
  expect(hit.width).toBeGreaterThanOrEqual(44);
  expect(hit.height).toBeGreaterThanOrEqual(44);
  expect(dot.width).toBeGreaterThanOrEqual(28);
  expect(dot.width).toBeLessThanOrEqual(32);
  expect(hit.x).toBeCloseTo(footer.x, 0);
  expect(time.x + time.width).toBeCloseTo(footer.x + footer.width, 0);
  expect(hit.x + hit.width).toBeLessThan(time.x);
});

test("a one-word incoming bubble keeps read-aloud at the left, clearly apart from a long date", async ({ page }) => {
  await page.clock.setFixedTime(new Date("2026-10-26T09:30:00Z"));
  await page.goto("/dev/preview/MessageBubble?chrome=0&variant=shortOlder");
  const button = page.getByRole("button", { name: /^(Read aloud|Vorlesen)$/ });
  await expect(button).toBeVisible();
  const dot = (await button.locator(".read-aloud-app-icon").boundingBox())!;
  const hit = (await button.boundingBox())!;
  const time = (await page.locator("time").boundingBox())!;
  const footer = (await page.locator(".bubble-footer").boundingBox())!;
  expect(hit.x).toBeCloseTo(footer.x, 0);
  expect(time.x + time.width).toBeCloseTo(footer.x + footer.width, 0);
  // The visible circle stays well left of the date, not beside it.
  expect(time.x - (dot.x + dot.width)).toBeGreaterThanOrEqual(24);
});
