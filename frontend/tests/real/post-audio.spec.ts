import { expect, test } from "@playwright/test";
import { account, cliDevice, signUp } from "./backend";
import { proofCaptions } from "./proof";

test("recorded post audio survives reload and is published through the encrypted media path", async ({ page }, info) => {
  test.setTimeout(150_000);
  await page.addInitScript(() => {
    const nativeMic = navigator.mediaDevices.getUserMedia.bind(navigator.mediaDevices);
    navigator.mediaDevices.getUserMedia = async (constraints) => {
      if (!constraints?.audio) return nativeMic(constraints);
      const context = new AudioContext();
      const oscillator = context.createOscillator();
      const stream = context.createMediaStreamDestination();
      oscillator.connect(stream);
      oscillator.start();
      return stream.stream;
    };
    window.__socialhubRoughTranscript = async () => ({ text: "The seedlings are ready.", language: "en" });
  });

  const member = account("postclip");
  await signUp(page, member);
  const cli = cliDevice();
  await cli.login(member.email);
  cli.run(["development-entitlement"]);
  await page.goto("/#posts");
  const captions = proofCaptions(info);
  captions.begin();
  const composer = page.locator("[data-post-composer]");
  await composer.getByRole("button", { name: "More", exact: true }).click();
  await page.getByRole("menuitem", { name: "Record audio clip" }).click();
  const recorder = page.getByRole("dialog", { name: "Record audio clip" });
  await recorder.getByRole("button", { name: "Start recording" }).click();
  await expect(recorder).toContainText("0:02");
  await recorder.getByRole("button", { name: "Stop recording" }).click();
  const transcript = composer.getByRole("textbox", { name: "Transcript" });
  await expect(transcript).toHaveValue("The seedlings are ready.");
  captions.endStep("Record a clip and review its editable transcript.");
  await expect(composer.getByRole("checkbox", { name: "Include audio" })).toBeChecked();
  await expect.poll(() => page.evaluate(async () => new Promise<boolean>((resolve) => {
    const db = indexedDB.open("socialhub-post-draft");
    db.onsuccess = () => {
      const connection = db.result;
      const read = connection.transaction("drafts").objectStore("drafts").get("current");
      read.onsuccess = () => { resolve(!!read.result?.audio?.bytes); connection.close(); };
    };
    db.onerror = () => resolve(false);
  }))).toBe(true);
  await page.reload();
  await expect(transcript).toHaveValue("The seedlings are ready.");
  captions.endStep("The recording and transcript return after reloading the draft.");

  const bodies: Buffer[] = [];
  page.on("request", (request) => {
    const body = request.postDataBuffer();
    if (body && request.url().includes("/api/")) bodies.push(body);
  });
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  const player = page.locator(".post-audio").filter({ hasText: "The seedlings are ready." }).first();
  await expect(player.getByRole("button", { name: "Play audio clip" })).toBeVisible({ timeout: 30_000 });
  await player.getByRole("button", { name: "Play audio clip" }).click();
  await expect(player.getByRole("button", { name: "Pause audio clip" })).toBeVisible();
  expect(bodies.some((body) => body.includes("The seedlings are ready."))).toBe(false);
  expect(bodies.some((body) => body.includes("RIFF"))).toBe(false);
  captions.endStep("The feed plays the clip after a tap. The media and transcript travel encrypted.");
  await page.screenshot({ path: info.outputPath("post-audio-playback.png") });
  await captions.save();
});
