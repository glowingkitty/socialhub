// Proof: a voice recording keeps running while you move around the app (docs/specs/chat-files.md
// "Recording while you move around"). Also the web reference for the Apple `voice-pill` screenshot.
import { recordHandsFree } from "./voice-hold.mjs";
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint }) {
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
  const nav = page.getByRole("navigation", { name: "Main navigation" });
  const openChat = async (name) => {
    await nav.getByRole("link", { name: "Chats", exact: true }).click();
    await page.getByRole("button", { name }).first().click();
    await page.getByRole("log", { name: "Messages" }).waitFor();
  };
  await openChat(/^Open conversation with Christopher/);
  caption("Start a voice message in Christopher's chat");
  await recordHandsFree(page); // press and slide up to lock (voice-hold.mjs)
  await pause(page, 1600);
  caption("Open another chat: the recording keeps running, the pill shows it");
  await openChat(/^Open conversation with Friday Makers, group/);
  await pause(page, 1400);
  caption("Posts, People, Events: the pill stays on top, the time keeps going");
  await nav.getByRole("link", { name: "Posts", exact: true }).click();
  await pause(page, 1400);
  await nav.getByRole("link", { name: "People", exact: true }).click();
  await pause(page, 1000);
  await checkpoint?.("pill");
  await page.mouse.wheel(0, 500);
  await pause(page, 900);
  await nav.getByRole("link", { name: "Events", exact: true }).click();
  await pause(page, 1200);
  caption("Tap the pill: back to Christopher, still recording");
  await page.getByRole("button", { name: /^Back to the recording for Christopher/ }).click();
  await pause(page, 1500);
  await checkpoint?.("back");
  caption("A call waits until the voice message is finished");
  await page.getByRole("button", { name: "Voice call with Christopher" }).click();
  await pause(page, 1500);
  await checkpoint?.("finish-first");
  await page.getByRole("alertdialog").getByRole("button", { name: "OK" }).click();
  caption("Stop: the whole recording, ready to send");
  await page.getByRole("button", { name: "Stop recording" }).click();
  await page.getByRole("button", { name: "Play recording" }).waitFor({ timeout: 10_000 });
  await pause(page, 1000);
  await page.getByRole("button", { name: "Send", exact: true }).click();
  await pause(page, 1500);
  await checkpoint?.("sent");
}
