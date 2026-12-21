import { readFileSync } from "node:fs";

export default async (page, { caption, checkpoint, armAudio }) => {
  const speech = readFileSync(process.env.SOCIALHUB_PROOF_SPEECH).toString("base64");
  await page.evaluate((speech) => {
    const original = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);
    navigator.mediaDevices.getUserMedia = async (constraints) => {
      if (!constraints?.audio) return original(constraints);
      const context = new AudioContext();
      await context.resume();
      const input = Uint8Array.from(atob(speech), (char) => char.charCodeAt(0));
      const buffer = await context.decodeAudioData(input.buffer);
      const source = context.createBufferSource();
      source.buffer = buffer;
      source.loop = true;
      const destination = context.createMediaStreamDestination();
      source.connect(destination);
      source.start();
      return destination.stream;
    };
  }, speech);
  const composer = page.locator("[data-post-composer]");
  const withVideo = process.argv.includes("post-audio-video");
  if (withVideo) {
    await composer.locator("input[data-post-attachment]").setInputFiles({
      name: "workshop.mp4", mimeType: "video/mp4",
      buffer: readFileSync(new URL("../../tests/fixtures/video/h264.mp4", import.meta.url)),
    });
    await composer.getByRole("button", { name: "Open video preview" }).waitFor();
  }
  const text = composer.getByRole("textbox", { name: "Your post" });
  const opening = "Notes from the workshop.";
  await text.fill(opening);
  await composer.getByRole("button", { name: "Record audio clip" }).click();
  const recorder = page.getByRole("region", { name: "Record audio clip" });
  caption("Record an audio clip from the post composer.");
  await recorder.getByText(/^0:05/).waitFor();
  await recorder.getByRole("button", { name: "Done", exact: true }).click();
  const remove = composer.getByRole("button", { name: "Remove audio clip" });
  await remove.waitFor({ timeout: 120_000 });
  const draft = await text.inputValue();
  if (!draft.startsWith(opening + "\n\n") || !draft.slice(opening.length).trim()) {
    throw new Error("On-device transcription did not append to the post text");
  }
  for (const control of await page.locator(".app-shell > :is(.grid-fab, .map-fab, .filter-fab, .add-fab)").all()) {
    if (await control.isVisible()) throw new Error("A floating control is visible over the expanded composer");
  }
  caption("On-device speech recognition appends to the editable post text. The floating controls hide while composing.");
  await checkpoint("audio-draft");
  if (!withVideo) {
    await page.waitForTimeout(1200);
    const collect = await armAudio(".composer-audio audio");
    await composer.getByRole("button", { name: "Play audio clip" }).click();
    caption("Play the clip from the shared waveform player.");
    await collect();
    await remove.click();
    await remove.waitFor({ state: "detached" });
    if (await text.inputValue() !== draft) throw new Error("Removing the clip changed the text");
    caption("Tap the X to remove the recording and keep the post text.");
    await text.click();
    await page.waitForTimeout(300);
    await checkpoint("audio-removed");
    await page.waitForTimeout(1000);
    return;
  }
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  const row = page.locator('[data-latest-own="list"]');
  await row.getByRole("button", { name: "Play audio clip" }).waitFor();
  const prompt = page.getByRole("button", { name: "Not now", exact: true });
  if (await prompt.isVisible()) await prompt.click();
  if (withVideo) await row.locator(".latest-own-open").click();
  // A post with media opens full screen; its clip plays in the viewer footer (owner, 11 Dec 2026).
  const scope = withVideo ? page.getByRole("dialog", { name: "Fullscreen post media" }) : row;
  const player = scope.locator(".post-audio");
  const play = player.getByRole("button", { name: "Play audio clip" });
  await play.scrollIntoViewIfNeeded();
  const collectAudio = await armAudio(withVideo ? 'footer[data-component="PostMediaViewer"] .post-audio audio' : '[data-latest-own="list"] .post-audio audio');
  await play.click();
  await player.getByRole("button", { name: "Pause audio clip" }).waitFor();
  if (withVideo) {
    const video = scope.locator("video").first();
    await video.waitFor();
    await video.evaluate((element) => new Promise((resolve, reject) => {
      const deadline = performance.now() + 2_500;
      const check = () => {
        if (element.volume < 0.2 || element.muted) resolve();
        else if (performance.now() > deadline) reject(new Error("The video did not duck under the clip"));
        else requestAnimationFrame(check);
      };
      check();
    }));
    caption("The clip plays while the video plays at reduced volume.");
  } else caption("Tap to play the recording.");
  await checkpoint("playback");
  await collectAudio();
};
