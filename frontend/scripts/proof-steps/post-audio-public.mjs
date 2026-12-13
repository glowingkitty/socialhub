import { readFileSync } from "node:fs";

// Marco, 13 Dec 2026: the first post for Everyone with an audio clip asks once in a bottom sheet
// (audio, transcript only, or cancel); Settings → Privacy shows the choice and resets it.
export default async (page, { caption, checkpoint }) => {
  const speech = readFileSync(process.env.SOCIALHUB_PROOF_SPEECH).toString("base64");
  await page.evaluate((speech) => {
    const original = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);
    navigator.mediaDevices.getUserMedia = async (constraints) => {
      if (!constraints?.audio) return original(constraints);
      const context = new AudioContext();
      await context.resume();
      const input = Uint8Array.from(atob(speech), (char) => char.charCodeAt(0));
      const source = context.createBufferSource();
      source.buffer = await context.decodeAudioData(input.buffer);
      source.loop = true;
      const destination = context.createMediaStreamDestination();
      source.connect(destination);
      source.start();
      return destination.stream;
    };
  }, speech);
  const composer = page.locator("[data-post-composer]");
  const audience = composer.getByRole("button", { name: /^Audience:/ });
  await audience.click();
  await page.getByRole("dialog", { name: "Choose audience" }).getByRole("button", { name: "Everyone", exact: true }).click();
  caption("A post for Everyone with a recorded clip.");
  await composer.getByRole("button", { name: "Record audio clip" }).click();
  const recorder = page.getByRole("region", { name: "Record audio clip" });
  await recorder.getByText(/^0:04/).waitFor();
  await recorder.getByRole("button", { name: "Stop recording" }).click();
  const transcript = composer.getByRole("textbox", { name: "Transcript" });
  await transcript.waitFor({ timeout: 120_000 });
  await page.waitForFunction(() =>
    document.querySelector('[data-post-composer] textarea[aria-label="Transcript"]')?.value.trim(), null, { timeout: 120_000 });
  caption("The transcript comes from this device and can be edited before posting.");
  await composer.getByRole("textbox", { name: "Your post" }).fill("Listen to the garden");
  await checkpoint("public-clip-draft");
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  const sheet = page.getByRole("dialog", { name: "Audio for Everyone", exact: true });
  await sheet.waitFor();
  caption("The first time: anyone can hear and download it, and voices can be copied by AI.");
  await page.waitForTimeout(1200);
  await checkpoint("public-audio-notice");
  await sheet.getByRole("button", { name: "Post transcript only" }).click();
  await sheet.waitFor({ state: "detached" });
  caption("Transcript only: the clip stays off the post, its words join the text.");
  await page.waitForTimeout(1500);
  await checkpoint("posted-transcript");

  const opener = page.locator('button[aria-label="Open menu"]:visible,button[aria-label="Open settings"]:visible').first();
  await opener.click();
  const menu = page.getByRole("dialog", { name: "Settings" });
  await menu.getByRole("button", { name: "Privacy and security", exact: true }).click();
  const setting = menu.getByRole("group", { name: "Audio in posts for Everyone" });
  await setting.scrollIntoViewIfNeeded();
  caption("Settings → Privacy keeps the choice, and Ask me again resets it.");
  await page.waitForTimeout(1200);
  await checkpoint("privacy-setting");
  await setting.getByRole("button", { name: "Ask me again" }).click();
  await page.waitForTimeout(1200);
  await checkpoint("privacy-reset");
};
