import { expect, test, type Page } from "@playwright/test";
import { preview } from "../helpers";

const row = (page: Page, id: string) => page.locator(`[data-message-id="speak-${id}"]`);
const current = (page: Page) => page.locator('[data-playback-current]');

async function installLocalVoices(page: Page) {
  await page.addInitScript(() => {
    const synth = window.speechSynthesis;
    const local = (name: string) => ({ name, voiceURI: name, localService: true, default: false, lang: "en-US" });
    Object.defineProperty(SpeechSynthesisUtterance.prototype, "voice", { writable: true, configurable: true });
    synth.getVoices = () => [
      { name: "remote", localService: false, default: true, lang: "en-US" },
      local("first"), local("second"), local("third"),
    ] as SpeechSynthesisVoice[];
    synth.speak = (utterance) => {
      if (!utterance.voice?.localService) throw new Error("Read-aloud must use local speech");
      document.documentElement.dataset.testVoice = utterance.voice.name;
      window.addEventListener("test-speech-end", () => {
        utterance.onend?.call(utterance, new SpeechSynthesisEvent("end", { utterance }));
      }, { once: true });
    };
  });
}
const endSpeech = (page: Page) => page.evaluate(() => window.dispatchEvent(new Event("test-speech-end")));

test("the unread pill has a play icon in the bare preview", async ({ page }) => {
  await preview(page, "SpeakNewMessages");
  const pill = page.getByRole("button", { name: "Speak new messages" });
  await expect(pill).toBeVisible();
  await expect(pill.locator("svg path")).toBeVisible();
  await pill.focus();
  await expect(pill).toBeFocused();
  await pill.press("Enter");
});

test("secondary click starts the mixed queue from a text message", async ({ page }) => {
  await installLocalVoices(page);
  await preview(page, "pages/ChatsPage", "readAloud");
  const first = row(page, "first");
  await expect(first.locator(".bubble-footer button")).toHaveCount(0);
  await first.locator(".bubble").click({ button: "right" });
  const speak = page.getByRole("button", { name: "Speak message", exact: true });
  await expect(speak.locator("svg path")).toBeVisible();
  await speak.click();
  await expect(first).toHaveAttribute("aria-current", "true");
  await endSpeech(page);
  await expect(row(page, "audio")).toHaveAttribute("aria-current", "true");
  await expect(page.locator("audio[data-voice-player]")).toHaveJSProperty("paused", false);
  await expect(row(page, "own")).toHaveAttribute("aria-current", "true", { timeout: 6000 });
  await endSpeech(page);
  await expect(row(page, "last")).toHaveAttribute("aria-current", "true");
  await endSpeech(page);
  await expect(row(page, "after")).toHaveAttribute("aria-current", "true");
  await endSpeech(page);
  await expect(current(page)).toHaveCount(0);
});

test("the unread pill plays only unread rows in order and is consumed", async ({ page }) => {
  await installLocalVoices(page);
  await preview(page, "pages/ChatsPage", "readAloud");
  const divider = page.getByText("3 new messages", { exact: true });
  const pill = page.getByRole("button", { name: "Speak new messages" });
  await expect(divider).toBeInViewport();
  expect((await pill.boundingBox())!.y).toBeGreaterThan((await divider.boundingBox())!.y);
  await pill.click();
  await expect(pill).toHaveCount(0);
  await expect(row(page, "first")).toHaveAttribute("aria-current", "true");
  await expect(page.locator("html")).toHaveAttribute("data-test-voice", "first");
  await endSpeech(page);
  await expect(row(page, "audio")).toHaveAttribute("aria-current", "true");
  await expect(page.locator("audio[data-voice-player]")).toHaveJSProperty("paused", false);
  await expect(row(page, "last")).toHaveAttribute("aria-current", "true", { timeout: 6000 });
  await expect(page.locator("html")).toHaveAttribute("data-test-voice", "second");
  await endSpeech(page);
  await expect(current(page)).toHaveCount(0);
  await expect(page.locator("html")).toHaveAttribute("data-test-voice", "second");
});
