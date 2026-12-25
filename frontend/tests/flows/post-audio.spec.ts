import { expect, test, type Page } from "@playwright/test";
import QRCode from "qrcode";
import { inNewLook } from "../refined";

async function recordClip(page: Page, expectedText = "A garden update.") {
  const composer = page.locator("[data-post-composer]");
  await composer.getByRole("button", { name: "Record audio clip" }).click();
  const dialog = page.getByRole("region", { name: "Record audio clip" });
  await expect(dialog).toContainText("0:02");
  const done = dialog.getByRole("button", { name: "Done", exact: true });
  inside(await composer.boundingBox(), await done.boundingBox());
  await done.click();
  await expect(composer.getByRole("textbox", { name: "Your post" })).toHaveValue(expectedText);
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

test("recording appends editable post text, and removing the clip keeps the text", async ({ page }) => {
  const form = page.locator("[data-post-composer]");
  const text = form.getByRole("textbox", { name: "Your post" });
  const shell = page.locator(".app-shell");
  const docks = shell.locator(":scope > :is(.grid-fab, .map-fab, .filter-fab, .add-fab)");
  await expect(shell.locator(":scope > .add-fab")).toBeVisible();
  await text.fill("Notes from the garden.");
  const composer = await recordClip(page, "Notes from the garden.\n\nA garden update.");
  await expect(composer.locator(".composer-audio")).toBeVisible();
  await expect(composer.getByRole("slider", { name: "Voice message position" })).toBeVisible();
  await expect(composer.getByRole("textbox")).toHaveCount(1);
  await expect(composer.getByRole("checkbox", { name: "Include audio" })).toHaveCount(0);
  for (const button of await docks.all()) await expect(button).toBeHidden();
  await text.fill("The garden opens tomorrow.");
  await composer.getByRole("button", { name: "Remove audio clip" }).click();
  await expect(composer.locator(".composer-audio")).toHaveCount(0);
  await expect(text).toHaveValue("The garden opens tomorrow.");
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
  const loud = page.getByRole("button", { name: "Loud mode" }).or(page.getByRole("switch", { name: "Loud mode" }));
  const expectLoud = async (on: boolean) => {
    if (await inNewLook(page)) await expect(loud).toBeChecked({ checked: on });
    else await expect(loud).toHaveAttribute("aria-pressed", String(on));
  };
  await expectLoud(false);
  await loud.click();
  await expectLoud(true);
  await expect(latest.locator("audio")).toHaveJSProperty("paused", false);
  await loud.click();
  await expectLoud(false);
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
  await composer.locator('input[data-post-attachment]').setInputFiles({
    name: "garden.png", mimeType: "image/png", buffer: await QRCode.toBuffer("garden", { width: 320 }) });
  await expect(composer.getByRole("button", { name: "Record audio clip" })).toBeVisible();
  await expect(composer.getByRole("button", { name: "Post", exact: true })).toBeEnabled();
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  const card = page.locator('[data-latest-own="list"] [data-pinned-post]');
  await expect(card.getByRole("button", { name: "Play audio clip" })).toBeVisible();
  await card.getByRole("button", { name: /Open your latest post/ }).click();
  const viewer = page.locator('footer[data-component="PostMediaViewer"]').first();
  await expect(viewer.getByRole("button", { name: "Play audio clip" })).toBeVisible();
  await expect(viewer).toContainText("A garden update.");
});

test("recording after adding a photo keeps media and puts the waveform above the text", async ({ page }) => {
  const composer = page.locator("[data-post-composer]");
  await composer.locator('input[data-post-attachment]').setInputFiles({
    name: "garden.png", mimeType: "image/png", buffer: await QRCode.toBuffer("garden", { width: 320 }),
  });
  const image = composer.locator(".composer-media-preview").first();
  await expect(image).toBeVisible();
  await recordClip(page);
  await expect(image).toBeVisible();

  const text = composer.getByRole("textbox", { name: "Your post" });
  await text.fill("The spring garden is open.");
  const waveform = composer.getByRole("slider", { name: "Voice message position" });
  await expect(waveform).toBeVisible();
  expect((await waveform.boundingBox())!.y).toBeLessThan((await text.boundingBox())!.y);
  await composer.getByRole("button", { name: "Play audio clip" }).click();
  await expect(composer.locator(".post-audio audio")).toHaveJSProperty("paused", false);
  await composer.getByRole("button", { name: "Pause audio clip" }).click();
  await composer.getByRole("button", { name: "Post", exact: true }).click();

  const card = page.locator('[data-latest-own="list"] [data-pinned-post]');
  // Until the new post is there, the card still opens the one before it.
  await expect(card).toContainText("The spring garden is open.");
  await card.getByRole("button", { name: /Open your latest post/ }).click();
  const viewer = page.locator('footer[data-component="PostMediaViewer"]').first();
  await expect(viewer.getByRole("button", { name: "Play audio clip" })).toBeVisible();
  expect((await viewer.locator(".post-audio").boundingBox())!.y).toBeLessThan((await viewer.locator(".viewer-caption, .viewer-text").boundingBox())!.y);
});
