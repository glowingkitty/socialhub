import { readFileSync } from "node:fs";

export default async (page, { caption, checkpoint, armAudio }) => {
  const speech = readFileSync(process.env.SOCIALHUB_PROOF_SPEECH).toString("base64");
  await page.addInitScript((speech) => {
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
  await page.reload();
  const composer = page.locator("[data-post-composer]");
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
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  const player = page.locator(".post-audio").first();
  const play = player.getByRole("button", { name: "Play audio clip" });
  await play.waitFor();
  await play.scrollIntoViewIfNeeded();
  const collectAudio = await armAudio(".post-audio audio");
  await play.click();
  const word = player.getByLabel("Transcript").locator("mark");
  await word.waitFor();
  caption("Tap to play. The highlighted word follows the recording.");
  await checkpoint("spoken-word");
  await collectAudio();
};
