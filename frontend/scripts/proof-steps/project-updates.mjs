import { expect } from "@playwright/test";
import { generatedPostPhoto } from "./posts-discovery.mjs";

export default async function steps(page, { caption = () => {}, checkpoint = async () => {} } = {}) {
  const composer = page.locator("#main-content").getByRole("form", { name: "Create a post" });
  const field = composer.getByRole("textbox", { name: "Your post" });
  await field.fill("Two studies for the sketchbook.");
  await composer.getByRole("button", { name: "Add", exact: true }).click();
  await composer.getByRole("button", { name: "Reference a project", exact: true }).click();
  await composer.getByRole("button", { name: "An open sketchbook", exact: true }).click();
  const first = await generatedPostPhoto(page);
  const second = await page.evaluate(() => {
    const canvas = Object.assign(document.createElement("canvas"), { width: 480, height: 300 });
    const drawing = canvas.getContext("2d");
    drawing.fillStyle = "#135d58";
    drawing.fillRect(0, 0, canvas.width, canvas.height);
    drawing.fillStyle = "#f3ca74";
    drawing.fillRect(140, 50, 180, 190);
    return canvas.toDataURL("image/png").split(",")[1];
  });
  await composer.locator('input[type="file"][multiple]').setInputFiles([
    first, { name: "generated-sketch.png", mimeType: "image/png", buffer: Buffer.from(second, "base64") },
  ]);
  await expect(composer.getByAltText("Photo preview")).toHaveCount(2);
  caption("Reference a project in the composer’s extra buttons attaches it to the post.");
  await checkpoint("project-picked");
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  const latest = page.locator("[data-pinned-post]");
  await expect(latest).toContainText("Two studies for the sketchbook");
  const postId = await latest.getAttribute("data-post-id");
  await page.goto(new URL(`/p/${postId}#posts`, page.url()).href);
  const grid = page.getByLabel("Post photos and videos").filter({ visible: true }).first();
  await expect(grid.getByRole("button")).toHaveCount(2);
  const postTiles = await grid.getByRole("button").all();
  const postPositions = await Promise.all(postTiles.map((tile) => tile.boundingBox()));
  expect(postPositions[0]?.y).toBe(postPositions[1]?.y);
  expect(postPositions[0]?.x).toBeLessThan(postPositions[1]?.x ?? 0);
  await grid.scrollIntoViewIfNeeded();
  caption("Both photos appear side by side in the published post.");
  await checkpoint("post-grid");
  await page.getByRole("button", { name: "Open project An open sketchbook" }).filter({ visible: true }).first().click();
  const gallery = page.getByRole("region", { name: "Project updates" });
  const galleryPhotos = gallery.getByRole("button", { name: "Open project update photo" });
  await expect(galleryPhotos.first()).toBeVisible();
  const [firstPhoto, secondPhoto] = await Promise.all([galleryPhotos.nth(0).boundingBox(), galleryPhotos.nth(1).boundingBox()]);
  expect(firstPhoto?.y).toBe(secondPhoto?.y);
  expect(firstPhoto?.x).toBeLessThan(secondPhoto?.x ?? 0);
  await gallery.scrollIntoViewIfNeeded();
  caption("The project collects photos and videos from its updates.");
}
