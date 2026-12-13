import { expect } from "@playwright/test";

export default async function steps(page, { caption, checkpoint, armAudio }) {
  const play = page.getByRole("button", { name: "Play voice message" });
  const pauses = page.getByRole("button", { name: "Skip pauses" });
  const waveform = page.getByRole("slider", { name: "Voice message position" });
  await play.click();
  await expect(pauses).toHaveAttribute("aria-pressed", "true");
  await pauses.click();
  await waveform.press("Home");
  await expect(waveform).toHaveAttribute("aria-valuemax", "10");
  await checkpoint("original");
  caption("Original recording: listen for the six-second gap between the first two sounds.");
  const original = await armAudio(".cf-voice audio");
  await play.click();
  await original();
  await pauses.click();
  await expect(waveform).toHaveAttribute("aria-valuemax", "5");
  await checkpoint("pauses-skipped");
  caption("Pauses skipped: the long gap is half a second. The one-second pause stays audible.");
  const compact = await armAudio(".cf-voice audio");
  await play.click();
  await compact();
}
