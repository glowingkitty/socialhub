// Marco, 5 Dec 2026 (docs/specs/chat-files.md "Playback"; like Telegram): the played part of the
// waveform lights up smoothly, tapping the waveform jumps there, and consecutive voice messages
// from the same sender play one after another without a tap. Real pointer input, real audio.
import { pressMic } from "./voice-hold.mjs";

const pause = (page, ms) => page.waitForTimeout(ms);

async function sendVoice(page, ms) {
  await pressMic(page);
  await pause(page, ms);
  await page.mouse.up();
}

export default async function steps(page, { caption, checkpoint }) {
  await page.addInitScript(() => {
    navigator.mediaDevices.getUserMedia = async () => {
      const ctx = new AudioContext(); const osc = ctx.createOscillator(); const gain = ctx.createGain();
      const lfo = ctx.createOscillator(); const depth = ctx.createGain();
      osc.frequency.value = 196; lfo.frequency.value = 1.6; depth.gain.value = 0.5; gain.gain.value = 0.5;
      lfo.connect(depth).connect(gain.gain); const dest = ctx.createMediaStreamDestination(); osc.connect(gain).connect(dest); osc.start(); lfo.start();
      return dest.stream;
    };
  });
  await page.reload();
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const log = page.getByRole("log", { name: "Messages" });
  await log.waitFor();
  const voices = log.locator(".cf-voice");
  const before = await voices.count();
  // The chat slides in and scrolls to the newest message first.
  await pause(page, 1200);

  caption("Two voice messages in a row");
  await sendVoice(page, 2600);
  await voices.nth(before).waitFor();
  await sendVoice(page, 2600);
  await voices.nth(before + 1).waitFor();
  await pause(page, 900);

  caption("Play the first: the played part lights up smoothly");
  await voices.nth(before).getByRole("button", { name: "Play voice message" }).click();
  await pause(page, 1300);
  await checkpoint?.("progress");
  caption("It ends: the next one from the same sender plays by itself");
  await voices.nth(before + 1).getByRole("button", { name: "Pause voice message" }).waitFor({ timeout: 10_000 });
  await pause(page, 900);
  await checkpoint?.("autoplay");
  await voices.nth(before + 1).getByRole("button", { name: "Play voice message" }).waitFor({ timeout: 10_000 });

  caption("Tap the waveform to jump");
  const wave = voices.nth(before).getByRole("slider", { name: "Voice message position" });
  const box = await wave.boundingBox();
  await page.mouse.click(box.x + box.width * 0.7, box.y + box.height / 2);
  await pause(page, 1200);
  await checkpoint?.("seek");
}
