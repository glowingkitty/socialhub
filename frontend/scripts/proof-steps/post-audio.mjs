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
    await composer.locator("input[type=file][multiple]").setInputFiles({
      name: "workshop.mp4", mimeType: "video/mp4",
      buffer: readFileSync(new URL("../../tests/fixtures/video/h264.mp4", import.meta.url)),
    });
    await composer.getByRole("button", { name: "Open video preview" }).waitFor();
  }
  await composer.getByRole("button", { name: "More", exact: true }).click();
  await page.getByRole("menuitem", { name: "Record audio clip" }).click();
  const recorder = page.getByRole("dialog", { name: "Record audio clip" });
  await recorder.getByRole("button", { name: "Start recording" }).click();
  caption("Record an audio clip from the post composer.");
  await recorder.getByText(/^0:05/).waitFor();
  await recorder.getByRole("button", { name: "Stop recording" }).click();
  const transcript = composer.getByRole("textbox", { name: "Transcript" });
  await transcript.waitFor({ timeout: 120_000 });
  if (!(await transcript.inputValue()).trim()) throw new Error("On-device transcription returned no text");
  await composer.getByRole("checkbox", { name: "Include audio", checked: true }).waitFor();
  caption("The browser transcribes the recording on this device. Include audio starts on.");
  await checkpoint("audio-draft");
  await page.waitForTimeout(800);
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
  const word = player.getByLabel("Transcript").locator("mark");
  await word.waitFor();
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
    caption("The highlighted word follows the clip while the video plays with reduced volume.");
  } else caption("Tap to play. The highlighted word follows the recording.");
  await checkpoint("spoken-word");
  await collectAudio();
};
