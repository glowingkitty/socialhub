// Before/after proof for shortening long pauses before sending (docs/specs/chat-files.md "Pauses").
// The microphone plays a synthetic speech clip, 6 s of fan noise and hum without speech, then the
// clip again, over constant background noise. Needs SOCIALHUB_PROOF_SPEECH, the VAD WASM and model
// (scripts/e2b/suite.sh proof). Chromium only: Linux Chromium encodes Opus, so it records WebM here.
import { readFileSync } from "node:fs";
import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint, armAudio }) {
  const speech = readFileSync(process.env.SOCIALHUB_PROOF_SPEECH).toString("base64");
  await page.evaluate((speech) => {
    const supported = MediaRecorder.isTypeSupported.bind(MediaRecorder);
    MediaRecorder.isTypeSupported = (type) => !type.startsWith("audio/mp4") && supported(type);
    navigator.mediaDevices.getUserMedia = async () => {
      const context = new AudioContext();
      await context.resume();
      const stream = context.createMediaStreamDestination();
      const clip = await context.decodeAudioData(Uint8Array.from(atob(speech), (c) => c.charCodeAt(0)).buffer);
      const noise = context.createBuffer(1, context.sampleRate * 2, context.sampleRate);
      const data = noise.getChannelData(0);
      let pink = 0;
      for (let i = 0; i < data.length; i += 1) {
        pink = 0.97 * pink + 0.03 * (Math.random() * 2 - 1);
        data[i] = 0.25 * pink + 0.01 * Math.sin((2 * Math.PI * 50 * i) / context.sampleRate);
      }
      const bed = context.createBufferSource();
      bed.buffer = noise;
      bed.loop = true;
      bed.connect(stream);
      bed.start();
      const start = context.currentTime + 0.3;
      for (const at of [0, clip.duration + 6]) {
        const voice = context.createBufferSource();
        voice.buffer = clip;
        voice.connect(stream);
        voice.start(start + at);
      }
      return stream.stream;
    };
  }, speech);
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  await page.getByRole("log", { name: "Messages" }).waitFor();
  const notNow = page.getByRole("button", { name: "Not now", exact: true });
  if (await notNow.isVisible().catch(() => false)) await notNow.click();
  await page.getByRole("button", { name: "Record a voice message" }).focus();
  await page.keyboard.press("Enter");
  caption("Recording: a sentence, six seconds of background noise without speech, the sentence again.");
  await page.getByRole("timer", { name: "Recording time" }).waitFor({ timeout: 15_000 });
  await page.waitForTimeout(13_500);
  const timer = await page.getByRole("timer", { name: "Recording time" }).textContent();
  caption(`Before: the recording is ${timer} long. One tap on Send, no extra step.`);
  await checkpoint("recording");
  await page.getByRole("button", { name: "Send", exact: true }).click();
  const status = page.getByRole("status").filter({ hasText: "Removing pauses…" });
  await expect(status).toBeVisible();
  caption("The composer shows “Removing pauses…” while the recording is processed.");
  await checkpoint("processing");
  const sent = page.getByRole("log", { name: "Messages" }).locator(".cf-voice").last();
  await expect(sent.getByRole("button", { name: "Play voice message" })).toBeVisible({ timeout: 30_000 });
  await expect(status).toHaveCount(0);
  await expect(sent.getByText(/pauses removed/i)).toHaveCount(0);
  const length = await sent.locator(".cf-time").textContent();
  caption(`The shortened recording is sent at ${length}. The processing status clears.`);
  await page.waitForTimeout(1_200);
  await checkpoint("sent");
  const listen = await armAudio("audio[data-voice-player]");
  await sent.getByRole("button", { name: "Play voice message" }).click();
  caption("Listen: both sentences are complete; the six-second gap is half a second.");
  await listen();
  // The transcript label (Marco's third point): a voice message with a transcript.
  await page.goto(new URL("/dev/preview/ChatFiles?chrome=0&variant=pausesRemoved", page.url()).href);
  await page.locator(".cf-transcript-label").waitFor();
  await expect(page.getByText(/pauses removed/i)).toHaveCount(0);
  caption("The recipient sees the voice player and the transcript labelled “Transcribed on device:”.");
  await page.waitForTimeout(1_500);
  await checkpoint("bubble");
}
