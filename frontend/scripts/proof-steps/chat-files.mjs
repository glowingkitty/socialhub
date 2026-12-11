// Marco, 29 Nov 2026 (docs/specs/chat-files.md): voice messages and any file in chats.
import { recordHandsFree } from "./voice-hold.mjs";
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
  // A synthetic microphone (an oscillator), as in the tests.
  await page.addInitScript(() => {
    navigator.mediaDevices.getUserMedia = async () => {
      const ctx = new AudioContext(); const osc = ctx.createOscillator(); const gain = ctx.createGain();
      const lfo = ctx.createOscillator(); const depth = ctx.createGain();
      osc.frequency.value = 220; lfo.frequency.value = 2; depth.gain.value = 0.5; gain.gain.value = 0.5;
      lfo.connect(depth).connect(gain.gain); const dest = ctx.createMediaStreamDestination(); osc.connect(gain).connect(dest); osc.start(); lfo.start();
      return dest.stream;
    };
  });
  await page.reload();
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const log = page.getByRole("log", { name: "Messages" });
  await log.waitFor();
  caption("The microphone sits right of the sticker button");
  await pause(page, 1200);
  await recordHandsFree(page); // press and slide up to lock (voice-hold.mjs)
  caption("Recording: live level and time; Stop or the bin");
  await pause(page, 2600);
  await checkpoint?.("recording");
  await page.getByRole("button", { name: "Pause recording" }).click();
  await page.getByRole("button", { name: "Play recording" }).waitFor({ timeout: 10_000 });
  caption("A preview with the waveform from this device, then Send");
  await pause(page, 1500);
  await page.getByRole("button", { name: "Send", exact: true }).click();
  const voice = log.locator(".cf-voice").last();
  await voice.waitFor();
  caption("The voice message: play, scrub on the waveform, time and speed");
  await voice.getByRole("button", { name: "Play voice message" }).click();
  await pause(page, 1400);
  await voice.getByRole("button", { name: /Playback speed/ }).click();
  await pause(page, 900);
  await checkpoint?.("voice");
  caption("Any file up to 100 MB: icon, name, size");
  const pdf = Buffer.from("%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj 2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj 3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 200 200]>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF");
  await page.getByLabel("Choose an attachment").setInputFiles([
    { name: "Workshop plan.pdf", mimeType: "application/pdf", buffer: pdf },
    { name: "install.sh", mimeType: "text/x-sh", buffer: Buffer.from("#!/bin/sh\necho hi\n") },
  ]);
  await pause(page, 1000);
  await page.getByRole("button", { name: "Send", exact: true }).click();
  await log.locator(".cf-file").nth(1).waitFor();
  await pause(page, 1200);
  await checkpoint?.("files");
  caption("A script asks first: SocialHub can't check encrypted files");
  await log.getByRole("button", { name: "Download install.sh", exact: true }).click();
  await pause(page, 1800);
  await checkpoint?.("warning");
  await page.getByRole("alertdialog").getByRole("button", { name: "Cancel" }).click();
  caption("A PDF opens in the full-screen viewer");
  await log.getByRole("button", { name: /^Open Workshop plan\.pdf/ }).click();
  await pause(page, 1800);
  await checkpoint?.("pdf");
  await page.keyboard.press("Escape");
  await pause(page, 600);
}
