import { expect, test } from "@playwright/test";
import { readFile } from "node:fs/promises";
import { documentFiles } from "../fixtures/document-attachments.mjs";
import { openLatestOwnPost } from "../latest-own-post";

test("post document opens a raster preview and downloads the named original", async ({ page }) => {
  await page.goto("/#posts");
  const composer = page.getByRole("form", { name: "Create a post" });
  await composer.locator("input[type=file][multiple]").setInputFiles(documentFiles[0]);
  await expect(composer.getByAltText("Photo preview")).toBeVisible();
  await composer.getByRole("textbox").fill("Workshop files");
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  await expect(page.locator("[data-pinned-post]")).toContainText("Workshop files");
  const viewer = await openLatestOwnPost(page);
  await expect(viewer.getByText("Workshop plan.pdf", { exact: true })).toBeVisible();
  await expect(viewer.locator("iframe, object, embed")).toHaveCount(0);
  const image = viewer.locator(".stage img:not(.viewer-neighbor)");
  expect(await image.evaluate(async (element: HTMLImageElement) => (await fetch(element.src)).headers.get("content-type"))).toBe("image/jpeg");
  const saved = page.waitForEvent("download");
  await viewer.getByRole("button", { name: "Download document" }).click();
  const file = await saved;
  expect(file.suggestedFilename()).toBe(documentFiles[0].name);
  expect(await readFile(await file.path())).toEqual(documentFiles[0].buffer);
});

test("posts and chats reject a document larger than 10 MB", async ({ page }) => {
  const size = 10 * 1024 * 1024 + 1;
  const file = { name: "Oversize.pdf", mimeType: "application/pdf", buffer: Buffer.alloc(size) };
  await page.goto("/#posts");
  const composer = page.getByRole("form", { name: "Create a post" });
  await composer.locator("input[type=file][multiple]").setInputFiles(file);
  await expect(composer.getByRole("alert")).toContainText("Documents can be up to 10 MB.");
  await page.goto("/#chats");
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  await page.getByLabel("Choose an attachment").setInputFiles(file);
  await expect(page.getByText(/Oversize.pdf.*Documents can be up to 10 MB/)).toBeVisible();
});
