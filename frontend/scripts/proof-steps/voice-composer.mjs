import { recordHandsFree } from "./voice-hold.mjs";

export default async function steps(page, { caption, checkpoint, armAudio, device }) {
  await page.addInitScript(() => {
    navigator.mediaDevices.getUserMedia = async () => {
      const context = new AudioContext();
      const tone = context.createOscillator();
      tone.frequency.value = 220;
      const gain = context.createGain();
      gain.gain.value = 0.1;
      const output = context.createMediaStreamDestination();
      tone.connect(gain).connect(output);
      tone.start();
      return output.stream;
    };
  });
  await page.reload();
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const button = (name) => page.getByRole("button", { name, exact: true });
  const dismiss = button("Not now");
  if (await dismiss.isVisible()) await dismiss.click();
  const mic = button("Record a voice message");
  await mic.waitFor();
  await checkpoint("ready");
  if (device === "phone") await mic.tap();
  else await mic.click();
  await page.getByText("Tap to record, hold to talk").waitFor();
  caption("Tap the mic once to record hands-free.");
  await checkpoint("tap-hint");
  await page.waitForTimeout(1700);
  await button("Pause recording").click();
  const capture = await armAudio(".voice-strip audio");
  await button("Play recording").click();
  await button("Pause playback").waitFor();
  caption("Pause the recording and listen before sending.");
  await checkpoint("paused");
  await capture();
  await button("Resume recording").click();
  caption("Resume to add to the same recording.");
  await page.waitForTimeout(1600);
  await button("Send").click();
  await page.getByRole("log", { name: "Messages" }).locator(".cf-voice").last().waitFor();
  caption("The voice message appears in the chat.");
  await checkpoint("sent");
  await page.waitForTimeout(1000);
  await recordHandsFree(page);
  await button("Pause recording").waitFor();
  caption("Hold and slide up for the same hands-free controls.");
  await page.waitForTimeout(900);
  await checkpoint("locked");
  await button("Cancel recording").click();
  await mic.waitFor();
  caption("Tap the trash button to discard the recording.");
}
