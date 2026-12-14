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
  await page.getByRole("button", { name: "Send", exact: true }).click();
  const note = page.locator(".voice-shortened [role=status]");
  const toggle = page.locator(".voice-shortened-switch");
  await expect(note).toHaveText(/^Shortened from/, { timeout: 30_000 });
  caption(`Send stops at a preview: ${await note.textContent()}. Nothing has been sent yet.`);
  await checkpoint("shortened-preview");
  const play = page.getByRole("button", { name: "Play recording" });

  await toggle.click();
  await expect(note).toHaveText(/^Original length/);
  caption("Before: the original recording, with the long noisy pause.");
  await checkpoint("original");
  const before = await armAudio(".message-composer audio, [data-component='MessageComposer'] audio");
  await play.click();
  await before();

  await toggle.click();
  await expect(note).toHaveText(/^Shortened from/);
  caption("After: the same recording shortened on this device. Speech is untouched; the pause is half a second.");
  const after = await armAudio(".message-composer audio, [data-component='MessageComposer'] audio");
  await play.click();
  await after();
  await page.getByRole("button", { name: "Send", exact: true }).click();
  const sent = page.getByRole("log", { name: "Messages" }).locator(".cf-voice").last();
  await sent.waitFor();
  caption("The shorter file is what gets sent, so upload and download are smaller.");
  await page.waitForTimeout(1_200);
  await checkpoint("sent");
  // The transcript label (Marco's third point): a voice message with a transcript.
  await page.goto(new URL("/dev/preview/ChatFiles?chrome=0&variant=pauses", page.url()).href);
  await page.locator(".cf-transcript-label").waitFor();
  caption("Transcripts now start with a small grey label: “Transcribed on device:”.");
  await page.waitForTimeout(1_500);
  await checkpoint("transcript-label");
}
