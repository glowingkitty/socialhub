import { expect, test } from "@playwright/test";
import { readFile } from "node:fs/promises";
import { documentFiles } from "../fixtures/document-attachments.mjs";
import { openLatestOwnPost } from "../latest-own-post";

test("the Posts plus moves the same draft and attachment into a blurred sheet and back", async ({ page }) => {
  await page.goto("/#posts");
  const composer = page.getByRole("form", { name: "Create a post" });
  const field = composer.getByRole("textbox", { name: "Your post" });
  await field.fill("Workshop plans");
  const formNode = (await composer.elementHandle())!;
  await composer.locator("input[data-post-attachment]").setInputFiles(documentFiles[0]);

  // The floating + stays out of the way while the expanded composer is on screen; once the draft
  // is scrolled away it moves the same draft into the sheet.
  const create = page.getByRole("button", { name: "Create post", exact: true });
  await expect(composer.getByAltText("Photo preview")).toBeVisible();
  await expect(create).toBeHidden();
  await page.locator("#main-content").evaluate((main) => {
    let scroller: Element | null = main.querySelector(".posts-composer-slot");
    while (scroller && !(scroller.scrollHeight > scroller.clientHeight && /auto|scroll/.test(getComputedStyle(scroller).overflowY))) scroller = scroller.parentElement;
    (scroller ?? document.scrollingElement!).scrollBy(0, 4000);
  });
  await expect(composer).not.toBeInViewport();
  await create.click();
  const sheet = page.getByRole("dialog", { name: "Create post", exact: true });
  await expect(sheet.getByRole("form", { name: "Create a post" })).toBeVisible();
  await expect(sheet).toHaveAttribute("data-bottom-sheet", "");
  expect(await sheet.evaluate((dialog) => getComputedStyle(dialog, "::backdrop").backdropFilter)).toContain("blur(");
  expect(await formNode.evaluate((form) => form.closest("dialog")?.matches(":modal"))).toBe(true);
  await expect(field).toHaveValue("Workshop plans");
  await expect(composer.getByAltText("Photo preview")).toBeVisible();
  await field.fill("Updated workshop plans");

  await sheet.getByRole("button", { name: "Close new item" }).click();
  await expect(sheet).toHaveCount(0);
  expect(await formNode.evaluate((form) => form.closest(".posts-composer-slot") !== null)).toBe(true);
  await expect(field).toHaveValue("Updated workshop plans");
  await expect(composer.getByAltText("Photo preview")).toBeVisible();
});

test("post document opens a raster preview and downloads the named original", async ({ page }) => {
  await page.goto("/#posts");
  const composer = page.getByRole("form", { name: "Create a post" });
  await composer.locator("input[data-post-attachment]").setInputFiles(documentFiles[0]);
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
  await composer.locator("input[data-post-attachment]").setInputFiles(file);
  await expect(composer.getByRole("alert")).toContainText("Documents can be up to 10 MB.");
  await page.goto("/#chats");
  await page.getByRole("button", { name: /^Open conversation with Christopher/ }).first().click();
  await page.getByLabel("Choose an attachment").setInputFiles(file);
  await expect(page.getByText(/Oversize.pdf.*Documents can be up to 10 MB/)).toBeVisible();
});
