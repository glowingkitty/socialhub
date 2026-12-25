import { expect, test } from "@playwright/test";
import { inNewLook } from "../refined";

test.use({ locale: "de-DE", timezoneId: "Europe/Berlin" });

test("message and list timestamps use the device locale after 24 hours", async ({ page }) => {
  await page.clock.setFixedTime(new Date("2026-10-24T09:30:00Z"));
  const path = "/dev/preview/MessageBubble?chrome=0&variant=older";
  await page.goto(path);
  const stamp = page.locator("time");
  await expect(stamp).toHaveText("11:30");

  await page.clock.setFixedTime(new Date("2026-10-24T09:30:00.001Z"));
  await page.reload();
  // Refined bubbles show the clock, the day stands above them; the list row names the day.
  const refined = await inNewLook(page);
  await expect(stamp).toHaveText(refined ? "11:30" : "23.10.2026, 11:30");
  await expect(stamp).toHaveAttribute("datetime", "2026-10-23T09:30:00Z");

  await page.goto("/dev/preview/ChatListItem?chrome=0&variant=older");
  await expect(stamp).toHaveText(refined ? "Gestern" : "23.10.2026, 11:30");
  await expect(page.getByText("Lena")).toBeVisible();
});

test("outgoing bubbles have no read-aloud control", async ({ page }) => {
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
    await row.locator(".bubble").click({ button: "right" });
    await page.locator('[data-action="speak"]').click();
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
    await expect(row).not.toHaveAttribute("aria-current", "true");
    await assertBackground();
  });
}

test("incoming text keeps only the timestamp in its footer", async ({ page }) => {
  await page.goto("/dev/preview/MessageBubble?chrome=0&variant=shortOlder");
  const footer = page.locator(".bubble-footer");
  await expect(footer.locator("time")).toBeVisible();
  await expect(footer.getByRole("button")).toHaveCount(0);
  const time = (await footer.locator("time").boundingBox())!;
  const bounds = (await footer.boundingBox())!;
  expect(time.x + time.width).toBeCloseTo(bounds.x + bounds.width, 0);
});
