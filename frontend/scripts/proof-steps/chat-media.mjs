// Proof steps for photos and videos in chats (used by proof-capture.mjs,
// docs/specs/chat-media.md): attach two photos and a video, the bubble at its final size with the
// blurred preview, thumbnails, duration; the full-screen viewer, moving to the next item, Download.
import { readFile } from "node:fs/promises";

const pause = (page, ms) => page.waitForTimeout(ms);

async function photo(page, name, width, height, from, to) {
  const data = await page.evaluate(({ width, height, from, to }) => {
    const canvas = Object.assign(document.createElement("canvas"), { width, height });
    const c = canvas.getContext("2d");
    const g = c.createLinearGradient(0, 0, width, height);
    g.addColorStop(0, from);
    g.addColorStop(1, to);
    c.fillStyle = g;
    c.fillRect(0, 0, width, height);
    c.fillStyle = "#ffffffaa";
    c.beginPath();
    c.arc(width * 0.7, height * 0.3, Math.min(width, height) * 0.12, 0, 7);
    c.fill();
    c.fillStyle = "#00000033";
    c.fillRect(0, height * 0.72, width, height * 0.28);
    return canvas.toDataURL("image/jpeg", 0.9).split(",")[1];
  }, { width, height, from, to });
  return { name, mimeType: "image/jpeg", buffer: Buffer.from(data, "base64") };
}

export default async function steps(page, { caption, checkpoint }) {
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  await page.getByRole("log", { name: "Messages" }).waitFor();
  caption("Attach photos and a video from the device.");
  const files = [
    await photo(page, "harbour.jpg", 1600, 1200, "#ae5136", "#f2dfd2"),
    await photo(page, "tower.jpg", 900, 1600, "#167b80", "#d0ece8"),
    { name: "clip.mp4", mimeType: "video/mp4", buffer: await readFile(new URL("../../tests/fixtures/video/h264.mp4", import.meta.url)) },
  ];
  await page.getByLabel("Choose an attachment").setInputFiles(files);
  const composer = page.getByRole("dialog", { name: "Send to Christopher" });
  await composer.getByText("Kept in the chat", { exact: true }).waitFor();
  await composer.getByRole("button", { name: "Preview attachment 2" }).click();
  await composer.getByRole("textbox", { name: "Caption" }).pressSequentially("From the harbour walk", { delay: 40 });
  caption("The selected photo and caption are ready to send.");
  await checkpoint?.("composer");
  await composer.getByRole("button", { name: "Send", exact: true }).click();
  const grid = page.getByRole("log", { name: "Messages" }).locator(".cm-grid").last();
  await grid.locator(".cm-tile[data-state=ready]").nth(2).waitFor({ timeout: 60_000 });
  caption("Thumbnails at their final size, the video with play icon and duration");
  await pause(page, 1600);
  await checkpoint?.("bubble");
  await grid.getByRole("button", { name: /^Open photo 1 of 3/ }).click();
  const viewer = page.getByRole("dialog", { name: "Fullscreen chat media" });
  caption("Full screen like posts: zoom, move between photos and videos, Download");
  await pause(page, 1500);
  await checkpoint?.("viewer");
  await viewer.getByRole("button", { name: "Next media" }).click();
  await pause(page, 1200);
  await viewer.getByRole("button", { name: "Next media" }).click();
  const player = viewer.locator("video");
  await viewer.getByRole("button", { name: "Pause video" }).waitFor();
  await viewer.locator("video[data-ready]").waitFor();
  await page.waitForFunction(() => {
    const video = document.querySelector(".chat-media-viewer video");
    return video?.loop && video.muted && video.currentTime > 0;
  });
  caption("The video starts muted and loops.");
  await pause(page, 1800);
  await checkpoint?.("video");
  await viewer.getByRole("button", { name: "Unmute video" }).click();
  if (await player.evaluate((video) => video.muted)) throw new Error("Chat video is still muted.");
  await viewer.getByRole("button", { name: "Mute video" }).click();
  await page.keyboard.press("Escape");
  await pause(page, 900);
}
