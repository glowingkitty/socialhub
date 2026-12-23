// Proof: "Transcribe here" makes a rough transcript with the real Whistle WASM and model in the
// browser (Marco, 7 Dec 2026; docs/specs/voice-transcription.md "Web"). The voice message is a
// synthetic speech clip from whistle-rust's test data (macOS `say`), fetched by scripts/e2b/suite.sh
// for this run only (SOCIALHUB_PROOF_SPEECH); it is never committed.
import { readFileSync } from "node:fs";
import { execFileSync } from "node:child_process";

export async function voiceWhistleProof(page, { caption, checkpoint, armAudio }) {
  const clip = process.env.SOCIALHUB_PROOF_SPEECH;
  if (!clip) throw new Error("SOCIALHUB_PROOF_SPEECH: the speech clip is missing (run through scripts/e2b.sh proof)");
  // Give the real first download a visible loading interval on fast sandbox connections.
  await page.route("**/models/whistle/whistle.cact", async route => {
    await new Promise(resolve => setTimeout(resolve, 750));
    await route.continue();
  });
  await page.route("**/dev/proof-speech.wav", (route) => route.fulfill({ body: readFileSync(clip), contentType: "audio/wav" }));
  await page.goto(new URL("/dev/preview/ChatFiles?chrome=0&variant=speech", page.url()).href);
  await page.getByRole("button", { name: "Transcribe here" }).waitFor();
  await page.evaluate(() => document.fonts.ready);
  caption("No transcript yet: Transcribe here makes a rough one in this browser");
  await page.waitForTimeout(1200);
  await checkpoint("offer");
  await page.getByRole("button", { name: "Transcribe here" }).click();
  await page.getByText("Transcribing…", { exact: true }).waitFor();
  caption("On first use, Whistle downloads automatically while the message shows Transcribing…");
  await checkpoint("transcribing");
  await page.getByText("Rough transcript").waitFor({ timeout: 180_000 });
  caption("The transcript is marked as a rough browser transcription.");
  await page.waitForTimeout(1500);
  await checkpoint("rough");
  const voiceAudio = await armAudio("audio[data-voice-player]");
  await page.getByRole("button", { name: "Play voice message" }).click();
  const spoken = page.getByLabel("Transcript").locator('[data-spoken="true"]').first();
  await spoken.waitFor();
  caption("The transcript highlights words as they are spoken.");
  await checkpoint("spoken-word");
  await voiceAudio();
  return clip;
}

export default async (page, proof) => {
  const { caption, checkpoint, armAudio } = proof;
  const clip = await voiceWhistleProof(page, proof);
  const video = execFileSync("ffmpeg", ["-loglevel", "error", "-f", "lavfi", "-i", "color=c=0x304459:s=480x270:r=24",
    "-i", clip, "-shortest", "-codec:v", "libx264", "-pix_fmt", "yuv420p", "-codec:a", "aac",
    "-movflags", "frag_keyframe+empty_moov", "-f", "mp4", "pipe:1"]);
  await page.route("**/dev/proof-post-speech.mp4", (route) => route.fulfill({ body: video, contentType: "video/mp4" }));
  await page.goto(new URL("/dev/preview/PostMediaViewer?chrome=0&variant=speech", page.url()).href);
  await page.getByRole("button", { name: "Show subtitles" }).click();
  await page.getByRole("button", { name: "Hide subtitles" }).waitFor();
  const playVideo = page.getByRole("button", { name: "Play video" });
  const pauseVideo = page.getByRole("button", { name: "Pause video" });
  if (await pauseVideo.isVisible()) await pauseVideo.click();
  const unmute = page.getByRole("button", { name: "Unmute video" });
  if (await unmute.isVisible()) await unmute.click();
  await page.getByLabel("Video progress").fill("0");
  const postAudio = await armAudio(".viewer-media video");
  await playVideo.click();
  await page.getByLabel("Spoken words").locator("mark").waitFor();
  caption("The post video uses the same on-device word timing.");
  await checkpoint("post-spoken-word");
  await postAudio();
  await page.goto(new URL("/dev/preview/StorageSettings?chrome=0", page.url()).href);
  await page.getByTestId("downloaded-models-row").click();
  const models = page.getByRole("dialog", { name: "On-device models" });
  const remove = models.getByRole("button", { name: "Delete Whistle transcription" });
  await models.getByText("16.92 MB").waitFor();
  await models.scrollIntoViewIfNeeded();
  caption("Storage shows the downloaded Whistle model and its size.");
  await checkpoint("downloaded-models");
  await page.waitForTimeout(1700); // Keep the installed row legible in the recording.
  await remove.click();
  await remove.waitFor({ state: "hidden" });
  caption("Deleting Whistle frees its cached model.");
  await checkpoint("model-deleted");
  await page.waitForTimeout(1400);
};
