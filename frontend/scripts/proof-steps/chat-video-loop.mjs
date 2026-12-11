import { readFile } from "node:fs/promises";

export default async function steps(page, { caption, checkpoint }) {
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  const messages = page.getByRole("log", { name: "Messages" });
  await messages.waitFor();
  const file = await readFile(new URL("../../tests/fixtures/video/h264.mp4", import.meta.url));
  await page.getByLabel("Choose an attachment").setInputFiles({ name: "clip.mp4", mimeType: "video/mp4", buffer: file });
  const composer = page.getByRole("dialog", { name: "Send to Christopher" });
  await composer.getByRole("textbox", { name: "Caption" }).fill("A short video from the walk.");
  await composer.getByRole("button", { name: "Send", exact: true }).click();
  const tile = messages.getByRole("button", { name: /^Open video/ }).and(messages.locator(".cm-tile[data-state=ready]"));
  const inline = tile.last().locator(".cm-inline-video video.playing");
  await inline.waitFor();
  const dismiss = page.getByRole("button", { name: "Not now", exact: true });
  if (await dismiss.isVisible()) await dismiss.click();
  caption("The video starts playing silently inside the chat bubble.");
  await checkpoint("inline-playing");
  await page.waitForFunction(() => {
    const player = document.querySelector(".cm-inline-video video.playing");
    return player && player.duration > 0 && player.currentTime > player.duration / 2;
  });
  await page.waitForFunction(() => {
    const player = document.querySelector(".cm-inline-video video.playing");
    return player && player.currentTime < player.duration / 4;
  });
  await tile.last().click();

  const viewer = page.getByRole("dialog", { name: "Fullscreen chat media" });
  const video = viewer.locator("video[data-ready]");
  await video.waitFor();
  await viewer.getByRole("button", { name: "Pause video" }).waitFor();
  await page.waitForFunction(() => {
    const video = document.querySelector(".chat-media-viewer video");
    return video && video.loop && video.muted && video.currentTime > 0;
  });
  caption("The chat video starts muted and loops.");
  // Leave the short clip in view through one full loop for the recording.
  await page.waitForTimeout(2200);
  await checkpoint("playing");
}
