// Proof steps for "Leave a message" and the call sounds (Marco, 12 Dec 2026; docs/specs/calls.md):
// a voice call nobody answers rings back (425 Hz, recorded with the video), after 5 seconds offers
// "Leave a voice message", which ends the call and records in the chat; a busy video call plays the
// busy tone and offers "Leave a video message" (front camera, tap to record, then the
// preview). Run with --fake-camera and a base URL carrying ?callAnswer=never.
const pause = (page, ms) => page.waitForTimeout(ms);

export default async function steps(page, { caption, checkpoint, armWebAudio }) {
  // Each page load gets its own recording of the call sounds (a reload ends the previous one).
  let stopAudio = armWebAudio ? await armWebAudio() : null;
  const reload = async (from, to) => {
    await stopAudio?.();
    await page.goto(page.url().replace(from, to));
    stopAudio = armWebAudio ? await armWebAudio() : null;
  };
  const openLena = async () => {
    // After a reload the app may already show the chat.
    const callButton = page.getByRole("button", { name: "Call Lena" });
    if (!(await callButton.waitFor({ timeout: 2000 }).then(() => true, () => false))) {
      await page.getByRole("button", { name: /^Open conversation with Lena(,|$)/ }).first().click();
    }
    await page.getByRole("log", { name: "Messages" }).waitFor();
    // The "Get notified when Lena replies" card covers the header at first.
    const notNow = page.getByRole("button", { name: "Not now", exact: true }).first();
    if (await notNow.waitFor({ timeout: 2500 }).then(() => true, () => false)) await notNow.click();
  };
  await openLena();
  caption("Calling Lena: you hear the ringing tone right away");
  await page.getByRole("button", { name: "Call Lena" }).click();
  await pause(page, 3500);
  caption("Nobody answers: after 5 seconds, Leave a voice message");
  const voice = page.getByRole("button", { name: "Leave a voice message" });
  await voice.waitFor({ timeout: 6000 });
  await pause(page, 1000);
  await checkpoint?.("voice-offer");
  await voice.click();
  caption("The call ends and the recorder starts at once (pause, resume, cancel, send)");
  await page.getByRole("timer", { name: "Recording time" }).waitFor({ timeout: 10_000 });
  await pause(page, 1200);
  await checkpoint?.("recording");
  await page.getByRole("button", { name: "Pause recording" }).click();
  await pause(page, 500);
  await page.getByRole("button", { name: "Cancel recording" }).click();

  caption("A video call to someone who is busy: busy tone, then Leave a video message");
  await reload("callAnswer=never", "callAnswer=busy");
  await openLena();
  await page.getByRole("button", { name: "Call Lena" }).click({ button: "right" });
  const video = page.getByRole("button", { name: "Leave a video message" });
  await video.waitFor({ timeout: 10_000 });
  await pause(page, 1200);
  await checkpoint?.("video-offer");
  await video.click();
  const camera = page.getByRole("dialog", { name: "Camera" });
  const start = camera.getByRole("button", { name: "Start recording" });
  await start.waitFor();
  caption("Tap Record to capture up to 60 seconds");
  await start.click();
  await camera.getByRole("timer", { name: "Recording time" }).waitFor({ timeout: 15_000 });
  await pause(page, 2200);
  await checkpoint?.("video-recording");
  await camera.getByRole("button", { name: "Stop recording" }).click();
  const useVideo = camera.getByRole("button", { name: "Use video" });
  await useVideo.waitFor();
  await page.waitForFunction(() => document.querySelector("video.chat-camera-review")?.readyState >= 2);
  caption("Preview the clip, retake it, or use it");
  await pause(page, 1900);
  await checkpoint?.("video-review");
  await useVideo.click();
  const composer = page.getByRole("dialog", { name: "Send to Lena" });
  await composer.getByLabel("Video preview").waitFor({ timeout: 15_000 });
  caption("Send the video to the chat");
  await pause(page, 1600);
  await checkpoint?.("video-preview");
  await composer.getByRole("button", { name: "Send", exact: true }).click();
  await page.getByRole("log", { name: "Messages" }).getByRole("button", { name: /^Open video/ }).last().waitFor();
  caption("The recorded video appears in the chat");
  await pause(page, 1800);
  await checkpoint?.("video-sent");

  caption("An answered call: ringing, then a soft chime when it connects");
  await reload("callAnswer=busy", "callAnswer=answer");
  await openLena();
  await page.getByRole("button", { name: "Call Lena" }).click();
  await page.getByRole("dialog", { name: "Call with Lena" }).getByRole("status").filter({ hasText: /^0:0\d$/ }).waitFor({ timeout: 10_000 });
  await pause(page, 2500);
  await page.getByRole("button", { name: "End call" }).click();
  await pause(page, 1500);
  await stopAudio?.();
}
