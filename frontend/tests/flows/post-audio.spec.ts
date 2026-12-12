import { expect, test, type Page } from "@playwright/test";
import QRCode from "qrcode";

async function recordClip(page: Page) {
  const composer = page.locator("[data-post-composer]");
  await composer.getByRole("button", { name: "More", exact: true }).click();
  await page.getByRole("menuitem", { name: "Record audio clip" }).click();
  const dialog = page.getByRole("dialog", { name: "Record audio clip" });
  await dialog.getByRole("button", { name: "Start recording" }).click();
  await expect(dialog).toContainText("0:02");
  await dialog.getByRole("button", { name: "Stop recording" }).click();
  await expect(composer.getByRole("textbox", { name: "Transcript" })).toHaveValue("A garden update.");
  return composer;
}

test.beforeEach(async ({ page }) => {
  await page.addInitScript(() => {
    const getUserMedia = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);
    navigator.mediaDevices.getUserMedia = async (options) => {
      if (!options?.audio) return getUserMedia(options);
      const context = new AudioContext();
      const tone = context.createOscillator();
      const target = context.createMediaStreamDestination();
      tone.connect(target);
      tone.start();
      return target.stream;
    };
    window.__socialhubRoughTranscript = async () => ({ text: "A garden update.", language: "en" });
  });
  await page.goto("/#posts");
});

test("turning off audio publishes the edited transcript without a player", async ({ page }) => {
  const composer = await recordClip(page);
  const include = composer.getByRole("checkbox", { name: "Include audio" });
  await expect(include).toBeChecked();
  await include.uncheck();
  await composer.getByRole("textbox", { name: "Transcript" }).fill("The garden opens tomorrow.");
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  const latest = page.locator('[data-latest-own="list"]');
  await expect(latest).toContainText("The garden opens tomorrow.");
  await expect(latest.getByRole("button", { name: "Play audio clip" })).toHaveCount(0);
});

test("Loud mode starts the clip and switching it off pauses playback", async ({ page }) => {
  const composer = await recordClip(page);
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  const latest = page.locator('[data-latest-own="list"]');
  await expect(latest.getByRole("button", { name: "Play audio clip" })).toBeVisible();
  await expect(latest.locator("audio")).toHaveJSProperty("paused", true);

  const prompt = page.getByRole("button", { name: "Not now", exact: true });
  if (await prompt.isVisible()) await prompt.click();
  const filter = page.getByRole("button", { name: "Search and filter", exact: true });
  await filter.click();
  const loud = page.getByRole("button", { name: "Loud mode" });
  await expect(loud).toHaveAttribute("aria-pressed", "false");
  await loud.click();
  await expect(latest.locator("audio")).toHaveJSProperty("paused", false);
  await loud.click();
  await expect(loud).toHaveAttribute("aria-pressed", "false");
  await expect(latest.locator("audio")).toHaveJSProperty("paused", true);
});

function inside(outer: { x: number; y: number; width: number; height: number } | null,
  inner: { x: number; y: number; width: number; height: number } | null) {
  expect(outer).not.toBeNull();
  expect(inner).not.toBeNull();
  expect(inner!.x).toBeGreaterThanOrEqual(outer!.x - 0.5);
  expect(inner!.y).toBeGreaterThanOrEqual(outer!.y - 0.5);
  expect(inner!.x + inner!.width).toBeLessThanOrEqual(outer!.x + outer!.width + 0.5);
  expect(inner!.y + inner!.height).toBeLessThanOrEqual(outer!.y + outer!.height + 0.5);
}

// Owner bug, 11 Dec 2026: the clip rendered below "Your latest post", outside its card.
test("the clip sits inside the latest post card and inside the opened post", async ({ page }) => {
  const composer = await recordClip(page);
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  const card = page.locator('[data-latest-own="list"] [data-pinned-post]');
  const play = card.getByRole("button", { name: "Play audio clip" });
  await expect(play).toBeVisible();
  await expect(card).toContainText("A garden update.");
  inside(await card.boundingBox(), await card.locator(".post-audio").boundingBox());

  await card.getByRole("button", { name: /Open your latest post/ }).click();
  const sheet = page.getByRole("dialog", { name: "Your latest post" });
  const article = sheet.locator("article").first();
  await expect(article.getByRole("button", { name: "Play audio clip" })).toBeVisible();
  inside(await article.boundingBox(), await article.locator(".post-audio").boundingBox());
});

test("a photo post with a clip plays the clip in the full-screen viewer", async ({ page }) => {
  const composer = await recordClip(page);
  await composer.locator('input[type="file"][multiple]').setInputFiles({
    name: "garden.png", mimeType: "image/png", buffer: await QRCode.toBuffer("garden", { width: 320 }) });
  await expect(composer.getByRole("button", { name: "Post", exact: true })).toBeEnabled();
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  const card = page.locator('[data-latest-own="list"] [data-pinned-post]');
  await expect(card.getByRole("button", { name: "Play audio clip" })).toBeVisible();
  await card.getByRole("button", { name: /Open your latest post/ }).click();
  const viewer = page.locator('footer[data-component="PostMediaViewer"]').first();
  await expect(viewer.getByRole("button", { name: "Play audio clip" })).toBeVisible();
  await expect(viewer).toContainText("A garden update.");
});
