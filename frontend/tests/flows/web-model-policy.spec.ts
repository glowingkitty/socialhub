import { expect, test } from "@playwright/test";
import { preview } from "../helpers";
import { openSettings } from "../settings";

test("web chat plays recorded voice without requesting the native speech model", async ({ page }) => {
  await page.addInitScript(() => { window.speechSynthesis.getVoices = () => []; });
  const requests: string[] = [];
  page.context().on("request", (request) => {
    if (/supertonic/i.test(request.url())) requests.push(request.url());
  });

  await preview(page, "pages/ChatsPage", "unreadPlayback");
  const chat = page.locator('[data-message-id="voice-boundary"]');
  await expect(chat).toContainText("That’s everything for the workshop.");
  await chat.locator(".bubble").click({ button: "right" });
  await page.getByRole("button", { name: "Speak message", exact: true }).click();
  const sheet = page.getByRole("dialog", { name: "Read aloud", exact: true });
  await expect(sheet).toBeVisible();
  await expect(sheet).toContainText("iPhone, iPad and Mac");
  await expect(sheet.getByRole("link", { name: "Get the app" }))
    .toHaveAttribute("href", "https://testflight.apple.com/join/fhNxjpA7");
  expect(await sheet.evaluate((dialog) => getComputedStyle(dialog, "::backdrop").backdropFilter)).toMatch(/blur/);
  await page.keyboard.press("Escape");
  await expect(sheet).toHaveCount(0);

  const voice = page.locator('[data-message-id="first-unread-voice"]');
  await voice.getByRole("button", { name: "Play voice message" }).click();
  await expect(voice.getByRole("button", { name: "Pause voice message" })).toBeVisible();

  await page.goto("/people");
  const storage = await openSettings(page, "Storage & data");
  await expect(storage.getByText("On-device models", { exact: true })).toBeVisible();
  await expect(storage.getByRole("button", { name: "Download speech model" })).toHaveCount(0);
  expect(requests).toEqual([]);
});
