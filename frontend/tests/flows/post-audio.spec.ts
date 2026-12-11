import { expect, test, type Page } from "@playwright/test";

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
