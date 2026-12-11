import { readFileSync } from "node:fs";

// Owner bugs, 11 Dec 2026: no clock button in the post toolbar (scheduling is hold on Post, the
// scheduled list is in "…"), and the audio clip inside "Your latest post" instead of below it.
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
  const tools = composer.locator(".composer-tools");
  await tools.scrollIntoViewIfNeeded();
  caption("The toolbar: camera, location, audience and More on the left, Post on the right.");
  await checkpoint("toolbar");
  await page.waitForTimeout(1200);
  await composer.getByRole("button", { name: "More", exact: true }).click();
  caption("Scheduled posts now lives in More. Holding Post schedules a new one.");
  await checkpoint("more-menu");
  await page.waitForTimeout(1200);
  await page.getByRole("menuitem", { name: "Record audio clip" }).click();
  const recorder = page.getByRole("dialog", { name: "Record audio clip" });
  await recorder.getByRole("button", { name: "Start recording" }).click();
  await recorder.getByText(/^0:04/).waitFor();
  await recorder.getByRole("button", { name: "Stop recording" }).click();
  const transcript = composer.getByRole("textbox", { name: "Transcript" });
  await transcript.waitFor({ timeout: 120_000 });
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  const card = page.locator('[data-latest-own="list"] [data-pinned-post]');
  await card.getByRole("button", { name: "Play audio clip" }).waitFor();
  const prompt = page.getByRole("button", { name: "Not now", exact: true });
  if (await prompt.isVisible()) await prompt.click();
  await card.scrollIntoViewIfNeeded();
  caption("The audio clip and its transcript sit inside the post card.");
  await checkpoint("clip-in-card");
  await page.waitForTimeout(1500);
};
