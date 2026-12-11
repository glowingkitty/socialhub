// Marco, 5 Dec 2026 (docs/specs/chat-files.md "Voice messages"): hold the microphone to record,
// release sends, slide left cancels, slide up locks; a tap starts hands-free; the waveform
// fits the bubble. Recorded with real pointer motion (the mouse works like a finger).
const pause = (page, ms) => page.waitForTimeout(ms);

/** Press the microphone (and keep holding); returns where. */
export async function pressMic(page) {
  const box = await page.getByRole("button", { name: "Record a voice message" }).boundingBox();
  const at = { x: box.x + box.width / 2, y: box.y + box.height / 2 };
  await page.mouse.move(at.x, at.y);
  await page.mouse.down();
  await page.getByRole("timer", { name: "Recording time" }).waitFor();
  return at;
}
/** Press and slide up past the lock: a hands-free recording. */
export async function recordHandsFree(page) {
  const at = await pressMic(page);
  await page.mouse.move(at.x, at.y - 120, { steps: 14 });
  await page.mouse.up();
}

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
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const log = page.getByRole("log", { name: "Messages" });
  await log.waitFor();

  caption("A quick tap starts hands-free recording");
  await page.getByRole("button", { name: "Record a voice message" }).click();
  await pause(page, 1600);
  await checkpoint?.("tap-hint");
  await page.getByRole("button", { name: "Cancel recording" }).click();

  caption("Hold to record: slide left to cancel, up to lock");
  let at = await pressMic(page);
  await pause(page, 1800);
  await checkpoint?.("holding");
  caption("Let go: it is sent");
  await page.mouse.up();
  await log.locator(".cf-voice").last().waitFor();
  await pause(page, 1400);
  await checkpoint?.("sent");

  caption("Slide left: cancelled, nothing sent");
  at = await pressMic(page);
  await pause(page, 900);
  await page.mouse.move(at.x - 150, at.y, { steps: 18 });
  await page.mouse.up();
  await pause(page, 1200);

  caption("Slide up: locked, hands-free with cancel, pause and Send");
  at = await pressMic(page);
  await pause(page, 700);
  await page.mouse.move(at.x, at.y - 60, { steps: 8 });
  await pause(page, 400);
  await checkpoint?.("lock-near");
  await page.mouse.move(at.x, at.y - 120, { steps: 8 });
  await page.mouse.up();
  await pause(page, 2200);
  await checkpoint?.("locked");
  await page.getByRole("button", { name: "Send", exact: true }).click();
  await pause(page, 1500);

  caption("Every voice message shows its whole waveform");
  await log.locator(".cf-voice").last().getByRole("button", { name: "Play voice message" }).click();
  await pause(page, 1600);
  await checkpoint?.("waveform");
}
