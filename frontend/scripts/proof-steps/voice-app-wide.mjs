// Proof: a voice message keeps playing while you move around the app (Marco, 15 Dec 2026), with the
// mini-player above the tab bar outside its chat. Also the web reference for the Apple
// `voice-mini-player` screenshot (AppVoicePlayerUITests).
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
  await nav.getByRole("link", { name: "Chats", exact: true }).click();
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const log = page.getByRole("log", { name: "Messages" });
  await log.waitFor();
  const before = await log.locator(".cf-voice").count();
  caption("A voice message in Christopher's chat");
  // Hands-free, as keyboards start it: focus the microphone and press Enter.
  await page.getByRole("button", { name: "Record a voice message" }).focus();
  await page.keyboard.press("Enter");
  await pause(page, 1500);
  await checkpoint?.("recording");
  await page.getByRole("timer", { name: "Recording time" }).waitFor({ timeout: 10_000 });
  await pause(page, 8000);
  await page.getByRole("button", { name: "Send", exact: true }).click();
  await log.locator(".cf-voice").nth(before).waitFor({ timeout: 15_000 });
  await pause(page, 600);
  caption("Play it");
  await log.locator(".cf-voice").nth(before).getByRole("button", { name: "Play voice message" }).click();
  await pause(page, 1200);
  await checkpoint?.("playing-in-chat");
  caption("Switch to Posts: it keeps playing, the mini-player sits above the tab bar");
  await nav.getByRole("link", { name: "Posts", exact: true }).click();
  await pause(page, 1600);
  await checkpoint?.("mini-player-posts");
  await page.mouse.wheel(0, 600);
  await pause(page, 1200);
  caption("Pause and play from the mini-player");
  const mini = page.getByRole("group", { name: /^Playing / });
  await mini.getByRole("button", { name: "Pause", exact: true }).click();
  await pause(page, 900);
  await checkpoint?.("mini-player-paused");
  await mini.getByRole("button", { name: "Play", exact: true }).click();
  await pause(page, 900);
  caption("People: still playing");
  await nav.getByRole("link", { name: "People", exact: true }).click();
  await pause(page, 1400);
  caption("Tap it: back to the message in the chat, still playing");
  await mini.getByRole("button", { name: /^Back to the message from / }).click();
  await pause(page, 1800);
  await checkpoint?.("back-in-chat");
}
