import { expect, test } from "@playwright/test";
import { readFile } from "node:fs/promises";
import { documentFiles, svgFile } from "../fixtures/document-attachments.mjs";

test("document previews survive a reload and the SVG stays rasterized", async ({ page }) => {
  const unexpected: string[] = [];
  await page.route("https://invalid.example/**", (route) => {
    unexpected.push(route.request().url());
    return route.abort();
  });
  const conversation = page.getByRole("button", { name: /^Open conversation with Christopher/ }).first();
  const log = page.getByRole("log", { name: "Messages" });
  await page.goto("/#chats");
  await conversation.click();
  await page.getByLabel("Choose an attachment").setInputFiles([...documentFiles, svgFile]);
  const composer = page.getByRole("dialog", { name: /^Send to/ });
  await expect(composer.getByRole("img", { name: "Photo preview" })).toBeVisible();
  expect(await composer.locator("img").first().evaluate(async (img: HTMLImageElement) => (await fetch(img.src)).headers.get("content-type"))).toBe("image/png");
  await composer.getByRole("button", { name: "Send", exact: true }).click();
  await expect(log.locator(".cf-document-thumb")).toHaveCount(3);
  await page.goto("/#people");
  await page.reload();
  await page.goto("/#chats");
  await conversation.click();
  await expect(log.locator(".cf-document-thumb")).toHaveCount(3);

  const viewer = page.getByRole("dialog", { name: "Fullscreen chat media" });
  for (const { name } of documentFiles.slice(1)) {
    await log.getByRole("button", { name: new RegExp(`^Open ${name}`) }).click();
    await expect(viewer.getByRole("img", { name: `Preview of ${name}` })).toBeVisible();
    await viewer.getByRole("button", { name: "Close fullscreen media" }).click();
    await expect(viewer).toHaveCount(0);
  }
  await log.locator(".cm-grid .cm-tile").last().click();
  await expect(viewer.getByRole("img", { name: /Workshop sign/ })).toBeVisible();
  const pending = page.waitForEvent("download");
  await viewer.getByRole("button", { name: "Download", exact: true }).click();
  const download = await pending;
  expect(download.suggestedFilename()).toMatch(/Workshop sign\.(webp|png)$/);
  const bytes = await readFile(await download.path());
  expect(bytes.includes(Buffer.from("<svg"))).toBe(false);
  expect(unexpected).toHaveLength(0);
});
